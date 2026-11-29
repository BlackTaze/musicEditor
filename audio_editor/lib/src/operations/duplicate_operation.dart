import 'dart:typed_data';

import '../audio/audio_buffer.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';
import 'param_spec.dart';

class DuplicateParams extends OperationParams {
  DuplicateParams({int count = 1}) : count = countSpec.normalize(count);

  static const countSpec = IntParamSpec(
    key: 'count',
    label: 'Количество копий',
    min: 1,
    max: 16,
    hint: 'сколько раз фрагмент повторится сразу после себя',
  );

  final int count;

  @override
  List<ParamSpec> get specs => const [countSpec];

  @override
  Map<String, Object> toMap() => {'count': count};

  @override
  DuplicateParams copyWithValues(Map<String, Object?> values) =>
      DuplicateParams(count: OperationParams.read(values, countSpec, count));
}

/// Дублирование: фрагмент звучит `count + 1` раз подряд.
class DuplicateOperation extends FragmentOperation<DuplicateParams> {
  const DuplicateOperation();

  static const operationId = 'duplicate';

  @override
  String get id => operationId;

  @override
  String get displayName => 'Дублирование';

  @override
  String get description => 'повторяет фрагмент заданное число раз';

  @override
  bool get changesTimeline => true;

  @override
  DuplicateParams createDefaultParams() => DuplicateParams();

  @override
  AudioBuffer apply(AudioBuffer input, DuplicateParams params) {
    final times = params.count + 1;
    return AudioBuffer(
      sampleRate: input.sampleRate,
      channelData: [
        for (final src in input.channelData) _repeat(src, times),
      ],
    );
  }

  static Float32List _repeat(Float32List src, int times) {
    final out = Float32List(src.length * times);
    for (var i = 0; i < times; i++) {
      out.setRange(i * src.length, (i + 1) * src.length, src);
    }
    return out;
  }

  @override
  String describe(DuplicateParams params) => '+${params.count} коп.';
}
