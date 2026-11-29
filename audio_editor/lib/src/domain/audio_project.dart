import '../errors.dart';
import '../util/time_format.dart';
import 'audio_file_metadata.dart';
import 'audio_fragment.dart';
import 'time_range.dart';

/// Неизменяемый снимок фрагментов проекта (паттерн «Хранитель»).
class ProjectSnapshot {
  ProjectSnapshot(Iterable<AudioFragment> fragments) : fragments = List.unmodifiable(fragments.map((f) => f.copy()));

  final List<AudioFragment> fragments;
}

/// Открытый в редакторе проект: метаданные файла и набор фрагментов.
///
/// Фрагменты не пересекаются и всегда отсортированы по началу.
class AudioProject {
  AudioProject(this.metadata);

  final AudioFileMetadata metadata;
  final List<AudioFragment> _fragments = [];
  int _nextId = 1;

  List<AudioFragment> get fragments => List.unmodifiable(_fragments);

  List<AudioFragment> get selectedFragments => [
        for (final f in _fragments)
          if (f.isSelected) f
      ];

  Duration get duration => metadata.duration;

  AudioFragment? fragmentById(String id) {
    final key = normalizeFragmentId(id);
    for (final fragment in _fragments) {
      if (fragment.id == key) return fragment;
    }
    return null;
  }

  AudioFragment requireFragment(String id) =>
      fragmentById(id) ?? (throw EditorStateException('Фрагмент «$id» не найден'));

  AudioFragment? findByRange(TimeRange range) {
    for (final fragment in _fragments) {
      if (fragment.range == range) return fragment;
    }
    return null;
  }

  /// Проверяет, что диапазон лежит внутри трека и не пересекает другие фрагменты.
  void validateRange(TimeRange range) {
    if (range.end > duration) {
      throw EditorStateException('Фрагмент $range выходит за пределы трека '
          '(длительность ${formatDuration(duration)})');
    }
    for (final fragment in _fragments) {
      if (fragment.range.overlaps(range)) {
        throw EditorStateException('Диапазон $range пересекается с фрагментом ${fragment.id} (${fragment.range})');
      }
    }
  }

  AudioFragment addFragment(TimeRange range) {
    validateRange(range);
    final fragment = AudioFragment(id: 'F${_nextId++}', range: range);
    _fragments.add(fragment);
    _sort();
    return fragment;
  }

  void removeFragments(Iterable<String> ids) {
    final keys = {for (final id in ids) requireFragment(id).id};
    _fragments.removeWhere((f) => keys.contains(f.id));
  }

  void select(Iterable<String> ids, {bool additive = false}) {
    final keys = {for (final id in ids) requireFragment(id).id};
    for (final fragment in _fragments) {
      if (keys.contains(fragment.id)) {
        fragment.isSelected = true;
      } else if (!additive) {
        fragment.isSelected = false;
      }
    }
  }

  void toggleSelection(String id) {
    final fragment = requireFragment(id);
    fragment.isSelected = !fragment.isSelected;
  }

  void selectAll() {
    for (final fragment in _fragments) {
      fragment.isSelected = true;
    }
  }

  void clearSelection() {
    for (final fragment in _fragments) {
      fragment.isSelected = false;
    }
  }

  ProjectSnapshot createSnapshot() => ProjectSnapshot(_fragments);

  /// Восстанавливает фрагменты из снимка. Текущее выделение сохраняется
  /// для фрагментов, которые существуют и сейчас: выбор — не правка, его
  /// не нужно «отменять».
  void restoreSnapshot(ProjectSnapshot snapshot) {
    final selection = {for (final f in _fragments) f.id: f.isSelected};
    _fragments
      ..clear()
      ..addAll(snapshot.fragments.map((f) {
        final copy = f.copy();
        final selected = selection[copy.id];
        if (selected != null) copy.isSelected = selected;
        return copy;
      }));
    _sort();
  }

  void _sort() => _fragments.sort((a, b) => a.range.start.compareTo(b.range.start));
}

/// Приводит пользовательский ввод `f2`, `2`, ` F2 ` к виду `F2`.
String normalizeFragmentId(String id) {
  final key = id.trim().toUpperCase();
  return RegExp(r'^\d+$').hasMatch(key) ? 'F$key' : key;
}
