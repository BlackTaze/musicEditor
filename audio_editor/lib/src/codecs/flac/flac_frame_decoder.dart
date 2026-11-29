import 'dart:typed_data';

import '../../errors.dart';
import '../bit_reader.dart';
import 'crc.dart';
import 'flac_metadata.dart';

/// Декодированный кадр FLAC.
class FlacFrame {
  const FlacFrame({
    required this.channels,
    required this.blockSize,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.length,
  });

  final List<Int32List> channels;
  final int blockSize;
  final int sampleRate;
  final int bitsPerSample;

  /// Длина кадра в байтах.
  final int length;
}

/// Декодер кадров FLAC: подкадры CONSTANT / VERBATIM / FIXED / LPC,
/// остаток в кодах Райса, межканальная декорреляция, проверка CRC.
class FlacFrameDecoder {
  FlacFrameDecoder(this.streamInfo);

  final FlacStreamInfo streamInfo;

  static const _sampleRates = [0, 88200, 176400, 192000, 8000, 16000, 22050, 24000, 32000, 44100, 48000, 96000];
  static const _sampleSizes = [0, 8, 12, 0, 16, 20, 24, 32];

  /// Декодирует кадр с начала [data]. Если данных не хватает — бросает
  /// [BitReaderUnderflow]; если данные испорчены — [CorruptedAudioException].
  FlacFrame decode(Uint8List data) {
    final r = BitReader(data);
    if (r.readBits(14) != 0x3FFE) _corrupt('не найден синхрокод кадра');
    if (r.readBits(1) != 0) _corrupt('установлен зарезервированный бит');
    r.readBits(1); // стратегия блоков (фиксированная/переменная) на декодирование не влияет
    final blockSizeCode = r.readBits(4);
    final sampleRateCode = r.readBits(4);
    final assignment = r.readBits(4);
    final sampleSizeCode = r.readBits(3);
    if (r.readBits(1) != 0) _corrupt('установлен зарезервированный бит');
    try {
      r.readUtf8Number();
    } on FormatException {
      _corrupt('неверный номер кадра');
    }

    final int blockSize;
    switch (blockSizeCode) {
      case 0:
        _corrupt('зарезервированный код размера блока');
      case 1:
        blockSize = 192;
      case >= 2 && <= 5:
        blockSize = 576 << (blockSizeCode - 2);
      case 6:
        blockSize = r.readBits(8) + 1;
      case 7:
        blockSize = r.readBits(16) + 1;
      default:
        blockSize = 256 << (blockSizeCode - 8);
    }

    final int sampleRate;
    switch (sampleRateCode) {
      case 0:
        sampleRate = streamInfo.sampleRate;
      case 12:
        sampleRate = r.readBits(8) * 1000;
      case 13:
        sampleRate = r.readBits(16);
      case 14:
        sampleRate = r.readBits(16) * 10;
      case 15:
        _corrupt('недопустимый код частоты');
      default:
        sampleRate = _sampleRates[sampleRateCode];
    }

    final bps = sampleSizeCode == 0 ? streamInfo.bitsPerSample : _sampleSizes[sampleSizeCode];
    if (bps == 0) _corrupt('зарезервированный код разрядности');
    if (bps > 24) {
      throw UnsupportedFormatException('FLAC: разрядность $bps бит не поддерживается (максимум 24)');
    }
    if (assignment > 10) _corrupt('зарезервированный код каналов');

    final headerEnd = r.bytePosition;
    final crc8 = r.readBits(8);
    if (FlacCrc.crc8(data, 0, headerEnd) != crc8) _corrupt('ошибка CRC-8 заголовка');

    final channelCount = assignment < 8 ? assignment + 1 : 2;
    final channels = List<Int32List>.generate(channelCount, (_) => Int32List(blockSize));
    for (var ch = 0; ch < channelCount; ch++) {
      final isSide = (assignment == 8 && ch == 1) || (assignment == 9 && ch == 0) || (assignment == 10 && ch == 1);
      _decodeSubframe(r, channels[ch], isSide ? bps + 1 : bps, blockSize);
    }
    r.alignToByte();
    final frameEnd = r.bytePosition;
    final crc16 = r.readBits(16);
    if (FlacCrc.crc16(data, 0, frameEnd) != crc16) _corrupt('ошибка CRC-16 кадра');

    _decorrelate(channels, assignment, blockSize);
    return FlacFrame(
      channels: channels,
      blockSize: blockSize,
      sampleRate: sampleRate,
      bitsPerSample: bps,
      length: r.bytePosition,
    );
  }

  static Never _corrupt(String reason) => throw CorruptedAudioException('FLAC: $reason');

