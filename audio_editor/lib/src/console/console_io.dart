import 'dart:convert';
import 'dart:io';

/// Ввод-вывод консоли (абстракция нужна для тестов экрана).
abstract class ConsoleIO {
  void write(String text);

  void writeln([String text = '']);

  /// Строка ввода без перевода строки; `null` — конец ввода.
  String? readLine();
}

class StdioConsole implements ConsoleIO {
  @override
  void write(String text) => stdout.write(text);

  @override
  void writeln([String text = '']) => stdout.writeln(text);

  @override
  String? readLine() => stdin.readLineSync(encoding: utf8);
}

/// Нормализация пути, введённого пользователем: кавычки, `~`, экранированные
/// пробелы (так macOS-терминал вставляет перетащенный файл).
String normalizeUserPath(String input) {
  var path = input.trim();
  if (path.length >= 2 &&
      ((path.startsWith('"') && path.endsWith('"')) || (path.startsWith("'") && path.endsWith("'")))) {
    path = path.substring(1, path.length - 1);
  }
  path = path.replaceAll(r'\ ', ' ');
  final home = Platform.environment['HOME'];
  if (home != null && (path == '~' || path.startsWith('~/'))) {
    path = home + path.substring(1);
  }
  return path;
}
