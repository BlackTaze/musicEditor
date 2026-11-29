import 'dart:math' as math;
import 'dart:typed_data';

import '../audio/audio_buffer.dart';

/// Передискретизация оконным sinc-фильтром (окно Блэкмана).
///
/// Используется и для смены частоты дискретизации при экспорте, и для
/// изменения скорости фрагмента. При сжатии (ускорении) полоса фильтра
/// сужается, чтобы не было наложения спектров.
class Resampler {
  static const int _zeroCrossings = 16;
  static const int _resolution = 512;
  static final Float64List _kernel = _buildKernel();

  static Float64List _buildKernel() {
    final kernel = Float64List(_zeroCrossings * _resolution + 2);
    for (var i = 0; i < kernel.length; i++) {
      final t = i / _resolution;
      if (t >= _zeroCrossings) continue;
      final sinc = t == 0 ? 1.0 : math.sin(math.pi * t) / (math.pi * t);
      final x = t / _zeroCrossings;
      final window = 0.42 + 0.5 * math.cos(math.pi * x) + 0.08 * math.cos(2 * math.pi * x);
      kernel[i] = sinc * window;
    }
    return kernel;
  }

  /// [step] — сколько входных отсчётов приходится на один выходной
  /// (`> 1` — сжатие/ускорение, `< 1` — растяжение/замедление).
  static Float32List resampleChannel(Float32List input, double step, {int? outputLength}) {
    final outLength = math.max(0, outputLength ?? (input.length / step).floor());
    final out = Float32List(outLength);
    final n = input.length;
    if (n == 0) return out;
    if (step == 1.0) {
      out.setRange(0, math.min(outLength, n), input);
      return out;
    }
    final cutoff = step > 1 ? 1 / step : 1.0;
    final halfWidth = _zeroCrossings / cutoff;
    final kernel = _kernel;
    final scale = cutoff * _resolution;
    for (var j = 0; j < outLength; j++) {
      final center = j * step;
      var lo = (center - halfWidth).ceil();
      var hi = (center + halfWidth).floor();
      if (lo < 0) lo = 0;
      if (hi > n - 1) hi = n - 1;
      var sum = 0.0;
      for (var i = lo; i <= hi; i++) {
        final pos = ((i - center) * scale).abs();
        final k = pos.toInt();
        if (k >= kernel.length - 1) continue;
        final frac = pos - k;
        sum += input[i] * (kernel[k] + (kernel[k + 1] - kernel[k]) * frac);
      }
      out[j] = sum * cutoff;
    }
    return out;
  }

  /// Смена частоты дискретизации без изменения длительности.
  static AudioBuffer resample(AudioBuffer input, int targetRate) {
    if (targetRate == input.sampleRate) return input;
    final step = input.sampleRate / targetRate;
    final outLength = (input.frameCount / step).round();
    return AudioBuffer(
      sampleRate: targetRate,
      channelData: [
        for (final c in input.channelData) resampleChannel(c, step, outputLength: outLength),
      ],
    );
  }

  /// Изменение скорости в [rate] раз (длительность делится на [rate],
  /// высота тона меняется так же, как при ускорении плёнки).
  static AudioBuffer changeSpeed(AudioBuffer input, double rate) {
    if (rate == 1.0) return input.copy();
    final outLength = (input.frameCount / rate).round();
    return AudioBuffer(
      sampleRate: input.sampleRate,
      channelData: [
        for (final c in input.channelData) resampleChannel(c, rate, outputLength: outLength),
      ],
    );
  }
}
