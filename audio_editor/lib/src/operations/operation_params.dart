import 'param_spec.dart';

/// Базовый класс неизменяемых параметров операции.
///
/// Наследник описывает свои поля через [specs], умеет превращаться в карту
/// ([toMap]) и создавать копию с изменёнными значениями ([copyWithValues]).
abstract class OperationParams {
  const OperationParams();

  List<ParamSpec> get specs;

  Map<String, Object> toMap();

  /// Новый экземпляр с изменёнными значениями (значения проверяются).
  OperationParams copyWithValues(Map<String, Object?> values);

  /// Читает значение по [spec] из [values], иначе возвращает [current].
  static T read<T extends Object>(Map<String, Object?> values, ParamSpec spec, T current) {
    if (!values.containsKey(spec.key)) return current;
    return spec.normalize(values[spec.key]) as T;
  }

  String summary() {
    final map = toMap();
    return specs.map((s) => '${s.label}: ${s.formatWithUnit(map[s.key])}').join(', ');
  }

  @override
  String toString() => '$runtimeType(${summary()})';
}

/// Параметры для операций, которым настройки не нужны.
class EmptyParams extends OperationParams {
  const EmptyParams();

  @override
  List<ParamSpec> get specs => const [];

  @override
  Map<String, Object> toMap() => const {};

  @override
  EmptyParams copyWithValues(Map<String, Object?> values) => this;

  @override
  String summary() => 'без параметров';
}
