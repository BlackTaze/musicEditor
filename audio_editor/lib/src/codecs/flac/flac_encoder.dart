import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../audio/audio_buffer.dart';
import '../bit_writer.dart';
import 'crc.dart';
import 'flac_metadata.dart';

/// Кодер FLAC: фиксированные предсказатели порядка 0–4, остаток в кодах
/// Райса с подбором разбиения, выбор лучшей стереодекорреляции на каждый
/// кадр. В STREAMINFO записывается MD5 исходных сэмплов (как в libFLAC).
class FlacEncoder {
  FlacEncoder({this.blockSize = 4096, this.maxFixedOrder = 4, this.maxPartitionOrder = 8});

  final int blockSize;
  final int maxFixedOrder;
  final int maxPartitionOrder;

  Stream<Uint8List> encode(
    AudioBuffer pcm, {
    required int bitsPerSample,
    Map<String, String> tags = const {},
    String vendor = 'audio_editor (Dart)',
  }) async* {
    if (bitsPerSample < 4 || bitsPerSample > 24) {
      throw ArgumentError('FLAC: поддерживается разрядность 4–24 бит, запрошено $bitsPerSample');
    }
    if (pcm.channels > 8) throw ArgumentError('FLAC: не более 8 каналов');
    if (pcm.sampleRate > 655350) throw ArgumentError('FLAC: частота не выше 655350 Гц');

    final samples = [for (var c = 0; c < pcm.channels; c++) pcm.quantizeChannel(c, bitsPerSample)];
    yield _buildHeader(pcm, bitsPerSample, samples, tags, vendor);

    final writer = BitWriter(1 << 18);
    final sampleRateCode = _sampleRateCode(pcm.sampleRate);
    final sampleSizeCode = _sampleSizeCode(bitsPerSample);
    var frameNumber = 0;
    for (var offset = 0; offset < pcm.frameCount; offset += blockSize) {
      final n = math.min(blockSize, pcm.frameCount - offset);
      _writeFrame(writer, samples, offset, n, frameNumber++, bitsPerSample, sampleRateCode, sampleSizeCode);
      if (writer.lengthInBytes >= 256 * 1024) yield writer.takeBytes();
    }
    if (writer.lengthInBytes > 0) yield writer.takeBytes();
  }

  // ---------------------------------------------------------------- заголовки

  Uint8List _buildHeader(
    AudioBuffer pcm,
    int bps,
    List<Int32List> samples,
    Map<String, String> tags,
    String vendor,
  ) {
    final info = FlacStreamInfo(
      minBlockSize: blockSize,
      maxBlockSize: blockSize,
      minFrameSize: 0, // 0 — «неизвестно»: кадры пишутся потоком
      maxFrameSize: 0,
      sampleRate: pcm.sampleRate,
      channels: pcm.channels,
      bitsPerSample: bps,
      totalSamples: pcm.frameCount,
      md5: _md5(samples, bps),
    ).toBytes();
    final comment = FlacMetadataReader.buildVorbisComment(vendor, tags);

    final w = BitWriter(64 + comment.length)
      ..writeBytes('fLaC'.codeUnits)
      ..writeBits(0, 1) // не последний блок
      ..writeBits(0, 7) // STREAMINFO
      ..writeBits(info.length, 24)
      ..writeBytes(info)
      ..writeBits(1, 1) // последний блок
      ..writeBits(4, 7) // VORBIS_COMMENT
      ..writeBits(comment.length, 24)
      ..writeBytes(comment);
    return w.takeBytes();
  }

  /// MD5 от чередующихся сэмплов little-endian со знаком.
  static Uint8List _md5(List<Int32List> samples, int bps) {
    final bytesPerSample = (bps + 7) ~/ 8;
    final channels = samples.length;
    final frames = samples.first.length;
    final sink = _DigestSink();
    final input = md5.startChunkedConversion(sink);
    const chunkFrames = 4096;
    final buffer = Uint8List(chunkFrames * channels * bytesPerSample);
    for (var start = 0; start < frames; start += chunkFrames) {
      final end = math.min(frames, start + chunkFrames);
      var o = 0;
      for (var i = start; i < end; i++) {
        for (var c = 0; c < channels; c++) {
          final v = samples[c][i];
          for (var b = 0; b < bytesPerSample; b++) {
            buffer[o++] = (v >> (8 * b)) & 0xFF;
          }
        }
      }
      input.add(Uint8List.sublistView(buffer, 0, o));
    }
    input.close();
    return Uint8List.fromList(sink.value!.bytes);
  }

  // ------------------------------------------------------------------- кадры

