import 'dart:math' as math;
import 'dart:typed_data';

/// Биквадратный IIR-фильтр (формулы RBJ Audio EQ Cookbook),
/// транспонированная прямая форма II.
class Biquad {
  Biquad._(this.b0, this.b1, this.b2, this.a1, this.a2);

  factory Biquad._normalized(double b0, double b1, double b2, double a0, double a1, double a2) =>
      Biquad._(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0);

  factory Biquad.lowPass(double frequency, int sampleRate, {double q = math.sqrt1_2}) {
    final w0 = _omega(frequency, sampleRate);
    final cosW = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    return Biquad._normalized((1 - cosW) / 2, 1 - cosW, (1 - cosW) / 2, 1 + alpha, -2 * cosW, 1 - alpha);
  }

  factory Biquad.highPass(double frequency, int sampleRate, {double q = math.sqrt1_2}) {
    final w0 = _omega(frequency, sampleRate);
    final cosW = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    return Biquad._normalized((1 + cosW) / 2, -(1 + cosW), (1 + cosW) / 2, 1 + alpha, -2 * cosW, 1 - alpha);
  }

  /// Колоколообразный (peaking) фильтр эквалайзера.
  factory Biquad.peaking(double frequency, double gainDb, double q, int sampleRate) {
    final w0 = _omega(frequency, sampleRate);
    final cosW = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    final a = math.pow(10, gainDb / 40).toDouble();
    return Biquad._normalized(1 + alpha * a, -2 * cosW, 1 - alpha * a, 1 + alpha / a, -2 * cosW, 1 - alpha / a);
  }

  final double b0, b1, b2, a1, a2;
  double _z1 = 0;
  double _z2 = 0;

  static double _omega(double frequency, int sampleRate) {
    final nyquist = sampleRate / 2;
    final f = frequency.clamp(1.0, nyquist * 0.98).toDouble();
    return 2 * math.pi * f / sampleRate;
  }

  void reset() {
    _z1 = 0;
    _z2 = 0;
  }

  double process(double x) {
    final y = b0 * x + _z1;
    _z1 = b1 * x - a1 * y + _z2;
    _z2 = b2 * x - a2 * y;
    return y;
  }

  void processInPlace(Float32List data) {
    var z1 = _z1, z2 = _z2;
    for (var i = 0; i < data.length; i++) {
      final x = data[i];
      final y = b0 * x + z1;
      z1 = b1 * x - a1 * y + z2;
      z2 = b2 * x - a2 * y;
      data[i] = y;
    }
    _z1 = z1;
    _z2 = z2;
  }

  /// Амплитудная характеристика (дБ) на частоте [frequency] — для тестов и UI.
  double magnitudeDb(double frequency, int sampleRate) {
    final w = 2 * math.pi * frequency / sampleRate;
    final cos1 = math.cos(w), sin1 = math.sin(w), cos2 = math.cos(2 * w), sin2 = math.sin(2 * w);
    final nr = b0 + b1 * cos1 + b2 * cos2, ni = -(b1 * sin1 + b2 * sin2);
    final dr = 1 + a1 * cos1 + a2 * cos2, di = -(a1 * sin1 + a2 * sin2);
    final mag = math.sqrt((nr * nr + ni * ni) / (dr * dr + di * di));
    return 20 * math.log(mag) / math.ln10;
  }
}
