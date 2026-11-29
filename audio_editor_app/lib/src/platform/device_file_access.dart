import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'file_access.dart';

/// Системный выбор файла (на iOS — «Файлы», включая iCloud) и папка
/// документов приложения для результатов.
class DeviceFileAccess implements FileAccess {
  static const extensions = ['mp3', 'flac', 'wav'];

  @override
  Future<String?> pickAudioFile() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Аудиофайл',
      type: FileType.custom,
      allowedExtensions: extensions,
    );
    return file?.path;
  }

  @override
  Future<String> outputDirectory() async => (await getApplicationDocumentsDirectory()).path;

  @override
  String get outputLocationHint => Platform.isIOS
      ? 'Файл лежит в приложении «Файлы» → «На iPhone» → «Аудиоредактор».'
      : 'Файл сохранён в папку документов приложения.';
}
