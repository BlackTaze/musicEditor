import 'dart:typed_data';

import '../audio/audio_buffer.dart';
import '../dsp/biquad.dart';
import 'fragment_operation.dart';
import 'operation_params.dart';
import 'param_spec.dart';

/// Полоса параметрического эквалайзера.
class EqBand {
  const EqBand({required this.frequency, required this.gain, this.q = 1.0});

  factory EqBand.fromMap(Map<String, Object> map) => EqBand(
        frequency: map['frequency']! as double,
        gain: map['gain']! as double,
        q: map['q']! as double,
      );

  /// Центральная частота, Гц.
  final double frequency;

  /// Усиление/ослабление, дБ.
  final double gain;

  /// Добротность (ширина полосы).
  final double q;

  Map<String, Object> toMap() => {'frequency': frequency, 'gain': gain, 'q': q};
}

class EqualizerParams extends OperationParams {
  EqualizerParams({List<EqBand>? bands})
      : bands = List.unmodifiable(
          bandsSpec.normalize([for (final b in bands ?? defaultBands) b.toMap()]).map(EqBand.fromMap),
        );

  static const defaultBands = [
    EqBand(frequency: 100, gain: 4, q: 0.7),
    EqBand(frequency: 1000, gain: -2, q: 1),
    EqBand(frequency: 8000, gain: 3, q: 0.7),
  ];

  static const bandsSpec = ListParamSpec(
    key: 'bands',
    label: 'Полосы',
    minItems: 1,
    maxItems: 10,
    hint: 'каждая полоса — частота (Гц), усиление (дБ) и добротность; '
        'например «100:4:0.7; 1000:-2:1; 8000:3:0.7»',
    itemSpecs: [
      NumberParamSpec(key: 'frequency', label: 'Частота', unit: 'Гц', min: 20, max: 20000, decimals: 0),
      NumberParamSpec(key: 'gain', label: 'Усиление', unit: 'дБ', min: -24, max: 24, decimals: 1),
      NumberParamSpec(key: 'q', label: 'Добротность', min: 0.1, max: 10),
    ],
  );

  final List<EqBand> bands;

  @override
  List<ParamSpec> get specs => const [bandsSpec];

  @override
  Map<String, Object> toMap() => {
        'bands': [for (final b in bands) b.toMap()],
      };

  @override
  EqualizerParams copyWithValues(Map<String, Object?> values) {
    if (!values.containsKey(bandsSpec.key)) return this;
    final maps = bandsSpec.normalize(values[bandsSpec.key]);
    return EqualizerParams(bands: [for (final m in maps) EqBand.fromMap(m)]);
  }
}

/// Параметрический эквалайзер: каскад колоколообразных биквадратных фильтров.
class EqualizerOperation extends FragmentOperation<EqualizerParams> {
  const EqualizerOperation();

  static const operationId = 'equalizer';

  @override
  String get id => operationId;

  @override
  String get displayName => 'Эквалайзер';

  @override
  String get description => 'усиливает или ослабляет полосы частот';

  @override
  bool get changesTimeline => false;

  @override
  EqualizerParams createDefaultParams() => EqualizerParams();

  @override
  AudioBuffer apply(AudioBuffer input, EqualizerParams params) => AudioBuffer(
        sampleRate: input.sampleRate,
        channelData: [
          for (final src in input.channelData) _process(src, params.bands, input.sampleRate),
        ],
      );

  static Float32List _process(Float32List src, List<EqBand> bands, int sampleRate) {
    final dst = Float32List.fromList(src);
    for (final band in bands) {
      Biquad.peaking(band.frequency, band.gain, band.q, sampleRate).processInPlace(dst);
    }
    return dst;
  }

  @override
  String describe(EqualizerParams params) => EqualizerParams.bandsSpec.format(params.toMap()['bands']);
}
