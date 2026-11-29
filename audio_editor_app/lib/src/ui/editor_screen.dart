import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

import '../editor_controller.dart';
import 'common.dart';
import 'export_sheet.dart';
import 'fragment_list.dart';
import 'metadata_sheet.dart';
import 'operation_sheet.dart';
import 'range_dialog.dart';
import 'waveform_view.dart';

/// Экран редактора — `EditorScreen.build()` из UML-диаграммы.
class EditorScreen extends StatelessWidget {
  const EditorScreen({super.key, required this.controller});

  final EditorController controller;

  Future<void> _open(BuildContext context) async {
    final vm = controller.viewModel;
    if (vm.hasProject && vm.canUndo) {
      final ok = await confirm(
        context,
        title: 'Открыть другой файл?',
        message: 'Несохранённые правки текущего трека будут потеряны.',
        action: 'Открыть',
      );
      if (!ok || !context.mounted) return;
    }
    final opened = await guard(context, controller.openFile);
    if (opened == true && context.mounted) showMessage(context, 'Открыт трек «${vm.trackTitle}»');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final vm = controller.viewModel;
      final meta = vm.metadata;
      return Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              title: meta == null ? const Text('Аудиоредактор') : _TitleBlock(meta: meta),
              actions: [
                if (meta != null) ...[
                  IconButton(
                    key: const Key('undo'),
                    tooltip: 'Отменить',
                    icon: const Icon(Icons.undo),
                    onPressed: vm.canUndo
                        ? () {
                            final command = vm.undo();
                            if (command != null) showMessage(context, 'Отменено: ${command.description}');
                          }
                        : null,
                  ),
                  IconButton(
                    key: const Key('redo'),
                    tooltip: 'Повторить',
                    icon: const Icon(Icons.redo),
                    onPressed: vm.canRedo
                        ? () {
                            final command = vm.redo();
                            if (command != null) showMessage(context, 'Повторено: ${command.description}');
                          }
                        : null,
                  ),
                  IconButton(
                    key: const Key('save'),
                    tooltip: 'Сохранить',
                    icon: const Icon(Icons.save_alt),
                    onPressed: () => showExportFlow(context, controller),
                  ),
                ],
                PopupMenuButton<String>(
                  onSelected: (value) => switch (value) {
                    'open' => _open(context),
                    'info' => showMetadataSheet(context, meta!, vm.sourcePath),
                    _ => null,
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'open',
                      child: ListTile(leading: Icon(Icons.folder_open), title: Text('Открыть файл')),
                    ),
                    if (meta != null)
                      const PopupMenuItem(
                        value: 'info',
                        child: ListTile(leading: Icon(Icons.info_outline), title: Text('О файле')),
                      ),
                  ],
                ),
              ],
            ),
            body: meta == null ? _EmptyState(onOpen: () => _open(context)) : _EditorBody(controller: controller),
            bottomNavigationBar: meta == null ? null : _SelectionBar(controller: controller),
          ),
          if (vm.busyMessage != null) _BusyOverlay(message: vm.busyMessage!),
        ],
      );
    },
  );
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({required this.meta});

  final AudioFileMetadata meta;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(meta.title, overflow: TextOverflow.ellipsis),
      Text(
        [if (meta.artist != null) meta.artist!, meta.format.toUpperCase(), formatShort(meta.duration)].join(' · '),
        style: Theme.of(context).textTheme.bodySmall,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.graphic_eq, size: 96, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Мобильный аудиоредактор', style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Откройте MP3, FLAC или WAV, выделите фрагменты на волне и примените '
              'к ним ускорение, вырезание, дублирование, реверберацию, перегруз или эквалайзер.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('open-file'),
              onPressed: onOpen,
              icon: const Icon(Icons.folder_open),
              label: const Text('Открыть аудиофайл'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorBody extends StatelessWidget {
  const _EditorBody({required this.controller});

  final EditorController controller;

  Future<void> _editRange(BuildContext context) async {
    final vm = controller.viewModel;
    final range = await showRangeDialog(
      context,
      initial: controller.pendingRange,
      trackDuration: vm.metadata!.duration,
    );
    if (range != null) controller.setPendingRange(range);
  }

  @override
  Widget build(BuildContext context) {
    final vm = controller.viewModel;
    final theme = Theme.of(context);
    final pending = controller.pendingRange;
    final conflict = controller.pendingConflict;
    final fragments = vm.fragments;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: WaveformView(
            waveform: vm.waveform!,
            fragments: fragments,
            pendingRange: pending,
            pendingIsValid: conflict == null,
            onRangeSelected: controller.setPendingRange,
            onFragmentTap: (f) => vm.toggleFragmentSelection(f.id),
            onEmptyTap: () => controller.setPendingRange(null),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: pending == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        FilledButton.tonalIcon(
                          key: const Key('play-track'),
                          onPressed: () => guard(context, controller.togglePlayback),
                          icon: Icon(controller.isPlaying() ? Icons.stop : Icons.play_arrow),
                          label: Text(controller.isPlaying() ? 'Стоп' : 'Слушать'),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          key: const Key('add-range'),
                          onPressed: () => _editRange(context),
                          icon: const Icon(Icons.keyboard),
                          label: const Text('Ввести время'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Проведите пальцем по волне, чтобы выделить фрагмент. «Слушать» играет трек со всеми правками.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                )
              : Card.filled(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$pending', style: theme.textTheme.titleSmall),
                              Text(
                                conflict == null
                                    ? '${formatSeconds(pending.length)} с'
                                    : 'Пересекается с ${conflict.id}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: conflict == null ? null : theme.colorScheme.error,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Изменить время',
                          onPressed: () => _editRange(context),
                          icon: const Icon(Icons.edit),
                        ),
                        FilledButton(
                          key: const Key('create-fragment'),
                          onPressed: conflict == null
                              ? () => guard(context, () {
                                  final f = controller.createFragment(pending);
                                  showMessage(context, 'Фрагмент ${f.id} создан и выбран');
                                })
                              : null,
                          child: const Text('Создать'),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        SectionTitle(
          'Фрагменты (${fragments.length})',
          trailing: fragments.isEmpty
              ? null
              : TextButton(
                  onPressed: vm.selectedFragments.length == fragments.length
                      ? vm.clearSelection
                      : vm.selectAllFragments,
                  child: Text(vm.selectedFragments.length == fragments.length ? 'Снять выбор' : 'Выбрать все'),
                ),
        ),
        if (fragments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Пока нет фрагментов. Выделите участок волны и нажмите «Создать».',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        for (final fragment in fragments) FragmentCard(fragment: fragment, controller: controller),
      ],
    );
  }
}

/// Действия над выбранными фрагментами.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final vm = controller.viewModel;
    final ids = [for (final f in vm.selectedFragments) f.id];
    final hasTransformations = vm.selectedFragments.any((f) => f.transformations.isNotEmpty);
    return BottomAppBar(
      child: ids.isEmpty
          ? Center(
              child: Text(
                'Выберите фрагмент, чтобы применить к нему операцию',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            )
          : Row(
              children: [
                Expanded(child: Text('Выбрано: ${ids.join(', ')}', overflow: TextOverflow.ellipsis)),
                IconButton(
                  key: const Key('reset'),
                  tooltip: 'Сбросить преобразования',
                  icon: const Icon(Icons.restart_alt),
                  onPressed: hasTransformations
                      ? () => guard(context, () {
                          vm.resetSelectedFragment();
                          showMessage(context, 'Преобразования ${ids.join(', ')} сброшены');
                        })
                      : null,
                ),
                IconButton(
                  key: const Key('delete'),
                  tooltip: 'Удалить фрагмент',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await confirm(
                      context,
                      title: 'Удалить ${ids.join(', ')}?',
                      message:
                          'Фрагмент и его преобразования будут удалены, звук этого участка '
                          'останется исходным. Действие можно отменить.',
                      action: 'Удалить',
                    );
                    if (ok && context.mounted) await guard(context, vm.deleteSelectedFragment);
                  },
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  key: const Key('apply'),
                  onPressed: () => showOperationFlow(context, controller),
                  icon: const Icon(Icons.auto_fix_high),
                  label: const Text('Операция'),
                ),
              ],
            ),
    );
  }
}

class _BusyOverlay extends StatelessWidget {
  const _BusyOverlay({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const ModalBarrier(dismissible: false, color: Colors.black45),
      Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(message, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
