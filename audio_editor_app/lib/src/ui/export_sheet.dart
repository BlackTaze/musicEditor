import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

import '../editor_controller.dart';
import 'common.dart';

/// «Сохранить изменённый аудиофайл»: выбор формата и параметров, рендеринг,
/// кодирование и запись в папку приложения.
Future<void> showExportFlow(BuildContext context, EditorController controller) async {
  final request = await showModalBottomSheet<_ExportRequest>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ExportSheet(controller: controller),
    ),
  );
  if (request == null || !context.mounted) return;
  final result = await guard(context, () => controller.export(request.name, request.settings));
  if (result == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.check_circle_outline),
      title: const Text('Файл сохранён'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(fileName(result.path), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            '${result.format.toUpperCase()}, ${result.sampleRate} Гц, '
            '${result.channels == 1 ? 'моно' : 'стерео'}\n'
            'Длительность ${formatDuration(result.duration)}, ${_formatSize(result.sizeBytes)}',
          ),
          const SizedBox(height: 8),
          Text(controller.files.outputLocationHint, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Готово'))],
    ),
  );
}

String _formatSize(int bytes) =>
    bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(1)} КБ' : '${(bytes / 1024 / 1024).toStringAsFixed(2)} МБ';

class _ExportRequest {
  const _ExportRequest(this.name, this.settings);

  final String name;
  final ExportSettings settings;
}

class ExportSheet extends StatefulWidget {
  const ExportSheet({super.key, required this.controller});

  final EditorController controller;

  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  late final List<AudioCodec> _codecs = widget.controller.viewModel.exportFormats;
  late final AudioFileMetadata _source = widget.controller.viewModel.metadata!;
  late final TextEditingController _name = TextEditingController(text: widget.controller.suggestedExportName);
  final Map<String, String?> _problems = {};
  bool _checked = false;

  late String _format;
  int _bitrate = 192;
  late int _bitDepth;
  int? _sampleRate;

  AudioCodec get _codec => _codecs.firstWhere((c) => c.formatId == _format);

  @override
  void initState() {
    super.initState();
    _format = _codecs.any((c) => c.formatId == _source.format) ? _source.format : 'flac';
    _bitDepth = _source.bitDepth == 24 ? 24 : 16;
    _checkAvailability();
  }

  Future<void> _checkAvailability() async {
    for (final codec in _codecs) {
      _problems[codec.formatId] = await codec.checkAvailability(forEncoding: true);
    }
    if (!mounted) return;
    setState(() {
      _checked = true;
      if (_problems[_format] != null) {
        _format = _codecs.firstWhere((c) => _problems[c.formatId] == null, orElse: () => _codecs.first).formatId;
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final codec = _codec;
    final problem = _problems[_format];
    final depths = codec.supportedBitDepths;
    final bitDepth = depths.contains(_bitDepth) ? _bitDepth : (depths.isEmpty ? 16 : depths.first);
    final rates = {_source.sampleRate, 48000, 44100, 32000, 22050}.toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Сохранение', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          Text('Формат', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              for (final c in _codecs) ButtonSegment(value: c.formatId, label: Text(c.formatId.toUpperCase())),
            ],
            selected: {_format},
            onSelectionChanged: (s) => setState(() => _format = s.single),
          ),
          const SizedBox(height: 6),
          Text(codec.displayName, style: theme.textTheme.bodySmall),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(problem, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
            ),
          if (codec.supportedBitrates.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Битрейт', style: theme.textTheme.labelLarge),
            Wrap(
              spacing: 8,
              children: [
                for (final b in codec.supportedBitrates)
                  ChoiceChip(
                    label: Text('$b'),
                    selected: b == _bitrate,
                    onSelected: (_) => setState(() => _bitrate = b),
                  ),
              ],
            ),
            Text('кбит/с', style: theme.textTheme.bodySmall),
          ],
          if (depths.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Разрядность', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              segments: [for (final d in depths) ButtonSegment(value: d, label: Text('$d бит'))],
              selected: {bitDepth},
              onSelectionChanged: (s) => setState(() => _bitDepth = s.single),
            ),
          ],
          const SizedBox(height: 16),
          Text('Частота дискретизации', style: theme.textTheme.labelLarge),
          Wrap(
            spacing: 8,
            children: [
              for (final rate in rates)
                ChoiceChip(
                  label: Text(rate == _source.sampleRate ? '$rate (как в исходнике)' : '$rate'),
                  selected: (_sampleRate ?? _source.sampleRate) == rate,
                  onSelected: (_) => setState(() => _sampleRate = rate == _source.sampleRate ? null : rate),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('export-name'),
            controller: _name,
            decoration: InputDecoration(
              labelText: 'Имя файла',
              suffixText: '.${codec.extensions.first}',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(widget.controller.files.outputLocationHint, style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('export-confirm'),
              onPressed: !_checked || problem != null
                  ? null
                  : () => Navigator.pop(
                      context,
                      _ExportRequest(
                        _name.text,
                        ExportSettings(format: _format, bitrate: _bitrate, bitDepth: bitDepth, sampleRate: _sampleRate),
                      ),
                    ),
              icon: const Icon(Icons.save_alt),
              label: const Text('Сохранить'),
            ),
          ),
        ],
      ),
    );
  }
}
