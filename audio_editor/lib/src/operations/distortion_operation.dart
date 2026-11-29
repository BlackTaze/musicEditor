import 'dart:typed_data';

import '../audio/audio_buffer.dart';
import '../dsp/biquad.dart';
import '../dsp/dsp_math.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';
import 'param_spec.dart';

class DistortionParams extends OperationParams {
  DistortionParams({double drive = 18, double outputGain = -6, double cutoff = 6000})
      : drive = driveSpec.normalize(drive),
        outputGain = outputGainSpec.normalize(outputGain),
        cutoff = cutoffSpec.normalize(cutoff);

  static const driveSpec = NumberParamSpec(
    key: 'drive',
    label: 'Усиление (драйв)',
    unit: 'дБ',
    min: 0,
    max: 48,
    decimals: 1,
    hint: 'насколько сильно сигнал загоняется в насыщение',
  );
  static const outputGainSpec = NumberParamSpec(
    key: 'outputGain',
    label: 'Выходная громкость',
    unit: 'дБ',
    min: -24,
    max: 12,
    decimals: 1,
  );
  static const cutoffSpec = NumberParamSpec(
    key: 'cutoff',
    label: 'Частота среза',
    unit: 'Гц',
    min: 200,
    max: 20000,
    decimals: 0,
    hint: 'фильтр после перегруза: ниже — мягче и темнее звук',
  );

  final double drive;
  final double outputGain;
  final double cutoff;

  @override
  List<ParamSpec> get specs => const [driveSpec, outputGainSpec, cutoffSpec];

  @override
  Map<String, Object> toMap() => {'drive': drive, 'outputGain': outputGain, 'cutoff': cutoff};

  @override
  DistortionParams copyWithValues(Map<String, Object?> values) => DistortionParams(
        drive: OperationParams.read(values, driveSpec, drive),
        outputGain: OperationParams.read(values, outputGainSpec, outputGain),
        cutoff: OperationParams.read(values, cutoffSpec, cutoff),
      );
}

/// Перегруз: мягкое ограничение `tanh(drive · x)`, затем ФНЧ и выходное усиление.
class DistortionOperation extends FragmentOperation<DistortionParams> {
  const DistortionOperation();

  static const operationId = 'distortion';

  @override
  String get id => operationId;

  @override
  String get displayName => 'Перегруз';

  @override
  String get description => 'насыщение/дисторшн с регулировкой тона';

  @override
  bool get changesTimeline => false;

  @override
  DistortionParams createDefaultParams() => DistortionParams();

  @override
  AudioBuffer apply(AudioBuffer input, DistortionParams params) {
    final drive = dbToGain(params.drive);
    final output = dbToGain(params.outputGain);
    final useFilter = params.cutoff < input.sampleRate * 0.45;
    return AudioBuffer(
      sampleRate: input.sampleRate,
      channelData: [
        for (final src in input.channelData)
          _process(src, drive, output, useFilter ? Biquad.lowPass(params.cutoff, input.sampleRate) : null),
      ],
    );
  }

  static Float32List _process(Float32List src, double drive, double output, Biquad? lowPass) {
    final dst = Float32List(src.length);
    for (var i = 0; i < src.length; i++) {
      var y = tanh(src[i] * drive);
      if (lowPass != null) y = lowPass.process(y);
      dst[i] = y * output;
    }
    return dst;
  }

  @override
  String describe(DistortionParams params) => 'драйв ${DistortionParams.driveSpec.format(params.drive)} дБ, '
      'выход ${DistortionParams.outputGainSpec.format(params.outputGain)} дБ, '
      'срез ${params.cutoff.round()} Гц';
}
