import 'dart:math' as math;

import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

/// Редактор одного параметра, построенный по его описанию [ParamSpec].
/// Новые операции получают интерфейс настройки автоматически.
class ParamEditor extends StatelessWidget {
  const ParamEditor({super.key, required this.spec, required this.value, required this.onChanged});

  final ParamSpec spec;
  final Object? value;
  final ValueChanged<Object> onChanged;

  @override
  Widget build(BuildContext context) => switch (spec) {
    final NumberParamSpec s => _NumberEditor(spec: s, value: (value! as num).toDouble(), onChanged: onChanged),
    final IntParamSpec s => _IntEditor(spec: s, value: value! as int, onChanged: onChanged),
    final BoolParamSpec s => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(s.label),
      subtitle: s.hint == null ? null : Text(s.hint!),
      value: value == true,
      onChanged: onChanged,
    ),
    final ChoiceParamSpec s => _ChoiceEditor(spec: s, value: value! as String, onChanged: onChanged),
    final ListParamSpec s => _ListEditor(spec: s, value: value! as List<Object?>, onChanged: onChanged),
    final other => Text('Нет редактора для параметра «${other.label}»'),
  };
}

class _Header extends StatelessWidget {
  const _Header({required this.spec, required this.valueText, this.onValueTap});

  final ParamSpec spec;
  final String valueText;
  final VoidCallback? onValueTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(spec.label, style: theme.textTheme.bodyLarge)),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onValueTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              valueText,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String? text;

  @override
  Widget build(BuildContext context) => text == null
      ? const SizedBox.shrink()
      : Text(
          text!,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        );
}

/// Точный ввод значения с клавиатуры (разбор и проверка — средствами спецификации).
Future<Object?> _typeValue(BuildContext context, ParamSpec spec, Object? current) {
  final text = TextEditingController(text: spec.format(current));
  String? error;
  return showDialog<Object>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void submit() {
          try {
            Navigator.pop(context, spec.parse(text.text));
          } on Object catch (e) {
            setState(() => error = describeError(e));
          }
        }

        return AlertDialog(
          title: Text(spec.label),
          content: TextField(
            controller: text,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(helperText: spec.constraints, errorText: error, suffixText: spec.unit),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
            FilledButton(onPressed: submit, child: const Text('Готово')),
          ],
        );
      },
    ),
  );
}

class _NumberEditor extends StatelessWidget {
  const _NumberEditor({required this.spec, required this.value, required this.onChanged});

  final NumberParamSpec spec;
  final double value;
  final ValueChanged<Object> onChanged;

  /// Частоты удобнее выбирать по логарифмической шкале.
  bool get _logarithmic => spec.unit == 'Гц' && spec.min > 0 && spec.max / spec.min >= 100;

  double _toSlider(double v) =>
      _logarithmic ? math.log(v / spec.min) / math.log(spec.max / spec.min) : (v - spec.min) / (spec.max - spec.min);

  double _fromSlider(double s) {
    final raw = _logarithmic ? spec.min * math.pow(spec.max / spec.min, s) : spec.min + s * (spec.max - spec.min);
    final rounded = double.parse(raw.toStringAsFixed(spec.decimals));
    return rounded.clamp(spec.min, spec.max).toDouble();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Header(
        spec: spec,
        valueText: spec.formatWithUnit(value),
        onValueTap: () async {
          final typed = await _typeValue(context, spec, value);
          if (typed != null) onChanged(typed);
        },
      ),
      Slider(value: _toSlider(value).clamp(0.0, 1.0), onChanged: (s) => onChanged(_fromSlider(s))),
      _Hint(spec.hint),
    ],
  );
}

class _IntEditor extends StatelessWidget {
  const _IntEditor({required this.spec, required this.value, required this.onChanged});

  final IntParamSpec spec;
  final int value;
  final ValueChanged<Object> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Header(spec: spec, valueText: spec.formatWithUnit(value)),
      Slider(
        value: value.toDouble(),
        min: spec.min.toDouble(),
        max: spec.max.toDouble(),
        divisions: math.max(1, spec.max - spec.min),
        label: '$value',
        onChanged: (v) => onChanged(v.round()),
      ),
      _Hint(spec.hint),
    ],
  );
}

class _ChoiceEditor extends StatelessWidget {
  const _ChoiceEditor({required this.spec, required this.value, required this.onChanged});

  final ChoiceParamSpec spec;
  final String value;
  final ValueChanged<Object> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(spec.label, style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final option in spec.options)
            ChoiceChip(label: Text(option), selected: option == value, onSelected: (_) => onChanged(option)),
        ],
      ),
      const SizedBox(height: 4),
      _Hint(spec.optionLabels[value] ?? spec.hint),
    ],
  );
}

class _ListEditor extends StatelessWidget {
  const _ListEditor({required this.spec, required this.value, required this.onChanged});

  final ListParamSpec spec;
  final List<Object?> value;
  final ValueChanged<Object> onChanged;

  List<Map<String, Object?>> get _items => [for (final item in value) Map<String, Object?>.from(item! as Map)];

  Map<String, Object?> _newItem() {
    final items = _items;
    if (items.isNotEmpty) return Map.of(items.last);
    return {
      for (final s in spec.itemSpecs)
        s.key: s is NumberParamSpec ? (s.min > 0 ? math.sqrt(s.min * s.max) : (s.min + s.max) / 2) : null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(spec.label, style: theme.textTheme.bodyLarge),
        _Hint(spec.hint),
        const SizedBox(height: 8),
        for (var i = 0; i < items.length; i++)
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('№ ${i + 1}', style: theme.textTheme.titleSmall)),
                      IconButton(
                        tooltip: 'Удалить',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: items.length > spec.minItems ? () => onChanged([...items]..removeAt(i)) : null,
                      ),
                    ],
                  ),
                  for (final itemSpec in spec.itemSpecs)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ParamEditor(
                        spec: itemSpec,
                        value: items[i][itemSpec.key],
                        onChanged: (v) {
                          final updated = [...items];
                          updated[i] = {...items[i], itemSpec.key: v};
                          onChanged(updated);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (items.length < spec.maxItems)
          TextButton.icon(
            onPressed: () => onChanged([...items, _newItem()]),
            icon: const Icon(Icons.add),
            label: const Text('Добавить'),
          ),
      ],
    );
  }
}
