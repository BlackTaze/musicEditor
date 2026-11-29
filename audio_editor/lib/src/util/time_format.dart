import '../domain/time_range.dart';

/// Форматирует длительность как `м:сс.ммм` (или `ч:мм:сс.ммм`).
String formatDuration(Duration duration) {
  final negative = duration.isNegative;
  final totalMs = (duration.inMicroseconds.abs() / 1000).round();
  final ms = totalMs % 1000;
  final totalSeconds = totalMs ~/ 1000;
  final seconds = totalSeconds % 60;
  final minutes = (totalSeconds ~/ 60) % 60;
  final hours = totalSeconds ~/ 3600;
  final mm = hours > 0 ? minutes.toString().padLeft(2, '0') : '$minutes';
  final body = '${hours > 0 ? '$hours:' : ''}$mm:'
      '${seconds.toString().padLeft(2, '0')}.${ms.toString().padLeft(3, '0')}';
  return negative ? '-$body' : body;
}

/// Секунды с тремя знаками после точки.
String formatSeconds(Duration duration) => (duration.inMicroseconds / 1e6).toStringAsFixed(3);

/// Разбирает отметку времени: `83.5`, `1:23.5`, `0:01:23.5` (запятая тоже
/// допускается как десятичный разделитель).
Duration parseTimecode(String input) {
  final text = input.trim().replaceAll(',', '.');
  if (text.isEmpty) {
    throw const FormatException('Пустое значение времени');
  }
  final parts = text.split(':');
  if (parts.length > 3) {
    throw FormatException('Неверный формат времени: «$input»');
  }
  var seconds = 0.0;
  for (final part in parts) {
    final value = double.tryParse(part);
    if (value == null || value.isNaN || value.isInfinite || value < 0) {
      throw FormatException('Неверный формат времени: «$input»');
    }
    seconds = seconds * 60 + value;
  }
  return Duration(microseconds: (seconds * 1e6).round());
}

final _rangeSeparator = RegExp(r'\s*[-–—]\s*|\s+');
const _endWords = {'end', 'конец', 'к'};

/// Разбирает диапазон «начало конец» / «начало-конец». Вместо конца можно
/// написать `конец` (или `end`) — тогда используется [trackDuration].
TimeRange parseTimeRange(String input, {Duration? trackDuration}) {
  final parts = input.trim().split(_rangeSeparator).where((p) => p.isNotEmpty).toList();
  if (parts.length != 2) {
    throw const FormatException('Нужно указать начало и конец фрагмента, например «0:10 0:25» или «10-25.5»');
  }
  final start = parseTimecode(parts[0]);
  final Duration end;
  if (_endWords.contains(parts[1].toLowerCase())) {
    if (trackDuration == null) {
      throw const FormatException('Длительность трека неизвестна');
    }
    end = trackDuration;
  } else {
    end = parseTimecode(parts[1]);
  }
  return TimeRange(start, end);
}
