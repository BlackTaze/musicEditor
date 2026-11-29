import 'dart:math' as math;

/// Децибелы → линейный коэффициент усиления.
double dbToGain(double db) => math.pow(10, db / 20).toDouble();

/// Гиперболический тангенс (в `dart:math` его нет).
double tanh(double x) {
  if (x > 20) return 1;
  if (x < -20) return -1;
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}
