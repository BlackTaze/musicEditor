import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

/// Точный ввод диапазона фрагмента с клавиатуры.
Future<TimeRange?> showRangeDialog(BuildContext context, {TimeRange? initial, required Duration trackDuration}) =>
    showDialog<TimeRange>(
      context: context,
      builder: (context) => _RangeDialog(initial: initial, trackDuration: trackDuration),
    );

class _RangeDialog extends StatefulWidget {
  const _RangeDialog({this.initial, required this.trackDuration});

  final TimeRange? initial;
  final Duration trackDuration;

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  late final _start = TextEditingController(text: formatDuration(widget.initial?.start ?? Duration.zero));
  late final _end = TextEditingController(text: formatDuration(widget.initial?.end ?? widget.trackDuration));
  String? _error;

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final range = TimeRange(parseTimecode(_start.text), parseTimecode(_end.text));
      if (range.end > widget.trackDuration) {
        throw FormatException('Трек длится ${formatDuration(widget.trackDuration)}');
      }
      Navigator.pop(context, range);
    } on Object catch (e) {
      setState(() => _error = describeError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration decoration(String label) =>
        InputDecoration(labelText: label, hintText: 'м:сс.ммм', border: const OutlineInputBorder());
    return AlertDialog(
      title: const Text('Диапазон фрагмента'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('range-start'),
            controller: _start,
            decoration: decoration('Начало'),
            keyboardType: TextInputType.datetime,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('range-end'),
            controller: _end,
            decoration: decoration('Конец'),
            keyboardType: TextInputType.datetime,
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(key: const Key('range-ok'), onPressed: _submit, child: const Text('Готово')),
      ],
    );
  }
}
