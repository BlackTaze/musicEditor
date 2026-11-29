import 'dart:typed_data';

/// Бэкенд преобразования сжатого MP3-битового потока ↔ PCM.
///
/// Разбор заголовков и тегов MP3 выполняется на Dart (`Mp3HeaderScanner`),
/// а психоакустическое (де)кодирование делегируется бэкенду. На десктопе это
/// `FfmpegMp3Backend`, во Flutter-приложении — системный декодер через канал
/// платформы. Формат PCM обмена: interleaved float32 LE с частотой и числом
/// каналов, которые запросил кодек.
abstract class Mp3Backend {
  String get name;

  /// `false`, если бэкенд работает через каналы платформы Flutter и поэтому
  /// должен вызываться только из главного изолята.
  bool get supportsBackgroundIsolate;

  /// `null`, если бэкенд готов, иначе — причина недоступности.
  Future<String?> checkAvailability({bool forEncoding = false});

  /// [sourcePath] — путь к исходному файлу, если байты читаются с диска
  /// (нативному декодеру удобнее открыть файл, чем принимать поток).
  Stream<Uint8List> decode(
    Stream<Uint8List> mp3, {
    required int sampleRate,
    required int channels,
    String? sourcePath,
  });

  Stream<Uint8List> encode(
    Stream<Uint8List> pcmFloat32, {
    required int sampleRate,
    required int channels,
    required int bitrateKbps,
  });
}
