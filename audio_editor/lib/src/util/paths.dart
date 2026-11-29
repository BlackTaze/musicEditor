/// Минимальные операции с путями без внешних зависимостей.
library;

int _lastSeparator(String path) {
  final slash = path.lastIndexOf('/');
  final backslash = path.lastIndexOf('\\');
  return slash > backslash ? slash : backslash;
}

/// Имя файла с расширением.
String fileName(String path) {
  var p = path;
  while (p.length > 1 && (p.endsWith('/') || p.endsWith('\\'))) {
    p = p.substring(0, p.length - 1);
  }
  final i = _lastSeparator(p);
  return i < 0 ? p : p.substring(i + 1);
}

/// Расширение в нижнем регистре без точки (или пустая строка).
String fileExtension(String path) {
  final name = fileName(path);
  final i = name.lastIndexOf('.');
  return i <= 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// Имя файла без расширения.
String fileStem(String path) {
  final name = fileName(path);
  final i = name.lastIndexOf('.');
  return i <= 0 ? name : name.substring(0, i);
}

/// Каталог файла (`.` для относительного имени без каталога).
String directoryOf(String path) {
  final i = _lastSeparator(path);
  if (i < 0) return '.';
  if (i == 0) return path.substring(0, 1);
  return path.substring(0, i);
}

String joinPath(String directory, String name) {
  if (directory.isEmpty || directory == '.') return name;
  if (directory.endsWith('/') || directory.endsWith('\\')) return '$directory$name';
  return '$directory/$name';
}
