import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

/// «Прочитать заголовки и метаданные»: всё, что извлечено из заголовков файла.
Future<void> showMetadataSheet(BuildContext context, AudioFileMetadata meta, String? path) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (context, scroll) {
          final theme = Theme.of(context);
          Widget row(String key, String value) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 150,
                  child: Text(
                    key,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
                Expanded(child: SelectableText(value)),
              ],
            ),
          );
          Widget section(String title) => Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 4),
            child: Text(title, style: theme.textTheme.titleSmall),
          );
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            children: [
              Text(meta.title, style: theme.textTheme.titleLarge),
              if (meta.artist != null) Text(meta.artist!, style: theme.textTheme.titleSmall),
              section('Основное'),
              row('Формат', meta.summary),
              row('Длительность', formatDuration(meta.duration)),
              if (meta.album != null) row('Альбом', meta.album!),
              if (path != null) row('Файл', fileName(path)),
              if (meta.technical.isNotEmpty) ...[
                section('Заголовки'),
                for (final e in meta.technical.entries) row(e.key, e.value),
              ],
              if (meta.tags.isNotEmpty) ...[section('Теги'), for (final e in meta.tags.entries) row(e.key, e.value)],
            ],
          );
        },
      ),
    );
