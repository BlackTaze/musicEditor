import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:audio_editor_app/src/app.dart';
import 'package:audio_editor_app/src/editor_controller.dart';
import 'package:audio_editor_app/src/platform/file_access.dart';
import 'package:audio_editor_app/src/platform/preview_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// MP3-бэкенд как на телефоне: кодирования нет.
class FakeMp3Backend implements Mp3Backend {
  @override
  String get name => 'тест';

  @override
  bool get supportsBackgroundIsolate => true;

  @override
  Future<String?> checkAvailability({bool forEncoding = false}) async =>
      forEncoding ? 'нет MP3-кодера на устройстве' : null;

  @override
  Stream<Uint8List> decode(
    Stream<Uint8List> mp3, {
    required int sampleRate,
    required int channels,
    String? sourcePath,
  }) => throw UnimplementedError();

  @override
  Stream<Uint8List> encode(
    Stream<Uint8List> pcm, {
    required int sampleRate,
    required int channels,
    required int bitrateKbps,
  }) => throw UnimplementedError();
}

class FakePreviewPlayer implements PreviewPlayer {
  final played = <String>[];
  int stops = 0;
  void Function()? completed;

  @override
  set onCompleted(void Function()? callback) => completed = callback;

  @override
  Future<void> play(String path) async => played.add(path);

  @override
  Future<void> stop() async => stops++;
}

class FakeFileAccess implements FileAccess {
  FakeFileAccess(this.input, this.output);

  final String input;
  final String output;

  @override
  Future<String?> pickAudioFile() async => input;

  @override
  Future<String> outputDirectory() async => output;

  @override
  String get outputLocationHint => 'Тестовая папка';
}

