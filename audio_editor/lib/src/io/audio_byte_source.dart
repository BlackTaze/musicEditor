import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../util/paths.dart';

/// Источник байт аудиофайла. Каждое обращение к [bytes] открывает новый
/// поток, поэтому кодек может сначала прочитать заголовки, а затем —
/// ещё раз пройти поток для декодирования.
class AudioByteSource {
  AudioByteSource._(this.path, this._open, {this.length, this.isFile = false});

  factory AudioByteSource.file(String path) {
    final file = File(path);
    return AudioByteSource._(
      path,
      () => file.openRead().map(_asBytes),
      length: file.existsSync() ? file.lengthSync() : null,
      isFile: true,
    );
  }

  /// Источник — файл на диске по пути [path].
  final bool isFile;

  factory AudioByteSource.memory(Uint8List data, {String name = 'memory', int chunkSize = 64 * 1024}) =>
      AudioByteSource._(name, () => _chunked(data, chunkSize), length: data.length);

  /// Произвольный поток (например, из сети или платформенного канала Flutter).
  factory AudioByteSource.stream(String name, Stream<Uint8List> Function() open, {int? length}) =>
      AudioByteSource._(name, open, length: length);

  /// Путь или имя источника (используется для расширения и названия по умолчанию).
  final String path;

  /// Размер в байтах, если известен.
  final int? length;
  final Stream<Uint8List> Function() _open;

  /// Новый поток байт с начала файла.
  Stream<Uint8List> get bytes => _open();

  String get name => fileName(path);

  String get extension => fileExtension(path);

  /// Первые [count] байт, начиная со смещения [offset] (для определения формата).
  Future<Uint8List> readHead(int count, {int offset = 0}) async {
    final builder = BytesBuilder(copy: true);
    var skipped = 0;
    await for (final chunk in bytes) {
      var start = 0;
      if (skipped < offset) {
        final skip = math.min(offset - skipped, chunk.length);
        skipped += skip;
        start = skip;
        if (start >= chunk.length) continue;
      }
      final end = math.min(chunk.length, start + count - builder.length);
      builder.add(Uint8List.sublistView(chunk, start, end));
      if (builder.length >= count) break;
    }
    return builder.takeBytes();
  }
}

Uint8List _asBytes(List<int> chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk);

Stream<Uint8List> _chunked(Uint8List data, int size) async* {
  for (var i = 0; i < data.length; i += size) {
    yield Uint8List.sublistView(data, i, math.min(data.length, i + size));
  }
}
