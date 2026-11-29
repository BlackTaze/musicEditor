import 'cut_operation.dart';
import 'distortion_operation.dart';
import 'duplicate_operation.dart';
import 'equalizer_operation.dart';
import 'operation_registry.dart';
import 'reverb_operation.dart';
import 'speed_change_operation.dart';

/// Регистрирует встроенные операции в порядке из диаграммы вариантов использования.
void registerBuiltinOperations(OperationRegistry registry) {
  registry
    ..registerOperation(const SpeedChangeOperation())
    ..registerOperation(const CutOperation())
    ..registerOperation(const DuplicateOperation())
    ..registerOperation(const ReverbOperation())
    ..registerOperation(const DistortionOperation())
    ..registerOperation(const EqualizerOperation());
}
