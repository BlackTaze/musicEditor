import 'package:audio_editor/audio_editor.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final pcm = sineBuffer(seconds: 2);
  final source = DecodedAudio(
    metadata: AudioFileMetadata(title: 't', format: 'wav', duration: pcm.duration, sampleRate: 44100, channels: 2),
    pcm: pcm,
  );
  final registry = OperationRegistry.withBuiltins();
  final engine = AudioEngine(registry);

  AudioProject project() => AudioProject(source.metadata);

  void add(AudioProject p, String id, OperationParams params, String fragment) =>
      ApplyOperationCommand(p, targetIds: [fragment], operation: registry.create(id), params: params).execute();

  test('без преобразований результат совпадает с исходником побитно', () {
    final p = project()
      ..addFragment(TimeRange.seconds(0.5, 1))
      ..addFragment(TimeRange.seconds(1.2, 1.4));
    final out = engine.renderProject(p, source);
    expect(out.frameCount, pcm.frameCount);
    expect(out.channelData[1], pcm.channelData[1]);
  });

  test('вырезание удаляет фрагмент (с учётом кроссфейда 5 мс)', () {
    final p = project()..addFragment(TimeRange.seconds(0.5, 1));
    add(p, 'cut', const CutParams(), 'F1');
    final out = engine.renderProject(p, source);
    final fade = (0.005 * 44100).round();
    expect(out.frameCount, pcm.frameCount - 22050 - fade);
    expect(out.channelData[0][100], pcm.channelData[0][100]);
    expect(out.channelData[0].last, pcm.channelData[0].last);
  });

  test('вырезание «оставить только фрагмент» обрезает трек', () {
    final p = project()
      ..addFragment(TimeRange.seconds(0.5, 1))
      ..addFragment(TimeRange.seconds(1.5, 1.6));
    add(p, 'cut', const CutParams(removeSelected: false), 'F1');
    final out = engine.renderProject(p, source);
    expect(out.frameCount, 22050);
    expect(out.channelData[0][0], pcm.channelData[0][22050]);
  });

  test('цепочка: дублирование, затем ускорение', () {
    final p = project()..addFragment(TimeRange.seconds(0, 1));
    add(p, 'duplicate', DuplicateParams(count: 1), 'F1');
    add(p, 'speed', SpeedParams(rate: 2), 'F1');
    final out = engine.renderProject(p, source);
    final fade = (0.005 * 44100).round();
    // 1 с ×2 копии / 2 = 1 с, плюс оставшаяся 1 с исходника минус кроссфейд.
    expect(out.frameCount, 44100 + 44100 - fade);
  });

  test('выключенное преобразование не применяется', () {
    final p = project()..addFragment(TimeRange.seconds(0, 1));
    add(p, 'cut', const CutParams(), 'F1');
    ToggleTransformationCommand(p, 'F1', 0, false).execute();
    expect(engine.renderProject(p, source).channelData[0], pcm.channelData[0]);
  });
}
