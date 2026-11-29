import 'edit_command.dart';

/// История правок: стеки отмены и повтора.
class CommandHistory {
  CommandHistory({this.limit = 200});

  /// Максимальная глубина отмены.
  final int limit;
  final List<EditCommand> _undo = [];
  final List<EditCommand> _redo = [];
  int _version = 0;

  /// Растёт при каждом изменении проекта (выполнение, отмена, повтор) —
  /// по нему удобно понять, что ранее собранный результат устарел.
  int get version => _version;

  List<EditCommand> get undoStack => List.unmodifiable(_undo);
  List<EditCommand> get redoStack => List.unmodifiable(_redo);
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void execute(EditCommand command) {
    command.execute();
    _undo.add(command);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
    _version++;
  }

  /// Отменяет последнее действие; `null`, если отменять нечего.
  EditCommand? undo() {
    if (_undo.isEmpty) return null;
    final command = _undo.removeLast()..undo();
    _redo.add(command);
    _version++;
    return command;
  }

  /// Повторяет отменённое действие; `null`, если повторять нечего.
  EditCommand? redo() {
    if (_redo.isEmpty) return null;
    final command = _redo.removeLast()..execute();
    _undo.add(command);
    _version++;
    return command;
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    _version++;
  }
}
