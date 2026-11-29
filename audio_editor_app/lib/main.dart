import 'dart:io';
import 'dart:isolate';

import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/editor_controller.dart';
import 'src/platform/device_file_access.dart';
import 'src/platform/platform_mp3_backend.dart';
import 'src/platform/preview_player.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final onPhone = Platform.isIOS || Platform.isAndroid;
  final viewModel = EditorViewModel.standard(
    // На телефоне MP3 декодирует системный декодер, на компьютере — ffmpeg.
    mp3Backend: onPhone ? PlatformMp3Backend() : FfmpegMp3Backend(),
    // Декодирование, рендеринг и кодирование — в фоновом изоляте.
    runner: Isolate.run,
  );
  runApp(
    AudioEditorApp(
      controller: EditorController(viewModel: viewModel, files: DeviceFileAccess(), player: PlatformPreviewPlayer()),
    ),
  );
}
