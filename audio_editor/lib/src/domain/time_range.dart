import '../util/time_format.dart';

/// Полуинтервал `[start, end)` на временной шкале **исходного** файла.
class TimeRange {
  TimeRange(this.start, this.end) {
    if (start.isNegative) {
      throw ArgumentError('Начало фрагмента не может быть отрицательным');
    }
    if (end <= start) {
      throw ArgumentError('Конец фрагмента (${formatDuration(end)}) должен быть '
          'позже начала (${formatDuration(start)})');
    }
  }

  factory TimeRange.seconds(num start, num end) => TimeRange(
        Duration(microseconds: (start * 1e6).round()),
        Duration(microseconds: (end * 1e6).round()),
      );

  final Duration start;
  final Duration end;

  Duration get length => end - start;

  bool overlaps(TimeRange other) => start < other.end && other.start < end;

  bool contains(Duration time) => time >= start && time < end;

  @override
  bool operator ==(Object other) => other is TimeRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '${formatDuration(start)} – ${formatDuration(end)}';
}