  void _writeFrame(
    BitWriter w,
    List<Int32List> samples,
    int offset,
    int n,
    int frameNumber,
    int bps,
    int sampleRateCode,
    int sampleSizeCode,
  ) {
    final List<_Subframe> subframes;
    final int assignment;
    if (samples.length == 2) {
      final left = Int32List.sublistView(samples[0], offset, offset + n);
      final right = Int32List.sublistView(samples[1], offset, offset + n);
      final side = Int32List(n), mid = Int32List(n);
      for (var i = 0; i < n; i++) {
        side[i] = left[i] - right[i];
        mid[i] = (left[i] + right[i]) >> 1;
      }
      final l = _analyze(left, bps), r = _analyze(right, bps);
      final s = _analyze(side, bps + 1), m = _analyze(mid, bps);
      final options = <(int, List<_Subframe>)>[
        (1, [l, r]), // независимые каналы
        (8, [l, s]), // левый + разностный
        (9, [s, r]), // разностный + правый
        (10, [m, s]), // средний + разностный
      ];
      var best = options.first;
      var bestBits = l.bits + r.bits;
      for (final option in options.skip(1)) {
        final bits = option.$2[0].bits + option.$2[1].bits;
        if (bits < bestBits) {
          best = option;
          bestBits = bits;
        }
      }
      assignment = best.$1;
      subframes = best.$2;
    } else {
      assignment = samples.length - 1;
      subframes = [
        for (final channel in samples) _analyze(Int32List.sublistView(channel, offset, offset + n), bps),
      ];
    }

    final start = w.lengthInBytes;
    final blockSizeCode = _blockSizeCode(n);
    w
      ..writeBits(0x3FFE, 14) // синхрокод
      ..writeBits(0, 1)
      ..writeBits(0, 1) // фиксированный размер блока
      ..writeBits(blockSizeCode, 4)
      ..writeBits(sampleRateCode, 4)
      ..writeBits(assignment, 4)
      ..writeBits(sampleSizeCode, 3)
      ..writeBits(0, 1)
      ..writeUtf8Number(frameNumber);
    if (blockSizeCode == 6) w.writeBits(n - 1, 8);
    if (blockSizeCode == 7) w.writeBits(n - 1, 16);
    w.writeBits(FlacCrc.crc8(w.view(start, w.lengthInBytes)), 8);

    for (final subframe in subframes) {
      _writeSubframe(w, subframe);
    }
    w.alignToByte();
    w.writeBits(FlacCrc.crc16(w.view(start, w.lengthInBytes)), 16);
  }

  _Subframe _analyze(Int32List x, int bps) {
    final n = x.length;
    var constant = true;
    for (var i = 1; i < n; i++) {
      if (x[i] != x[0]) {
        constant = false;
        break;
      }
    }
    if (constant) return _Subframe.constant(x, bps);

    var best = _Subframe.verbatim(x, bps);
    final maxOrder = math.min(maxFixedOrder, n - 1);
    for (var order = 0; order <= maxOrder; order++) {
      final residual = _fixedResidual(x, order);
      final rice = _planRice(residual, order);
      if (rice == null) continue;
      final candidate = _Subframe.fixed(x, bps, order, residual, rice);
      if (candidate.bits < best.bits) best = candidate;
    }
    return best;
  }

  static Int32List _fixedResidual(Int32List x, int order) {
    final n = x.length;
    final r = Int32List(n);
    switch (order) {
      case 0:
        for (var i = 0; i < n; i++) {
          r[i] = x[i];
        }
      case 1:
        for (var i = 1; i < n; i++) {
          r[i] = x[i] - x[i - 1];
        }
      case 2:
        for (var i = 2; i < n; i++) {
          r[i] = x[i] - 2 * x[i - 1] + x[i - 2];
        }
      case 3:
        for (var i = 3; i < n; i++) {
          r[i] = x[i] - 3 * x[i - 1] + 3 * x[i - 2] - x[i - 3];
        }
      default:
        for (var i = 4; i < n; i++) {
          r[i] = x[i] - 4 * x[i - 1] + 6 * x[i - 2] - 4 * x[i - 3] + x[i - 4];
        }
    }
    return r;
  }

  /// Подбор порядка разбиения и параметров Райса по суммам zigzag-значений.
  _RicePlan? _planRice(Int32List residual, int order) {
    final n = residual.length;
    if (n <= order) return null;
    var maxOrder = 0;
    while (maxOrder < maxPartitionOrder && n % (1 << (maxOrder + 1)) == 0 && (n >> (maxOrder + 1)) > order) {
      maxOrder++;
    }
    var parts = 1 << maxOrder;
    final partLength = n >> maxOrder;
    var sums = List<int>.filled(parts, 0);
    var counts = List<int>.filled(parts, 0);
    for (var p = 0; p < parts; p++) {
      final start = p == 0 ? order : p * partLength;
      final end = (p + 1) * partLength;
      var sum = 0;
      for (var i = start; i < end; i++) {
        final v = residual[i];
        sum += v >= 0 ? v << 1 : ((-v) << 1) - 1;
      }
      sums[p] = sum;
      counts[p] = end - start;
    }

    _RicePlan? best;
    for (var po = maxOrder; po >= 0; po--) {
      final parameters = List<int>.filled(parts, 0);
      var bits = 0;
      var wide = false;
      for (var p = 0; p < parts; p++) {
        final k = _bestParameter(sums[p], counts[p]);
        parameters[p] = k;
        if (k > 14) wide = true;
        bits += _riceBits(sums[p], counts[p], k);
      }
      bits += 2 + 4 + parts * (wide ? 5 : 4);
      if (best == null || bits < best.bits) best = _RicePlan(po, parameters, bits, wide ? 1 : 0);
      if (po > 0) {
        final half = parts >> 1;
        final nextSums = List<int>.filled(half, 0), nextCounts = List<int>.filled(half, 0);
        for (var p = 0; p < half; p++) {
          nextSums[p] = sums[2 * p] + sums[2 * p + 1];
          nextCounts[p] = counts[2 * p] + counts[2 * p + 1];
        }
        sums = nextSums;
        counts = nextCounts;
        parts = half;
      }
    }
    return best;
  }