/// Ждёт появления виджета, давая завершиться настоящему файловому вводу-выводу.
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) fail('Не дождались: $finder');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Убирает всплывающие подсказки, которые могут перекрыть нижнюю часть экрана.
Future<void> dismissSnackBars(WidgetTester tester) async {
  tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

void main() {
  late Directory dir;
  late String input;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('audio_editor_app_test_');
    input = '${dir.path}/test.wav';
    const rate = 44100;
    final pcm = AudioBuffer(
      sampleRate: rate,
      channelData: [
        for (var c = 0; c < 2; c++)
          Float32List.fromList([for (var i = 0; i < rate * 3; i++) 0.5 * math.sin(2 * math.pi * 440 * i / rate)]),
      ],
    );
    final sink = File(input).openWrite();
    await sink.addStream(
      const WavCodec().encode(
        pcm,
        const ExportSettings(format: 'wav'),
        metadata: const AudioFileMetadata(
          title: 'Тестовый трек',
          format: 'wav',
          duration: Duration.zero,
          sampleRate: rate,
          channels: 2,
        ),
      ),
    );
    await sink.close();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  EditorController buildController([FakePreviewPlayer? player]) => EditorController(
    viewModel: EditorViewModel.standard(mp3Backend: FakeMp3Backend()),
    files: FakeFileAccess(input, '${dir.path}/out'),
    player: player ?? FakePreviewPlayer(),
  );

  testWidgets('полный сценарий: открыть → фрагмент → операция → отмена → сохранить', (tester) async {
    final controller = buildController();
    await tester.pumpWidget(AudioEditorApp(controller: controller));
    expect(find.text('Мобильный аудиоредактор'), findsOneWidget);

    // Открыть аудиофайл → прочитать заголовки → показать название трека.
    await tester.tap(find.byKey(const Key('open-file')));
    await pumpUntilFound(tester, find.text('Фрагменты (0)'));
    expect(find.text('Тестовый трек'), findsOneWidget);

    // Выделение пальцем на волне и создание фрагмента.
    await tester.drag(find.byKey(const Key('waveform')), const Offset(200, 0));
    await tester.pump();
    expect(controller.pendingRange, isNotNull);
    await tester.tap(find.byKey(const Key('create-fragment')));
    await tester.pumpAndSettle();
    expect(find.text('Фрагменты (1)'), findsOneWidget);
    expect(find.byKey(const Key('fragment-F1')), findsOneWidget);
    expect(controller.viewModel.selectedFragments.single.id, 'F1');

    // Выделение поверх существующего фрагмента создать нельзя.
    await tester.drag(find.byKey(const Key('waveform')), const Offset(100, 0));
    await tester.pump();
    expect(find.text('Пересекается с F1'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('create-fragment'))).onPressed, isNull);
    await tester.tapAt(tester.getTopLeft(find.byKey(const Key('waveform'))) + const Offset(5, 20));
    await tester.pump();
    expect(controller.pendingRange, isNull);

    // Выбрать операцию → задать параметры → применить.
    await tester.tap(find.byKey(const Key('apply')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('operation-reverb')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('operation-reverb')));
    await tester.pumpAndSettle();
    expect(find.text('Размер помещения'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('highpass'), 150, scrollable: find.byType(Scrollable).last);
    expect(find.text('Фильтр хвоста'), findsOneWidget);
    await tester.tap(find.text('highpass'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('apply-operation')));
    await tester.pumpAndSettle();
    final reverbRow = find.textContaining('фильтр highpass', findRichText: true);
    expect(reverbRow, findsOneWidget);

    // Отмена и повтор.
    await tester.tap(find.byKey(const Key('undo')));
    await tester.pumpAndSettle();
    expect(reverbRow, findsNothing);
    await tester.tap(find.byKey(const Key('redo')));
    await tester.pumpAndSettle();
    expect(reverbRow, findsOneWidget);

    // Выключение преобразования переключателем.
    await dismissSnackBars(tester);
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(controller.viewModel.fragments.single.transformations.single.enabled, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    // Точный ввод диапазона.
    await tester.tap(find.byKey(const Key('add-range')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('range-start')), '0:00.100');
    await tester.enterText(find.byKey(const Key('range-end')), '0,3');
    await tester.tap(find.byKey(const Key('range-ok')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-fragment')));
    await tester.pumpAndSettle();
    expect(controller.viewModel.fragments.first.range, TimeRange.seconds(0.1, 0.3));

    // Дублирование для F2 с двумя копиями.
    await tester.tap(find.byKey(const Key('apply')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('operation-duplicate')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('operation-duplicate')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(30, 0));
    await tester.pump();
    final copies = (controller.viewModel.defaultParamsFor('duplicate') as DuplicateParams).count;
    await tester.tap(find.byKey(const Key('apply-operation')));
    await tester.pumpAndSettle();
    final applied = controller.viewModel.fragments.first.transformations.single.params as DuplicateParams;
    expect(applied.count, greaterThan(copies));

    // Сохранение: MP3 недоступен (как на телефоне), выбираем FLAC.
    await tester.tap(find.byKey(const Key('save')));
    await pumpUntilFound(tester, find.text('Сохранение'));
    await tester.tap(find.text('MP3'));
    await tester.pumpAndSettle();
    expect(find.text('нет MP3-кодера на устройстве'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('export-confirm'))).onPressed, isNull);
    await tester.tap(find.text('FLAC'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('export-name')), 'результат');
    await tester.tap(find.byKey(const Key('export-confirm')));
    await pumpUntilFound(tester, find.text('Файл сохранён'));
    final savedPath = '${dir.path}/out/результат.flac';
    expect(File(savedPath).existsSync(), isTrue);

    final saved = await tester.runAsync(() => FlacCodec().decode(AudioByteSource.file(savedPath)));
    expect(saved!.metadata.title, 'Тестовый трек');
    // 3 с + копии F2 по 0.2 с − 4 стыка с кроссфейдом по 5 мс.
    final extra = 0.2 * applied.count;
    expect(saved.pcm.duration.inMilliseconds, closeTo((3 + extra) * 1000 - 20, 3));
  });

  testWidgets('удаление и сброс с подтверждением', (tester) async {
    final controller = buildController();
    await tester.pumpWidget(AudioEditorApp(controller: controller));
    await tester.tap(find.byKey(const Key('open-file')));
    await pumpUntilFound(tester, find.text('Фрагменты (0)'));

    controller.createFragment(TimeRange.seconds(1, 2));
    controller.viewModel.applyOperation('cut');
    await tester.pumpAndSettle();
    final cutRow = find.textContaining('фрагмент удалён', findRichText: true);
    expect(cutRow, findsOneWidget);

    await tester.tap(find.byKey(const Key('reset')));
    await tester.pumpAndSettle();
    expect(cutRow, findsNothing);
    expect(find.text('Без преобразований'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('Фрагменты (0)'), findsOneWidget);
    expect(find.text('Выберите фрагмент, чтобы применить к нему операцию'), findsOneWidget);
  });

  testWidgets('кнопки «Слушать»: весь трек и фрагмент, повторное нажатие — стоп', (tester) async {
    final player = FakePreviewPlayer();
    final controller = buildController(player);
    await tester.pumpWidget(AudioEditorApp(controller: controller));
    await tester.tap(find.byKey(const Key('open-file')));
    await pumpUntilFound(tester, find.text('Фрагменты (0)'));

    // Весь трек: сборка в WAV и проигрывание.
    await tester.tap(find.byKey(const Key('play-track')));
    await pumpUntilFound(tester, find.text('Стоп'));
    expect(player.played, hasLength(1));
    final track = await tester.runAsync(() => const WavCodec().decode(AudioByteSource.file(player.played.single)));
    expect(track!.pcm.duration.inMilliseconds, closeTo(3000, 2));

    // Повторное нажатие останавливает.
    await tester.tap(find.byKey(const Key('play-track')));
    await tester.pumpAndSettle();
    expect(find.text('Слушать'), findsOneWidget);
    expect(controller.playing, isNull);

    // Без правок повторное «Слушать» не пересобирает файл.
    await tester.tap(find.byKey(const Key('play-track')));
    await pumpUntilFound(tester, find.text('Стоп'));
    expect(player.played.toSet(), hasLength(1));
    player.completed!(); // трек доиграл
    await tester.pumpAndSettle();
    expect(find.text('Слушать'), findsOneWidget);

    // Фрагмент с дублированием звучит дважды дольше.
    controller.createFragment(TimeRange.seconds(1, 1.5));
    controller.viewModel.applyOperation('duplicate');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('play-F1')));
    await pumpUntilFound(tester, find.byIcon(Icons.stop_circle_outlined));
    final fragment = await tester.runAsync(() => const WavCodec().decode(AudioByteSource.file(player.played.last)));
    expect(fragment!.pcm.duration.inMilliseconds, closeTo(1000, 2));
    expect(controller.isPlaying('F1'), isTrue);
  });
}
