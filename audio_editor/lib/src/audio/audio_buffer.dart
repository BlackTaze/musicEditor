import 'dart:math' as math;
import 'dart:typed_data';

/// PCM-аудио в памяти: по одному `Float32List` на канал, значения в `[-1, 1]`.
///
/// Это общий «язык» между кодеками, операциями и движком: кодек декодирует
/// поток байт в [AudioBuffer], операции обрабатывают его, кодек кодирует
/// обратно. Сырые байты доступны через [toPcmBytes] / [AudioBuffer.fromPcmBytes].
class AudioBuffer {
  AudioBuffer({required this.sampleRate, required List<Float32List> channelData})
      : channelData = List.unmodifiable(channelData) {
    if (sampleRate <= 0) {
      throw ArgumentError.value(sampleRate, 'sampleRate', 'должна быть положительной');
    }
    if (channelData.isEmpty) {
      throw ArgumentError('Аудиобуфер должен содержать хотя бы один канал');
    }
    final length = channelData.first.length;
    if (channelData.any((c) => c.length != length)) {
      throw ArgumentError('Все каналы аудиобуфера должны быть одной длины');
    }
  }

  factory AudioBuffer.silent({
    required int sampleRate,
    required int channels,
    required int frames,
  }) =>
      AudioBuffer(
        sampleRate: sampleRate,
        channelData: List.generate(channels, (_) => Float32List(frames)),
      );

  /// Чередующиеся (interleaved) float-сэмплы.
  factory AudioBuffer.fromInterleaved(
    Float32List samples, {
    required int sampleRate,
    required int channels,
  }) {
    final frames = samples.length ~/ channels;
    final data = List.generate(channels, (_) => Float32List(frames));
    var k = 0;
    for (var i = 0; i < frames; i++) {
      for (var c = 0; c < channels; c++) {
        data[c][i] = samples[k++];
      }
    }
    return AudioBuffer(sampleRate: sampleRate, channelData: data);
  }

  /// Разбор сырых PCM-байт (interleaved). Целые 8 (беззнаковые, как в WAV),
  /// 16, 24, 32 бит или IEEE float 32/64 бит.
  factory AudioBuffer.fromPcmBytes(
    Uint8List bytes, {
    required int sampleRate,
    required int channels,
    required int bitDepth,
    bool isFloat = false,
    Endian endian = Endian.little,
  }) {
    final valid = isFloat ? (bitDepth == 32 || bitDepth == 64) : const [8, 16, 24, 32].contains(bitDepth);
    if (!valid || channels <= 0) {
      throw ArgumentError('Неподдерживаемый PCM: $bitDepth бит, ${isFloat ? 'float' : 'int'}');
    }
    final bytesPerSample = bitDepth ~/ 8;
    final frames = bytes.length ~/ (bytesPerSample * channels);
    final view = ByteData.sublistView(bytes);
    final little = endian == Endian.little;
    final data = List.generate(channels, (_) => Float32List(frames));
    var o = 0;
    for (var i = 0; i < frames; i++) {
      for (var c = 0; c < channels; c++) {
        final double v;
        if (isFloat) {
          v = bitDepth == 32 ? view.getFloat32(o, endian) : view.getFloat64(o, endian);
        } else {
          switch (bitDepth) {
            case 8:
              v = (bytes[o] - 128) / 128.0;
            case 16:
              v = view.getInt16(o, endian) / 32768.0;
            case 24:
              var x = little
                  ? bytes[o] | (bytes[o + 1] << 8) | (bytes[o + 2] << 16)
                  : (bytes[o] << 16) | (bytes[o + 1] << 8) | bytes[o + 2];
              if ((x & 0x800000) != 0) x -= 0x1000000;
              v = x / 8388608.0;
            default:
              v = view.getInt32(o, endian) / 2147483648.0;
          }
        }
        data[c][i] = v;
        o += bytesPerSample;
      }
    }
    return AudioBuffer(sampleRate: sampleRate, channelData: data);
  }

  final int sampleRate;
  final List<Float32List> channelData;

  int get channels => channelData.length;
  int get frameCount => channelData.first.length;
  bool get isEmpty => frameCount == 0;

  Duration get duration => Duration(microseconds: (frameCount * 1000000 / sampleRate).round());

  /// Номер кадра (сэмпла в канале), соответствующий моменту [time].
  int frameAt(Duration time) {
    final frame = (time.inMicroseconds * sampleRate / 1000000).round();
    return frame.clamp(0, frameCount);
  }

  AudioBuffer slice(int startFrame, int endFrame) {
    RangeError.checkValidRange(startFrame, endFrame, frameCount);
    return AudioBuffer(
      sampleRate: sampleRate,
      channelData: [for (final c in channelData) c.sublist(startFrame, endFrame)],
    );
  }

