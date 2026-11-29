import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Пример сторонней операции — регистрируется без изменения ядра.
class ReverseOperation extends FragmentOperation<EmptyParams> {
  const ReverseOperation();

  @override
  String get id => 'reverse';

  @override
  String get displayName => 'Реверс';

  @override
  bool get changesTimeline => false;

  @override
  EmptyParams createDefaultParams() => const EmptyParams();

  @override
  AudioBuffer apply(AudioBuffer input, EmptyParams params) => AudioBuffer(
        sampleRate: input.sampleRate,
        channelData: [for (final c in input.channelData) Float32List.fromList(c.reversed.toList())],
      );
}

/// Амплитуда синусоиды частоты [f] в сигнале (проекция на sin/cos).
double toneAmplitude(Float32List x, double f, int sampleRate) {
  var s = 0.0, c = 0.0;
  for (var i = 0; i < x.length; i++) {
    final phase = 2 * math.pi * f * i / sampleRate;
    s += x[i] * math.sin(phase);
    c += x[i] * math.cos(phase);
  }
  return 2 * math.sqrt(s * s + c * c) / x.length;
}

void main() {
  final input = sineBuffer(seconds: 1);

  test('реестр содержит шесть встроенных операций по порядку', () {
    final registry = OperationRegistry.withBuiltins();
    expect(registry.list().map((d) => d.id), ['speed', 'cut', 'duplicate', 'reverb', 'distortion', 'equalizer']);
    expect(() => registry.registerOperation(const CutOperation()), throwsArgumentError);
  });

  test('новая операция регистрируется и выполняется движком', () {
    final registry = OperationRegistry.withBuiltins()..registerOperation(const ReverseOperation());
    final engine = AudioEngine(registry);
    final out = engine.applyOperationToBuffer(input, 'reverse', const EmptyParams());
    expect(out.channelData[0].first, input.channelData[0].last);
  });

  group('параметры', () {
    test('проверка диапазонов и разбор ввода', () {
      expect(() => SpeedParams(rate: 10), throwsArgumentError);
      final params = SpeedParams().copyWithValues({'rate': SpeedParams.rateSpec.parse('0,5')});
      expect(params.rate, 0.5);
      expect(ReverbParams.filterTypeSpec.parse('3'), 'highpass');
      expect(CutParams.removeSelectedSpec.parse('нет'), isFalse);
      expect(() => DuplicateParams.countSpec.parse('1.5'), throwsFormatException);
    });

    test('полосы эквалайзера задаются строкой', () {
      final bands = EqualizerParams.bandsSpec.parse('100:6:0.7; 5000 -3 2');
      final params = EqualizerParams().copyWithValues({'bands': bands});
      expect(params.bands, hasLength(2));
      expect(params.bands[1].gain, -3);
      expect(() => EqualizerParams.bandsSpec.parse('100:6'), throwsFormatException);
      expect(() => EqualizerParams.bandsSpec.parse('10:6:1'), throwsArgumentError);
    });
  });

  test('ускорение и замедление меняют длину, сохраняя тон в пропорции', () {
    final faster = const SpeedChangeOperation().apply(input, SpeedParams(rate: 2));
    expect(faster.frameCount, input.frameCount ~/ 2);
    // 440 Гц при ускорении ×2 становится 880 Гц.
    final mid = faster.channelData[0].sublist(2000, 20000);
    expect(toneAmplitude(mid, 880, 44100), closeTo(0.5, 0.02));
    expect(toneAmplitude(mid, 440, 44100), lessThan(0.01));

    final slower = const SpeedChangeOperation().apply(input, SpeedParams(rate: 0.5));
    expect(slower.frameCount, input.frameCount * 2);
  });

  test('вырезание и дублирование', () {
    expect(const CutOperation().apply(input, const CutParams()).frameCount, 0);
    expect(const CutOperation().apply(input, const CutParams(removeSelected: false)).frameCount, input.frameCount);
    final dup = const DuplicateOperation().apply(input, DuplicateParams(count: 2));
    expect(dup.frameCount, input.frameCount * 3);
    expect(dup.channelData[1][input.frameCount + 17], input.channelData[1][17]);
  });

  test('реверберация сохраняет длину и добавляет хвост после конца звука', () {
    final burst = AudioBuffer(sampleRate: 44100, channelData: [
      Float32List(44100)..fillRange(0, 2000, 0.5),
      Float32List(44100)..fillRange(0, 2000, 0.5),
    ]);
    final out = const ReverbOperation().apply(burst, ReverbParams(mix: 0.5, decay: 2, delay: 0));
    expect(out.frameCount, burst.frameCount);
    final tail = AudioBuffer(sampleRate: 44100, channelData: [out.channelData[0].sublist(10000, 20000)]);
    expect(tail.rms(), greaterThan(0.001));
    expect(out.peak(), lessThan(2));
    // Стереоразнос: каналы хвоста различаются.
    expect(out.channelData[0][15000], isNot(out.channelData[1][15000]));
  });

  test('перегруз ограничивает амплитуду и добавляет гармоники', () {
    final out = const DistortionOperation().apply(input, DistortionParams(drive: 30, outputGain: 0, cutoff: 20000));
    expect(out.peak(), lessThanOrEqualTo(1.0));
    expect(toneAmplitude(out.channelData[0], 1320, 44100), greaterThan(0.05)); // 3-я гармоника
  });

  test('эквалайзер усиливает и ослабляет нужные частоты', () {
    final params = EqualizerParams(bands: const [EqBand(frequency: 440, gain: 6, q: 1)]);
    final out = const EqualizerOperation().apply(input, params);
    final settled = out.channelData[0].sublist(4410);
    expect(toneAmplitude(settled, 440, 44100), closeTo(0.5 * 1.995, 0.03));
    expect(Biquad.peaking(1000, -6, 1, 44100).magnitudeDb(1000, 44100), closeTo(-6, 0.01));
  });
}
