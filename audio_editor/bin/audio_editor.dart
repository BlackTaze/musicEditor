import 'dart:io';

import 'package:audio_editor/console.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await AudioEditorApp().run(arguments);
}
