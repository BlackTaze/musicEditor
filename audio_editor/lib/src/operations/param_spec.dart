/// Описания параметров операций.
///
/// Любой интерфейс (консоль, Flutter-слайдеры) строит редактор параметров
/// по этим описаниям, поэтому новая операция не требует правок UI.
library;

abstract class ParamSpec {
  const ParamSpec({required this.key, required this.label, this.unit, this.hint});

  final String key;
  final String label;
  final String? unit;
  final String? hint;

  /// Проверяет значение и приводит к нужному типу; бросает [ArgumentError].
  Object normalize(Object? value);

  /// Разбирает текстовый ввод; бросает [FormatException] / [ArgumentError].
  Object parse(String input);

  String format(Object? value);

  /// Допустимые значения в человекочитаемом виде.
  String get constraints;

  String formatWithUnit(Object? value) => unit == null ? format(value) : '${format(value)} $unit';
}

String _trimNumber(double value, int decimals) {
  var s = value.toStringAsFixed(decimals);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s == '-0' ? '0' : s;
}

class NumberParamSpec extends ParamSpec {
  const NumberParamSpec({
    required super.key,
    required super.label,
    required this.min,
    required this.max,
    this.decimals = 2,
    super.unit,
    super.hint,
  });

  final double min;
  final double max;
  final int decimals;

  @override
  double normalize(Object? value) {
    if (value is! num) throw ArgumentError('«$label»: ожидается число');
    final v = value.toDouble();
    if (v.isNaN || v < min || v > max) {
      throw ArgumentError('«$label»: допустимо $constraints, получено ${_trimNumber(v, decimals)}');
    }
    return v;
  }

  @override
  double parse(String input) {
    final v = double.tryParse(input.trim().replaceAll(',', '.'));
    if (v == null) throw FormatException('«$label»: «${input.trim()}» — не число');
    return normalize(v);
  }

  @override
  String format(Object? value) => value is num ? _trimNumber(value.toDouble(), decimals) : '$value';

  @override
  String get constraints => '${_trimNumber(min, decimals)} … ${_trimNumber(max, decimals)}'
      '${unit == null ? '' : ' $unit'}';
}

class IntParamSpec extends ParamSpec {
  const IntParamSpec({
    required super.key,
    required super.label,
    required this.min,
    required this.max,
    super.unit,
    super.hint,
  });

  final int min;
  final int max;

  @override
  int normalize(Object? value) {
    final int v;
    if (value is int) {
      v = value;
    } else if (value is double && value == value.roundToDouble()) {
      v = value.toInt();
    } else {
      throw ArgumentError('«$label»: ожидается целое число');
    }
    if (v < min || v > max) {
      throw ArgumentError('«$label»: допустимо $constraints, получено $v');
    }
    return v;
  }

  @override
  int parse(String input) {
    final v = int.tryParse(input.trim());
    if (v == null) throw FormatException('«$label»: «${input.trim()}» — не целое число');
    return normalize(v);
  }

  @override
  String format(Object? value) => '$value';

  @override
  String get constraints => '$min … $max${unit == null ? '' : ' $unit'}';
}

class BoolParamSpec extends ParamSpec {
  const BoolParamSpec({required super.key, required super.label, super.hint});

  static const _yes = {'да', 'д', 'yes', 'y', '1', 'true', '+', 'вкл'};
  static const _no = {'нет', 'н', 'no', 'n', '0', 'false', '-', 'выкл'};

  @override
  bool normalize(Object? value) {
    if (value is! bool) throw ArgumentError('«$label»: ожидается да/нет');
    return value;
  }

  @override
  bool parse(String input) {
    final text = input.trim().toLowerCase();
    if (_yes.contains(text)) return true;
    if (_no.contains(text)) return false;
    throw FormatException('«$label»: ответьте «да» или «нет»');
  }

  @override
  String format(Object? value) => value == true ? 'да' : 'нет';

  @override
  String get constraints => 'да/нет';
}

class ChoiceParamSpec extends ParamSpec {
  const ChoiceParamSpec({
    required super.key,
    required super.label,
    required this.options,
    this.optionLabels = const {},
    super.hint,
  });

  final List<String> options;
  final Map<String, String> optionLabels;

  @override
  String normalize(Object? value) {
    if (value is! String || !options.contains(value)) {
      throw ArgumentError('«$label»: допустимо $constraints');
    }
    return value;
  }

  /// Принимает номер варианта (с 1), его идентификатор или подпись.
  @override
  String parse(String input) {
    final text = input.trim();
    final index = int.tryParse(text);
    if (index != null && index >= 1 && index <= options.length) return options[index - 1];
    for (final option in options) {
      if (option.toLowerCase() == text.toLowerCase() ||
          (optionLabels[option]?.toLowerCase().startsWith(text.toLowerCase()) ?? false)) {
        return option;
      }
    }
    throw FormatException('«$label»: нет варианта «$text»; допустимо $constraints');
  }

  String describeOption(String option) {
    final description = optionLabels[option];
    return description == null ? option : '$option — $description';
  }

  @override
  String format(Object? value) => '$value';

  @override
  String get constraints => options.join(' | ');
}

/// Список однотипных записей (например, полос эквалайзера).
/// Значение — `List<Map<String, Object>>` с ключами из [itemSpecs].
class ListParamSpec extends ParamSpec {
  const ListParamSpec({
    required super.key,
    required super.label,
    required this.itemSpecs,
    this.minItems = 0,
    this.maxItems = 64,
    super.hint,
  });

  final List<ParamSpec> itemSpecs;
  final int minItems;
  final int maxItems;

  String get itemFormat => itemSpecs.map((s) => s.label.toLowerCase()).join(':');

  @override
  List<Map<String, Object>> normalize(Object? value) {
    if (value is! List) throw ArgumentError('«$label»: ожидается список');
    if (value.length < minItems || value.length > maxItems) {
      throw ArgumentError('«$label»: количество элементов — от $minItems до $maxItems');
    }
    final result = <Map<String, Object>>[];
    for (final item in value) {
      if (item is! Map) throw ArgumentError('«$label»: элемент списка должен быть записью');
      result.add({for (final spec in itemSpecs) spec.key: spec.normalize(item[spec.key])});
    }
    return result;
  }

  /// Формат ввода: элементы через `;`, поля элемента через `:` (или пробел).
  @override
  List<Map<String, Object>> parse(String input) {
    final items = input.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty);
    final result = <Map<String, Object>>[];
    for (final item in items) {
      final fields = item.split(RegExp(r'\s*[:/]\s*|\s+'));
      if (fields.length != itemSpecs.length) {
        throw FormatException('«$label»: элемент «$item» должен содержать '
            '${itemSpecs.length} значения в формате $itemFormat');
      }
      result.add({
        for (var i = 0; i < itemSpecs.length; i++) itemSpecs[i].key: itemSpecs[i].parse(fields[i]),
      });
    }
    return normalize(result);
  }

  @override
  String format(Object? value) {
    if (value is! List) return '$value';
    return value
        .map((item) => item is Map ? itemSpecs.map((s) => s.format(item[s.key])).join(':') : '$item')
        .join('; ');
  }

  @override
  String get constraints => 'формат «$itemFormat», элементы через «;», от $minItems до $maxItems шт.';
}
