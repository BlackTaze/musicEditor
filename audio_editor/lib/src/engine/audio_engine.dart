import 'dart:math' as math;
import 'dart:typed_data';

import '../audio/audio_buffer.dart';
import '../audio/decoded_audio.dart';
import '../domain/audio_fragment.dart';
import '../domain/audio_project.dart';
import '../operations/operation_params.dart';
import '../operations/operation_registry.dart';

/// Рендеринг проекта: исходный PCM + преобразования фрагментов → итоговый PCM.
///
/// Трек проходится по исходной временной шкале. Участки вне фрагментов
/// копируются как есть, фрагменты прогоняются через цепочку операций.
/// На стыках изменённых участков делается короткий кроссфейд, чтобы не было
/// щелчков; неизменённые соседние участки склеиваются побайтно точно.
class AudioEngine {
  AudioEngine(this.operations, {this.crossfade = const Duration(milliseconds: 5)});

  final OperationRegistry operations;
  final Duration crossfade;

  AudioBuffer renderProject(AudioProject project, DecodedAudio source) {
    final pcm = source.pcm;
    final fragments = project.fragments;
    final isolated = {
      for (final f in fragments)
        if (_isolates(f)) f.id,
    };

    final pieces = <_Piece>[];
    var cursor = 0;
    for (final fragment in fragments) {
      final start = math.max(cursor, pcm.frameAt(fragment.range.start));
      final end = math.max(start, pcm.frameAt(fragment.range.end));
      if (isolated.isEmpty && start > cursor) {
        pieces.add(_Piece(pcm.slice(cursor, start), cursor, start, modified: false));
      }
      if (isolated.isEmpty || isolated.contains(fragment.id)) {
        final rendered = renderFragment(fragment, pcm.slice(start, end));
        pieces.add(_Piece(rendered, start, end, modified: fragment.hasActiveTransformations));
      }
      cursor = end;
    }
    if (isolated.isEmpty && cursor < pcm.frameCount) {
      pieces.add(_Piece(pcm.slice(cursor, pcm.frameCount), cursor, pcm.frameCount, modified: false));
    }
    return _assemble(pieces, pcm.sampleRate, pcm.channels);
  }

  /// Прогоняет звук фрагмента через все включённые преобразования по порядку.
  AudioBuffer renderFragment(AudioFragment fragment, AudioBuffer audio) {
    var buffer = audio;
    for (final transformation in fragment.transformations) {
      if (!transformation.enabled) continue;
      buffer = applyOperationToBuffer(buffer, transformation.operationId, transformation.params);
    }
    return buffer;
  }

  AudioBuffer applyOperationToBuffer(AudioBuffer buffer, String operationId, OperationParams params) {
    final operation = operations.create(operationId);
    if (!operation.accepts(params)) {
      throw ArgumentError('Параметры ${params.runtimeType} не подходят для «${operation.displayName}»');
    }
    final result = operation.apply(buffer, params);
    if (result.sampleRate != buffer.sampleRate || result.channels != buffer.channels) {
      throw StateError('Операция «${operation.displayName}» изменила формат PCM');
    }
    return result;
  }

  bool _isolates(AudioFragment fragment) {
    for (final t in fragment.transformations) {
      if (t.enabled && operations.contains(t.operationId)) {
        if (operations.create(t.operationId).isolatesFragment(t.params)) return true;
      }
    }
    return false;
  }

  AudioBuffer _assemble(List<_Piece> pieces, int sampleRate, int channels) {
    final parts = [
      for (final p in pieces)
        if (!p.audio.isEmpty) p
    ];
    if (parts.isEmpty) {
      return AudioBuffer.silent(sampleRate: sampleRate, channels: channels, frames: 0);
    }
    final fadeFrames = (crossfade.inMicroseconds * sampleRate / 1e6).round();
    final overlaps = List<int>.filled(parts.length, 0);
    var total = parts.first.audio.frameCount;
    for (var i = 1; i < parts.length; i++) {
      final previous = parts[i - 1], current = parts[i];
      final seamless = !previous.modified && !current.modified && previous.sourceEnd == current.sourceStart;
      if (!seamless && fadeFrames > 0) {
        overlaps[i] = math.min(
          fadeFrames,
          math.min(previous.audio.frameCount ~/ 2, current.audio.frameCount ~/ 2),
        );
      }
      total += current.audio.frameCount - overlaps[i];
    }

    final out = List.generate(channels, (_) => Float32List(total));
    var position = 0;
    for (var i = 0; i < parts.length; i++) {
      final audio = parts[i].audio;
      final overlap = overlaps[i];
      final start = position - overlap;
      for (var c = 0; c < channels; c++) {
        final src = audio.channelData[c];
        final dst = out[c];
        for (var k = 0; k < overlap; k++) {
          final w = (k + 1) / (overlap + 1);
          dst[start + k] = dst[start + k] * (1 - w) + src[k] * w;
        }
        dst.setRange(start + overlap, start + src.length, src, overlap);
      }
      position = start + audio.frameCount;
    }
    return AudioBuffer(sampleRate: sampleRate, channelData: out);
  }
}

class _Piece {
  _Piece(this.audio, this.sourceStart, this.sourceEnd, {required this.modified});

  final AudioBuffer audio;
  final int sourceStart;
  final int sourceEnd;
  final bool modified;
}
