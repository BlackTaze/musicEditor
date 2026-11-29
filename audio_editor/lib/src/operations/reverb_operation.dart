import 'dart:math' as math;
import 'dart:typed_data';

import '../audio/audio_buffer.dart';
import '../dsp/biquad.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';
import 'param_spec.dart';

class ReverbParams extends OperationParams {
  ReverbParams({
    double roomSize = 0.5,
    double decay = 1.5,
    double mix = 0.3,
    double delay = 20,
    String filterType = 'lowpass',
  })  : roomSize = roomSizeSpec.normalize(roomSize),
        decay = decaySpec.normalize(decay),
        mix = mixSpec.normalize(mix),
        delay = delaySpec.normalize(delay),
        filterType = filterTypeSpec.normalize(filterType);

  static const roomSizeSpec = NumberParamSpec(
    key: 'roomSize',
    label: 'Размер помещения',
    min: 0,
    max: 1,
    hint: '0 — маленькая комната, 1 — большой зал',
  );
  static const decaySpec = NumberParamSpec(
    key: 'decay',
    label: 'Время затухания',
    unit: 'с',
    min: 0.1,
    max: 10,
    hint: 'за это время хвост реверберации затихает на 60 дБ (RT60)',
  );
  static const mixSpec = NumberParamSpec(
    key: 'mix',
    label: 'Доля эффекта',
    min: 0,
    max: 1,
    hint: '0 — только исходный звук, 1 — только реверберация',
  );
  static const delaySpec = NumberParamSpec(
    key: 'delay',
    label: 'Предзадержка',
    unit: 'мс',
    min: 0,
    max: 500,
    decimals: 0,
  );
  static const filterTypeSpec = ChoiceParamSpec(
    key: 'filterType',
    label: 'Фильтр хвоста',
    options: ['none', 'lowpass', 'highpass'],
    optionLabels: {
      'none': 'без фильтра',
      'lowpass': 'тёплый хвост (гасит высокие частоты)',
      'highpass': 'прозрачный хвост (убирает гул)',
    },
  );

  final double roomSize;
  final double decay;
  final double mix;
  final double delay;
  final String filterType;

  @override
  List<ParamSpec> get specs => const [roomSizeSpec, decaySpec, mixSpec, delaySpec, filterTypeSpec];

  @override
  Map<String, Object> toMap() => {
        'roomSize': roomSize,
        'decay': decay,
        'mix': mix,
        'delay': delay,
        'filterType': filterType,
      };

  @override
  ReverbParams copyWithValues(Map<String, Object?> values) => ReverbParams(
        roomSize: OperationParams.read(values, roomSizeSpec, roomSize),
        decay: OperationParams.read(values, decaySpec, decay),
        mix: OperationParams.read(values, mixSpec, mix),
        delay: OperationParams.read(values, delaySpec, delay),
        filterType: OperationParams.read(values, filterTypeSpec, filterType),
      );
}

/// Реверберация Шрёдера–Мурера (схема Freeverb): 8 параллельных гребенчатых
/// фильтров с затуханием по RT60 и 4 последовательных фазовых фильтра.
/// Длина фрагмента не меняется — хвост обрезается по его границе.
class ReverbOperation extends FragmentOperation<ReverbParams> {
  const ReverbOperation();

  static const operationId = 'reverb';
  static const _combTunings = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
  static const _allpassTunings = [556, 441, 341, 225];
  static const _stereoSpread = 23;

  @override
  String get id => operationId;

  @override
  String get displayName => 'Реверберация';

  @override
  String get description => 'добавляет отражения помещения';

  @override
  bool get changesTimeline => false;

  @override
  ReverbParams createDefaultParams() => ReverbParams();

  @override
  AudioBuffer apply(AudioBuffer input, ReverbParams params) => AudioBuffer(
        sampleRate: input.sampleRate,
        channelData: [
          for (var c = 0; c < input.channels; c++)
            _processChannel(input.channelData[c], input.sampleRate, params, c.isOdd ? _stereoSpread : 0),
        ],
      );

  Float32List _processChannel(Float32List src, int sampleRate, ReverbParams p, int spread) {
    final scale = sampleRate / 44100;
    final roomScale = 0.4 + 1.2 * p.roomSize;
    final damping = p.filterType == 'lowpass' ? 0.4 : 0.0;
    final combs = [
      for (final t in _combTunings)
        _Comb(math.max(1, ((t + spread) * scale * roomScale).round()), p.decay, sampleRate, damping),
    ];
    final allpasses = [
      for (final t in _allpassTunings) _Allpass(math.max(1, ((t + spread) * scale).round())),
    ];
    final highPass = p.filterType == 'highpass' ? Biquad.highPass(300, sampleRate) : null;

    // Нормировка: энергия суммы гребенчатых фильтров ≈ N / (1 - g²).
    final meanFeedback = combs.map((c) => c.feedback).reduce((a, b) => a + b) / combs.length;
    final inputGain = math.sqrt((1 - meanFeedback * meanFeedback) / combs.length);

    final preDelay = (p.delay / 1000 * sampleRate).round();
    final delayLine = Float32List(preDelay + 1);
    var delayIndex = 0;

    final dry = 1 - p.mix, wet = p.mix;
    final out = Float32List(src.length);
    for (var i = 0; i < src.length; i++) {
      final x = src[i];
      var delayed = x;
      if (preDelay > 0) {
        delayed = delayLine[delayIndex];
        delayLine[delayIndex] = x;
        if (++delayIndex >= delayLine.length) delayIndex = 0;
      }
      final excitation = delayed * inputGain;
      var acc = 0.0;
      for (final comb in combs) {
        acc += comb.process(excitation);
      }
      for (final allpass in allpasses) {
        acc = allpass.process(acc);
      }
      if (highPass != null) acc = highPass.process(acc);
      out[i] = x * dry + acc * wet;
    }
    return out;
  }

  @override
  String describe(ReverbParams params) => 'комната ${ReverbParams.roomSizeSpec.format(params.roomSize)}, '
      'RT60 ${ReverbParams.decaySpec.format(params.decay)} с, '
      'эффект ${(params.mix * 100).round()}%, '
      'предзадержка ${params.delay.round()} мс, фильтр ${params.filterType}';
}

class _Comb {
  _Comb(int length, double rt60, int sampleRate, this.damping)
      : buffer = Float32List(length),
        feedback = math.pow(10, -3 * length / (rt60 * sampleRate)).toDouble();

  final Float32List buffer;
  final double feedback;
  final double damping;
  double _store = 0;
  int _index = 0;

  double process(double input) {
    final output = buffer[_index];
    _store = output * (1 - damping) + _store * damping;
    buffer[_index] = input + _store * feedback;
    if (++_index >= buffer.length) _index = 0;
    return output;
  }
}

class _Allpass {
  _Allpass(int length) : buffer = Float32List(length);

  static const feedback = 0.5;
  final Float32List buffer;
  int _index = 0;

  double process(double input) {
    final buffered = buffer[_index];
    final output = buffered - input;
    buffer[_index] = input + buffered * feedback;
    if (++_index >= buffer.length) _index = 0;
    return output;
  }
}