  AudioBuffer copy() => slice(0, frameCount);

  static AudioBuffer concat(
    List<AudioBuffer> parts, {
    required int sampleRate,
    required int channels,
  }) {
    var total = 0;
    for (final part in parts) {
      if (part.sampleRate != sampleRate || part.channels != channels) {
        throw ArgumentError('Нельзя склеить буферы с разным форматом PCM');
      }
      total += part.frameCount;
    }
    final data = List.generate(channels, (_) => Float32List(total));
    var offset = 0;
    for (final part in parts) {
      for (var c = 0; c < channels; c++) {
        data[c].setRange(offset, offset + part.frameCount, part.channelData[c]);
      }
      offset += part.frameCount;
    }
    return AudioBuffer(sampleRate: sampleRate, channelData: data);
  }

  /// Приводит число каналов: сведение в моно усредняет каналы,
  /// размножение копирует существующие.
  AudioBuffer withChannelCount(int target) {
    if (target == channels) return this;
    if (target < 1) throw ArgumentError.value(target, 'target');
    if (target == 1) {
      final mono = Float32List(frameCount);
      for (final c in channelData) {
        for (var i = 0; i < frameCount; i++) {
          mono[i] += c[i];
        }
      }
      for (var i = 0; i < frameCount; i++) {
        mono[i] /= channels;
      }
      return AudioBuffer(sampleRate: sampleRate, channelData: [mono]);
    }
    return AudioBuffer(
      sampleRate: sampleRate,
      channelData: [
        for (var c = 0; c < target; c++) Float32List.fromList(channelData[c % channels]),
      ],
    );
  }

  double peak() {
    var peak = 0.0;
    for (final c in channelData) {
      for (final v in c) {
        final a = v.abs();
        if (a > peak) peak = a;
      }
    }
    return peak;
  }

  double rms() {
    if (isEmpty) return 0;
    var sum = 0.0;
    for (final c in channelData) {
      for (final v in c) {
        sum += v * v;
      }
    }
    return math.sqrt(sum / (frameCount * channels));
  }

  /// Целочисленные отсчёты одного канала с заданной разрядностью.
  Int32List quantizeChannel(int channel, int bitDepth) {
    final src = channelData[channel];
    final out = Int32List(src.length);
    for (var i = 0; i < src.length; i++) {
      out[i] = quantizeSample(src[i], bitDepth);
    }
    return out;
  }

  /// Interleaved PCM little-endian со знаком (8 бит — беззнаковые, как в WAV).
  Uint8List toPcmBytes({int bitDepth = 16, int startFrame = 0, int? endFrame}) {
    final end = endFrame ?? frameCount;
    RangeError.checkValidRange(startFrame, end, frameCount);
    if (!const [8, 16, 24, 32].contains(bitDepth)) {
      throw ArgumentError('Неподдерживаемая разрядность PCM: $bitDepth');
    }
    final bytesPerSample = bitDepth ~/ 8;
    final out = Uint8List((end - startFrame) * channels * bytesPerSample);
    var o = 0;
    for (var i = startFrame; i < end; i++) {
      for (var c = 0; c < channels; c++) {
        final q = quantizeSample(channelData[c][i], bitDepth);
        switch (bitDepth) {
          case 8:
            out[o++] = q + 128;
          case 16:
            out[o++] = q & 0xFF;
            out[o++] = (q >> 8) & 0xFF;
          case 24:
            out[o++] = q & 0xFF;
            out[o++] = (q >> 8) & 0xFF;
            out[o++] = (q >> 16) & 0xFF;
          default:
            out[o++] = q & 0xFF;
            out[o++] = (q >> 8) & 0xFF;
            out[o++] = (q >> 16) & 0xFF;
            out[o++] = (q >> 24) & 0xFF;
        }
      }
    }
    return out;
  }

  /// Interleaved float32 little-endian (формат обмена с внешними кодерами).
  Uint8List toFloat32Bytes({int startFrame = 0, int? endFrame}) {
    final end = endFrame ?? frameCount;
    RangeError.checkValidRange(startFrame, end, frameCount);
    final out = ByteData((end - startFrame) * channels * 4);
    var o = 0;
    for (var i = startFrame; i < end; i++) {
      for (var c = 0; c < channels; c++) {
        out.setFloat32(o, channelData[c][i], Endian.little);
        o += 4;
      }
    }
    return out.buffer.asUint8List();
  }
}

/// Квантование float-сэмпла в целое со знаком заданной разрядности.
int quantizeSample(double value, int bitDepth) {
  final scale = 1 << (bitDepth - 1);
  if (value.isNaN) return 0;
  if (value >= 1.0) return scale - 1;
  if (value <= -1.0) return -scale;
  final q = (value * scale).round();
  return q > scale - 1 ? scale - 1 : (q < -scale ? -scale : q);
}