  /// Оценка длины кода Райса: Σ(u >> k) ≈ (Σu >> k) − count/2 при k > 0.
  static int _riceBits(int sum, int count, int k) {
    if (k == 0) return count + sum;
    return count * (k + 1) + math.max(0, (sum >> k) - (count >> 1));
  }

  static int _bestParameter(int sum, int count) {
    if (count == 0 || sum == 0) return 0;
    final mean = sum / count;
    var k = 0;
    while (k < 30 && (1 << (k + 1)) <= mean) {
      k++;
    }
    var best = k, bestBits = _riceBits(sum, count, k);
    for (final candidate in [k - 1, k + 1]) {
      if (candidate < 0 || candidate > 30) continue;
      final bits = _riceBits(sum, count, candidate);
      if (bits < bestBits) {
        best = candidate;
        bestBits = bits;
      }
    }
    return best;
  }

  void _writeSubframe(BitWriter w, _Subframe s) {
    w.writeBits(0, 1);
    switch (s.kind) {
      case _Kind.constant:
        w
          ..writeBits(0, 6)
          ..writeBits(0, 1)
          ..writeSigned(s.samples[0], s.bitsPerSample);
      case _Kind.verbatim:
        w
          ..writeBits(1, 6)
          ..writeBits(0, 1);
        for (final v in s.samples) {
          w.writeSigned(v, s.bitsPerSample);
        }
      case _Kind.fixed:
        w
          ..writeBits(8 + s.order, 6)
          ..writeBits(0, 1);
        for (var i = 0; i < s.order; i++) {
          w.writeSigned(s.samples[i], s.bitsPerSample);
        }
        final rice = s.rice!;
        final residual = s.residual!;
        final n = residual.length;
        w
          ..writeBits(rice.method, 2)
          ..writeBits(rice.partitionOrder, 4);
        final partLength = n >> rice.partitionOrder;
        final parameterBits = rice.method == 0 ? 4 : 5;
        for (var p = 0; p < rice.parameters.length; p++) {
          final k = rice.parameters[p];
          w.writeBits(k, parameterBits);
          final start = p == 0 ? s.order : p * partLength;
          final end = (p + 1) * partLength;
          for (var i = start; i < end; i++) {
            w.writeRice(residual[i], k);
          }
        }
    }
  }

  static int _blockSizeCode(int n) => switch (n) {
        192 => 1,
        576 => 2,
        1152 => 3,
        2304 => 4,
        4608 => 5,
        256 => 8,
        512 => 9,
        1024 => 10,
        2048 => 11,
        4096 => 12,
        8192 => 13,
        16384 => 14,
        32768 => 15,
        _ => n <= 256 ? 6 : 7,
      };

  static int _sampleRateCode(int sampleRate) => switch (sampleRate) {
        88200 => 1,
        176400 => 2,
        192000 => 3,
        8000 => 4,
        16000 => 5,
        22050 => 6,
        24000 => 7,
        32000 => 8,
        44100 => 9,
        48000 => 10,
        96000 => 11,
        _ => 0, // взять из STREAMINFO
      };

  static int _sampleSizeCode(int bps) => switch (bps) {
        8 => 1,
        12 => 2,
        16 => 4,
        20 => 5,
        24 => 6,
        _ => 0, // взять из STREAMINFO
      };
}

enum _Kind { constant, verbatim, fixed }

class _RicePlan {
  _RicePlan(this.partitionOrder, this.parameters, this.bits, this.method);

  final int partitionOrder;
  final List<int> parameters;
  final int bits;
  final int method;
}

class _Subframe {
  _Subframe.constant(this.samples, this.bitsPerSample)
      : kind = _Kind.constant,
        order = 0,
        residual = null,
        rice = null,
        bits = 8 + bitsPerSample;

  _Subframe.verbatim(this.samples, this.bitsPerSample)
      : kind = _Kind.verbatim,
        order = 0,
        residual = null,
        rice = null,
        bits = 8 + samples.length * bitsPerSample;

  _Subframe.fixed(this.samples, this.bitsPerSample, this.order, Int32List this.residual, _RicePlan this.rice)
      : kind = _Kind.fixed,
        bits = 8 + order * bitsPerSample + rice.bits;

  final _Kind kind;
  final Int32List samples;
  final int bitsPerSample;
  final int order;
  final Int32List? residual;
  final _RicePlan? rice;
  final int bits;
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
