// Пример расширения редактора новой операцией без изменения его кода.
//
//   dart run example/custom_operation_example.dart путь/к/файлу.mp3
//
// В меню «Применить операцию» появятся пункты «Реверс» и «Громкость».

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:audio_editor/console.dart';

/// Операция без параметров: проигрывает фрагмент задом наперёд.
class ReverseOperation extends FragmentOperation<EmptyParams> {
  const ReverseOperation();

  @override
  String get id => 'reverse';

  @override
  String get displayName => 'Реверс';

  @override
  String get description => 'фрагмент звучит задом наперёд';

  @override
  bool get changesTimeline => false;

  @override
  EmptyParams createDefaultParams() => const EmptyParams();

  @override
  AudioBuffer apply(AudioBuffer input, EmptyParams params) => AudioBuffer(
        sampleRate: input.sampleRate,
        channelData: [
          for (final channel in input.channelData) Float32List.fromList(channel.reversed.toList()),
        ],
      );
}

/// Операция с параметром: консоль сама построит запрос по [ParamSpec].
class GainParams extends OperationParams {
  GainParams({double gain = -6}) : gain = gainSpec.normalize(gain);

  static const gainSpec = NumberParamSpec(
    key: 'gain',
    label: 'Изменение громкости',
    unit: 'дБ',
    min: -40,
    max: 20,
    decimals: 1,
  );

  final double gain;

  @override
  List<ParamSpec> get specs => const [gainSpec];

  @override
  Map<String, Object> toMap() => {'gain': gain};

  @override
  GainParams copyWithValues(Map<String, Object?> values) =>
      GainParams(gain: OperationParams.read(values, gainSpec, gain));
}

class GainOperation extends FragmentOperation<GainParams> {
  const GainOperation();

  @override
  String get id => 'gain';

  @override
  String get displayName => 'Громкость';

  @override
  bool get changesTimeline => false;

  @override
  GainParams createDefaultParams() => GainParams();

  @override
  AudioBuffer apply(AudioBuffer input, GainParams params) {
    final factor = math.pow(10, params.gain / 20).toDouble();
    return AudioBuffer(
      sampleRate: input.sampleRate,
      channelData: [
        for (final channel in input.channelData) Float32List.fromList([for (final v in channel) v * factor]),
      ],
    );
  }

  @override
  String describe(GainParams params) => '${params.gain} дБ';
}

Future<void> main(List<String> arguments) async {
  await AudioEditorApp(
    configure: (viewModel) => viewModel.operations
      ..registerOperation(const ReverseOperation())
      ..registerOperation(const GainOperation()),
  ).run(arguments);
}
