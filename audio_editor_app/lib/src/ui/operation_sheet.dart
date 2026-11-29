import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

import '../editor_controller.dart';
import 'common.dart';
import 'param_editors.dart';

/// Варианты использования «Выбрать операцию» → «Задать параметры» →
/// «Применить операцию» к выбранным фрагментам.
Future<void> showOperationFlow(BuildContext context, EditorController controller) async {
  final vm = controller.viewModel;
  final targets = [for (final f in vm.selectedFragments) f.id];
  if (targets.isEmpty) {
    showMessage(context, 'Сначала выберите фрагмент', error: true);
    return;
  }

  final descriptor = await showModalBottomSheet<OperationDescriptor>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => _OperationList(operations: vm.availableOperations, targets: targets),
  );
  if (descriptor == null || !context.mounted) return;

  final params = await showModalBottomSheet<OperationParams>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => OperationParamsSheet(descriptor: descriptor, targets: targets),
  );
  if (params == null || !context.mounted) return;

  await guard(context, () {
    vm.applyOperation(descriptor.id, params);
    showMessage(context, '«${descriptor.label}» → ${targets.join(', ')}');
  });
}

class _OperationList extends StatelessWidget {
  const _OperationList({required this.operations, required this.targets});

  final List<OperationDescriptor> operations;
  final List<String> targets;

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text('Операция для ${targets.join(', ')}', style: Theme.of(context).textTheme.titleLarge),
      ),
      for (final d in operations)
        ListTile(
          key: Key('operation-${d.id}'),
          leading: CircleAvatar(child: Icon(operationIcon(d.id))),
          title: Text(d.label),
          subtitle: d.description.isEmpty ? null : Text(d.description),
          onTap: () => Navigator.pop(context, d),
        ),
      const SizedBox(height: 16),
    ],
  );
}

/// Настройка параметров операции; интерфейс строится по [OperationParams.specs].
class OperationParamsSheet extends StatefulWidget {
  const OperationParamsSheet({super.key, required this.descriptor, required this.targets});

  final OperationDescriptor descriptor;
  final List<String> targets;

  @override
  State<OperationParamsSheet> createState() => _OperationParamsSheetState();
}

class _OperationParamsSheetState extends State<OperationParamsSheet> {
  late OperationParams _params = widget.descriptor.defaultParams;
  String? _error;

  void _set(String key, Object value) {
    setState(() {
      try {
        _params = _params.copyWithValues({key: value});
        _error = null;
      } on Object catch (e) {
        _error = describeError(e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final values = _params.toMap();
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
            child: Row(
              children: [
                Icon(operationIcon(widget.descriptor.id), color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(widget.descriptor.label, style: theme.textTheme.titleLarge)),
                TextButton(
                  onPressed: () => setState(() => _params = widget.descriptor.defaultParams),
                  child: const Text('По умолчанию'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              children: [
                if (_params.specs.isEmpty) const Text('У этой операции нет настроек.'),
                for (final spec in _params.specs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: ParamEditor(spec: spec, value: values[spec.key], onChanged: (v) => _set(spec.key, v)),
                  ),
                if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('apply-operation'),
                  onPressed: () => Navigator.pop(context, _params),
                  icon: const Icon(Icons.check),
                  label: Text('Применить к ${widget.targets.join(', ')}'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
