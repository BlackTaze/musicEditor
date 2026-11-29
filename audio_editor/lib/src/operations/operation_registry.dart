import 'builtin_operations.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';

/// Описание зарегистрированной операции.
class OperationDescriptor {
  OperationDescriptor({
    required this.id,
    required this.label,
    required this.operationFactory,
    this.description = '',
  });

  factory OperationDescriptor.fromOperation(FragmentOperation<OperationParams> operation) => OperationDescriptor(
        id: operation.id,
        label: operation.displayName,
        description: operation.description,
        operationFactory: () => operation,
      );

  final String id;
  final String label;
  final String description;
  final FragmentOperation<OperationParams> Function() operationFactory;

  OperationParams get defaultParams => operationFactory().createDefaultParams();
}

/// Реестр операций. Новые операции добавляются регистрацией, без изменения
/// существующего кода (принцип открытости/закрытости).
class OperationRegistry {
  OperationRegistry();

  /// Реестр со всеми встроенными операциями.
  factory OperationRegistry.withBuiltins() {
    final registry = OperationRegistry();
    registerBuiltinOperations(registry);
    return registry;
  }

  final Map<String, OperationDescriptor> _descriptors = {};
  final Map<String, FragmentOperation<OperationParams>> _instances = {};

  void register(OperationDescriptor descriptor, {bool replace = false}) {
    if (!replace && _descriptors.containsKey(descriptor.id)) {
      throw ArgumentError('Операция «${descriptor.id}» уже зарегистрирована');
    }
    _descriptors[descriptor.id] = descriptor;
    _instances.remove(descriptor.id);
  }

  void registerOperation(FragmentOperation<OperationParams> operation, {bool replace = false}) =>
      register(OperationDescriptor.fromOperation(operation), replace: replace);

  bool contains(String id) => _descriptors.containsKey(id);

  OperationDescriptor descriptor(String id) => _descriptors[id] ?? (throw ArgumentError('Неизвестная операция «$id»'));

  /// Экземпляр операции по идентификатору.
  FragmentOperation<OperationParams> create(String id) => _instances.putIfAbsent(id, () {
        final operation = descriptor(id).operationFactory();
        if (operation.id != id) {
          throw StateError('Фабрика операции «$id» вернула операцию «${operation.id}»');
        }
        return operation;
      });

  List<OperationDescriptor> list() => List.unmodifiable(_descriptors.values);
}
