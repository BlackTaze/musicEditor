import 'dart:math' as math;
import 'dart:typed_data';

import 'audio_buffer.dart';

/// Огибающая сигнала для отрисовки волны: минимум и максимум (по всем
/// каналам) в каждом из [length] равных интервалов.
class Waveform {
  Waveform({required this.min, required this.max, required this.duration});

  factory Waveform.fromBuffer(AudioBuffer pcm, {int buckets = 1200}) {
    final count = math.max(1, math.min(buckets, pcm.frameCount));
    final minValues = Float32List(count);
    final maxValues = Float32List(count);
    final frames = pcm.frameCount;
    for (var b = 0; b < count; b++) {
      final start = b * frames ~/ count;
      final end = math.max(start + 1, (b + 1) * frames ~/ count);
      var lo = 0.0, hi = 0.0;
      for (final channel in pcm.channelData) {
        for (var i = start; i < end && i < frames; i++) {
          final v = channel[i];
          if (v < lo) lo = v;
          if (v > hi) hi = v;
        }
      }
      minValues[b] = lo;
      maxValues[b] = hi;
    }
    return Waveform(min: minValues, max: maxValues, duration: pcm.duration);
  }

  final Float32List min;
  final Float32List max;
  final Duration duration;

  int get length => min.length;

  /// Максимальная амплитуда — для масштабирования тихих записей при отрисовке.
  late final double peak = () {
    var result = 0.0;
    for (var i = 0; i < length; i++) {
      result = math.max(result, math.max(max[i], -min[i]));
    }
    return result;
  }();
}
