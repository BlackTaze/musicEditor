import 'dart:io';

import '../app/editor_view_model.dart';
import '../codecs/mp3/ffmpeg_mp3_backend.dart';
import '../errors.dart';
import 'console_io.dart';
import 'editor_screen.dart';

/// Консольное приложение — аналог `AudioEditorApp` из UML.
class AudioEditorApp {
  AudioEditorApp({ConsoleIO? io, this.configure}) : io = io ?? StdioConsole();

  final ConsoleIO io;

  /// Точка расширения: регистрация собственных операций и кодеков.
  final void Function(EditorViewModel viewModel)? configure;

  static const usage = '''
Использование: dart run audio_editor [файл] [--ffmpeg=путь]

  файл           MP3, FLAC или WAV, который открыть сразу
  --ffmpeg=путь  исполняемый файл ffmpeg для MP3 (иначе AUDIO_EDITOR_FFMPEG или PATH)
  -h, --help     эта справка''';

  Future<int> run(List<String> arguments) async {
    String? file;
    String? ffmpeg;
    for (final argument in arguments) {
      if (argument == '-h' || argument == '--help') {
        io.writeln(usage);
        return 0;
      } else if (argument.startsWith('--ffmpeg=')) {
        ffmpeg = argument.substring('--ffmpeg='.length);
      } else if (argument.startsWith('-')) {
        io.writeln('Неизвестный параметр $argument\n\n$usage');
        return 64;
      } else {
        file = argument;
      }
    }

    final viewModel = EditorViewModel.standard(mp3Backend: FfmpegMp3Backend(executable: ffmpeg));
    configure?.call(viewModel);
    final screen = EditorScreen(viewModel, io);

    if (file != null) await _guard(() => screen.openFile(file));
    while (true) {
      io
        ..writeln(screen.build())
        ..write('> ');
      final choice = io.readLine();
      if (choice == null) break;
      var keepRunning = true;
      await _guard(() async => keepRunning = await screen.handle(choice));
      if (!keepRunning) break;
    }
    io.writeln('\nДо встречи!');
    return 0;
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on FileSystemException catch (e) {
      io.writeln('Ошибка файловой системы: ${e.message}${e.path == null ? '' : ' (${e.path})'}'
          '${e.osError == null ? '' : ': ${e.osError!.message}'}');
    } on Object catch (e) {
      io.writeln('Ошибка: ${describeError(e)}');
    }
  }
}
