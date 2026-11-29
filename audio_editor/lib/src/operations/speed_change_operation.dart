import '../audio/audio_buffer.dart';
import '../dsp/resampler.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';
import 'param_spec.dart';

class SpeedParams extends OperationParams {
  SpeedParams({double rate = 1.25}) : rate = rateSpec.normalize(rate);

  static const rateSpec = NumberParamSpec(
    key: 'rate',
    label: 'Коэффициент скорости',
    unit: '×',
    min: 0.25,
    max: 4,
    hint: 'меньше 1 — замедление, больше 1 — ускорение',
  );

  final double rate;

  @override
  List<ParamSpec> get specs => const [rateSpec];

  @override
  Map<String, Object> toMap() => {'rate': rate};

  @override
  SpeedParams copyWithValues(Map<String, Object?> values) =>
      SpeedParams(rate: OperationParams.read(values, rateSpec, rate));
}

/// Ускорение/замедление: передискретизация фрагмента (как смена скорости
/// плёнки — вместе со скоростью меняется высота тона).
class SpeedChangeOperation extends FragmentOperation<SpeedParams> {
  const SpeedChangeOperation();

  static const operationId = 'speed';

  @override
  String get id => operationId;

  @override
  String get displayName => 'Ускорение/замедление';

  @override
  String get description => 'меняет скорость фрагмента вместе с высотой тона';

  @override
  bool get changesTimeline => true;

  @override
  SpeedParams createDefaultParams() => SpeedParams();

  @override
  AudioBuffer apply(AudioBuffer input, SpeedParams params) => Resampler.changeSpeed(input, params.rate);

  @override
  String describe(SpeedParams params) =>
      '×${SpeedParams.rateSpec.format(params.rate)}${params.rate < 1 ? ' (замедление)' : ' (ускорение)'}';
}
