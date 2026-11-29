import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

import '../editor_controller.dart';
import 'common.dart';

/// Карточка фрагмента: выбор, диапазон и цепочка преобразований
/// с переключателями «вкл/выкл».
class FragmentCard extends StatelessWidget {
  const FragmentCard({super.key, required this.fragment, required this.controller});

  final AudioFragment fragment;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final vm = controller.viewModel;
    final theme = Theme.of(context);
    final selected = fragment.isSelected;
    return Card(
      key: Key('fragment-${fragment.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: selected ? theme.colorScheme.primaryContainer : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => vm.toggleFragmentSelection(fragment.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Checkbox(value: selected, onChanged: (_) => vm.toggleFragmentSelection(fragment.id)),
                  Text(fragment.id, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${fragment.range}',
                      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ),
                  Text('${formatSeconds(fragment.range.length)} с', style: theme.textTheme.bodySmall),
                  IconButton(
                    key: Key('play-${fragment.id}'),
                    tooltip: controller.isPlaying(fragment.id) ? 'Остановить' : 'Прослушать фрагмент с правками',
                    icon: Icon(
                      controller.isPlaying(fragment.id) ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                    ),
                    onPressed: () => guard(context, () => controller.togglePlayback(fragment.id)),
                  ),
                ],
              ),
              if (fragment.transformations.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 48),
                  child: Text(
                    'Без преобразований',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              for (var i = 0; i < fragment.transformations.length; i++)
                _TransformationRow(fragment: fragment, index: i, controller: controller),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransformationRow extends StatelessWidget {
  const _TransformationRow({required this.fragment, required this.index, required this.controller});

  final AudioFragment fragment;
  final int index;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final vm = controller.viewModel;
    final t = fragment.transformations[index];
    final theme = Theme.of(context);
    final known = vm.operations.contains(t.operationId);
    final operation = known ? vm.operations.create(t.operationId) : null;
    final muted = t.enabled ? null : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Row(
        children: [
          Icon(operationIcon(t.operationId), size: 20, color: muted ?? theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: operation?.displayName ?? t.operationId,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: '\n${operation?.describe(t.params) ?? 'неизвестная операция'}'),
                ],
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                decoration: t.enabled ? null : TextDecoration.lineThrough,
              ),
            ),
          ),
          Switch(
            value: t.enabled,
            onChanged: (v) => guard(context, () => vm.setTransformationEnabled(fragment.id, index, v)),
          ),
        ],
      ),
    );
  }
}
