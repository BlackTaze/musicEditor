import '../domain/audio_project.dart';

/// Базовая команда редактирования (паттерн «Команда» + «Хранитель»).
///
/// Перед выполнением сохраняется снимок `before`, после — `after`.
/// Отмена восстанавливает `before`, повтор — `after`, поэтому конкретным
/// командам достаточно реализовать только [perform].
abstract class EditCommand {
  EditCommand(this.project);

  final AudioProject project;
  ProjectSnapshot? before;
  ProjectSnapshot? after;

  /// Описание для истории действий.
  String get description;

  /// Изменяет проект. Должен проверять предусловия до первых изменений;
  /// если всё же бросит исключение — проект будет откатан к снимку.
  void perform();

  void execute() {
    final redoState = after;
    if (redoState != null) {
      project.restoreSnapshot(redoState);
      return;
    }
    final snapshot = project.createSnapshot();
    try {
      perform();
    } catch (_) {
      project.restoreSnapshot(snapshot);
      rethrow;
    }
    before = snapshot;
    after = project.createSnapshot();
  }

  void undo() {
    final snapshot = before;
    if (snapshot == null) {
      throw StateError('Команда «$description» ещё не выполнялась');
    }
    project.restoreSnapshot(snapshot);
  }
}
