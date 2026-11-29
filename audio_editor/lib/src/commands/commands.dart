import '../domain/audio_transformation.dart';
import '../domain/time_range.dart';
import '../errors.dart';
import '../operations/fragment_operation.dart';
import '../operations/operation_params.dart';
import 'edit_command.dart';

/// Создание фрагмента по диапазону (вариант использования «Выбрать фрагмент»).
class CreateFragmentCommand extends EditCommand {
  CreateFragmentCommand(super.project, this.range, {this.select = true});

  final TimeRange range;
  final bool select;
  String? createdId;

  @override
  String get description => 'создание фрагмента $range';

  @override
  void perform() {
    final fragment = project.addFragment(range);
    createdId = fragment.id;
    if (select) project.select([fragment.id]);
  }
}

/// Применение операции с параметрами к одному или нескольким фрагментам.
class ApplyOperationCommand extends EditCommand {
  ApplyOperationCommand(
    super.project, {
    required Iterable<String> targetIds,
    required this.operation,
    required this.params,
  }) : targetIds = List.unmodifiable(targetIds);

  final List<String> targetIds;
  final FragmentOperation<OperationParams> operation;
  final OperationParams params;

  @override
  String get description => '«${operation.displayName}» → ${targetIds.join(', ')}';

  @override
  void perform() {
    if (targetIds.isEmpty) {
      throw const EditorStateException('Не выбран ни один фрагмент');
    }
    if (!operation.accepts(params)) {
      throw ArgumentError('Параметры ${params.runtimeType} не подходят '
          'для операции «${operation.displayName}»');
    }
    final targets = [for (final id in targetIds) project.requireFragment(id)];
    for (final fragment in targets) {
      fragment.transformations.add(
        AudioTransformation(operationId: operation.id, params: params),
      );
    }
  }
}

/// Удаление фрагментов: их преобразования отбрасываются, звук возвращается
/// к исходному (для удаления самого звука служит операция «Вырезание»).
class DeleteFragmentCommand extends EditCommand {
  DeleteFragmentCommand(super.project, Iterable<String> targetIds) : targetIds = List.unmodifiable(targetIds);

  final List<String> targetIds;

  @override
  String get description => 'удаление ${targetIds.join(', ')}';

  @override
  void perform() {
    if (targetIds.isEmpty) {
      throw const EditorStateException('Не выбран ни один фрагмент');
    }
    project.removeFragments(targetIds);
  }
}

/// Сброс всех преобразований фрагментов.
class ResetFragmentCommand extends EditCommand {
  ResetFragmentCommand(super.project, Iterable<String> targetIds) : targetIds = List.unmodifiable(targetIds);

  final List<String> targetIds;

  @override
  String get description => 'сброс преобразований ${targetIds.join(', ')}';

  @override
  void perform() {
    if (targetIds.isEmpty) {
      throw const EditorStateException('Не выбран ни один фрагмент');
    }
    final targets = [for (final id in targetIds) project.requireFragment(id)];
    if (targets.every((f) => f.transformations.isEmpty)) {
      throw const EditorStateException('У выбранных фрагментов нет преобразований');
    }
    for (final fragment in targets) {
      fragment.transformations.clear();
    }
  }
}

/// Включение/выключение отдельного преобразования без его удаления.
class ToggleTransformationCommand extends EditCommand {
  ToggleTransformationCommand(super.project, this.fragmentId, this.index, this.enabled);

  final String fragmentId;
  final int index;
  final bool enabled;

  @override
  String get description => '${enabled ? 'включение' : 'выключение'} преобразования №${index + 1} в $fragmentId';

  @override
  void perform() {
    final fragment = project.requireFragment(fragmentId);
    if (index < 0 || index >= fragment.transformations.length) {
      throw EditorStateException('У фрагмента ${fragment.id} нет преобразования №${index + 1}');
    }
    fragment.transformations[index] = fragment.transformations[index].copyWith(enabled: enabled);
  }
}
