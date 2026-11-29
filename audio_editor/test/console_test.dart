import 'dart:io';

import 'package:audio_editor/audio_editor.dart';
import 'package:audio_editor/console.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late Directory dir;
  late String input;

  setUp(() async {
    dir = createTempDir();
    input = '${dir.path}/source.wav';
    final pcm = sineBuffer(seconds: 2);
    await File(input).writeAsBytes(await collect(const WavCodec().encode(pcm, const ExportSettings(format: 'wav'),
        metadata: AudioFileMetadata(
            title: 'Исходник', format: 'wav', duration: pcm.duration, sampleRate: 44100, channels: 2))));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('полный сценарий: открыть → фрагменты → операции → отмена → сохранить', () async {
    final output = '${dir.path}/result.flac';
    final console = ScriptedConsole([
      '1', input, // открыть
      '2', '0.2 0.5', // F1
      '4', '3', '2', // дублирование ×2
      '2', '1-1.2', // F2
      '4', '1', '0,5', // замедление ×0.5
      '4', '4', '', '', '0.4', '', '2', // реверберация: доля 0.4, фильтр «lowpass»
      '6', // отмена реверберации
      '7', // повтор
      '6', // снова отмена
      '3', 'F1 F2',
      '4', '6', '100:3:1', // эквалайзер на оба фрагмента
      'i',
      's', '2', '', '', output, // сохранить во FLAC
      '0',
    ]);
    final code = await AudioEditorApp(io: console).run([]);
    final log = console.output.toString();
    expect(code, 0);
    expect(log, isNot(contains('Ошибка')), reason: log);
    expect(log, contains('Название трека: Исходник'));
    expect(log, contains('Отменено: «Реверберация» → F2'));
    expect(log, contains('Сохранено'));

    final saved = await FlacCodec().decode(AudioByteSource.file(output));
    // 2 с + (0.3 с × 2 копии) + (0.2 с / 0.5 − 0.2 с) − 4 кроссфейда по 5 мс
    expect(saved.pcm.duration.inMilliseconds, closeTo(2000 + 600 + 200 - 20, 2));
    expect(saved.metadata.title, 'Исходник');
  });

  test('ошибки ввода не роняют приложение', () async {
    final console = ScriptedConsole([
      '4', // нет файла
      '1', '${dir.path}/missing.mp3',
      '1', input,
      '2', '5 10', // за пределами трека
      '2', 'abc',
      '4', // нет выбора
      '9',
      'zzz',
      '0',
    ]);
    expect(await AudioEditorApp(io: console).run([]), 0);
    final log = console.output.toString();
    expect(log, contains('Сначала откройте аудиофайл'));
    expect(log, contains('Файл не найден'));
    expect(log, contains('выходит за пределы трека'));
    expect(log, contains('Не выбран ни один фрагмент'));
    expect(log, contains('Неизвестная команда'));
  });
}