  void _decodeSubframe(BitReader r, Int32List out, int bps, int blockSize) {
    if (r.readBits(1) != 0) _corrupt('неверный заголовок подкадра');
    final type = r.readBits(6);
    var wasted = 0;
    if (r.readBits(1) == 1) wasted = r.readUnary() + 1;
    final bits = bps - wasted;
    if (bits <= 0) _corrupt('неверное число «лишних» бит');

    if (type == 0) {
      out.fillRange(0, blockSize, r.readSigned(bits));
    } else if (type == 1) {
      for (var i = 0; i < blockSize; i++) {
        out[i] = r.readSigned(bits);
      }
    } else if (type >= 8 && type <= 12) {
      final order = type - 8;
      if (order > blockSize) _corrupt('порядок предсказания больше блока');
      for (var i = 0; i < order; i++) {
        out[i] = r.readSigned(bits);
      }
      _decodeResidual(r, out, order, blockSize);
      _restoreFixed(out, order, blockSize);
    } else if (type >= 32) {
      final order = type - 31;
      if (order > blockSize) _corrupt('порядок LPC больше блока');
      for (var i = 0; i < order; i++) {
        out[i] = r.readSigned(bits);
      }
      final precision = r.readBits(4) + 1;
      if (precision == 16) _corrupt('недопустимая точность коэффициентов LPC');
      final shift = r.readSigned(5);
      if (shift < 0) _corrupt('отрицательный сдвиг LPC');
      final coefficients = Int32List(order);
      for (var i = 0; i < order; i++) {
        coefficients[i] = r.readSigned(precision);
      }
      _decodeResidual(r, out, order, blockSize);
      _restoreLpc(out, coefficients, shift, order, blockSize);
    } else {
      _corrupt('зарезервированный тип подкадра $type');
    }

    if (wasted > 0) {
      for (var i = 0; i < blockSize; i++) {
        out[i] <<= wasted;
      }
    }
  }

  void _decodeResidual(BitReader r, Int32List out, int order, int blockSize) {
    final method = r.readBits(2);
    if (method > 1) _corrupt('зарезервированный метод кодирования остатка');
    final parameterBits = method == 0 ? 4 : 5;
    final escape = method == 0 ? 15 : 31;
    final partitionOrder = r.readBits(4);
    final partitionSize = blockSize >> partitionOrder;
    if ((partitionSize << partitionOrder) != blockSize || partitionSize < order) {
      _corrupt('неверный порядок разбиения остатка');
    }
    var index = order;
    for (var p = 0; p < (1 << partitionOrder); p++) {
      final count = p == 0 ? partitionSize - order : partitionSize;
      final k = r.readBits(parameterBits);
      if (k == escape) {
        final rawBits = r.readBits(5);
        for (var i = 0; i < count; i++) {
          out[index++] = r.readSigned(rawBits);
        }
      } else {
        for (var i = 0; i < count; i++) {
          out[index++] = r.readRice(k);
        }
      }
    }
  }

  static void _restoreFixed(Int32List x, int order, int n) {
    switch (order) {
      case 1:
        for (var i = 1; i < n; i++) {
          x[i] += x[i - 1];
        }
      case 2:
        for (var i = 2; i < n; i++) {
          x[i] += 2 * x[i - 1] - x[i - 2];
        }
      case 3:
        for (var i = 3; i < n; i++) {
          x[i] += 3 * x[i - 1] - 3 * x[i - 2] + x[i - 3];
        }
      case 4:
        for (var i = 4; i < n; i++) {
          x[i] += 4 * x[i - 1] - 6 * x[i - 2] + 4 * x[i - 3] - x[i - 4];
        }
    }
  }

  static void _restoreLpc(Int32List x, Int32List coefficients, int shift, int order, int n) {
    for (var i = order; i < n; i++) {
      var sum = 0;
      for (var j = 0; j < order; j++) {
        sum += coefficients[j] * x[i - 1 - j];
      }
      x[i] += sum >> shift;
    }
  }

  static void _decorrelate(List<Int32List> ch, int assignment, int n) {
    switch (assignment) {
      case 8: // левый + разностный → правый = левый − разностный
        {
          final left = ch[0], side = ch[1];
          for (var i = 0; i < n; i++) {
            side[i] = left[i] - side[i];
          }
        }
      case 9: // разностный + правый → левый = разностный + правый
        {
          final side = ch[0], right = ch[1];
          for (var i = 0; i < n; i++) {
            side[i] = side[i] + right[i];
          }
        }
      case 10: // средний + разностный
        {
          final mid = ch[0], side = ch[1];
          for (var i = 0; i < n; i++) {
            final s = side[i];
            final m = (mid[i] << 1) | (s & 1);
            mid[i] = (m + s) >> 1;
            side[i] = (m - s) >> 1;
          }
        }
    }
  }
}
