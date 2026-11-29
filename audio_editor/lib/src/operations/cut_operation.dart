import '../audio/audio_buffer.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';
import 'param_spec.dart';

class CutParams extends OperationParams {
  const CutParams({this.removeSelected = true});

  static const removeSelectedSpec = BoolParamSpec(
    key: 'removeSelected',
    label: 'Удалить выбранный фрагмент',
    hint: '«да» — вырезать фрагмент из трека; «нет» — оставить только '
        'этот фрагмент, а всё остальное вырезать (обрезка трека)',
  );

  final bool removeSelected;

  @override
  List<ParamSpec> get specs => const [removeSelectedSpec];

  @override
  Map<String, Object> toMap() => {'removeSelected': removeSelected};

  @override
  CutParams copyWithValues(Map<String, Object?> values) =>
      CutParams(removeSelected: OperationParams.read(values, removeSelectedSpec, removeSelected));
}

/// Вырезание: удаляет фрагмент из трека либо оставляет только его.
class CutOperation extends FragmentOperation<CutParams> {
  const CutOperation();

  static const operationId = 'cut';

  @override
  String get id => operationId;

  @override
  String get displayName => 'Вырезание';

  @override
  String get description => 'удаляет фрагмент или обрезает трек до фрагмента';

  @override
  bool get changesTimeline => true;

  @override
  CutParams createDefaultParams() => const CutParams();

  @override
  AudioBuffer apply(AudioBuffer input, CutParams params) => params.removeSelected
      ? AudioBuffer.silent(sampleRate: input.sampleRate, channels: input.channels, frames: 0)
      : input;

  @override
  bool isolatesFragment(CutParams params) => !params.removeSelected;

  @override
  String describe(CutParams params) => params.removeSelected ? 'фрагмент удалён' : 'оставлен только фрагмент';
}
