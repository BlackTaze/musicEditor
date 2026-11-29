/// Параметры сохранения изменённого файла.
class ExportSettings {
  const ExportSettings({
    required this.format,
    this.sampleRate,
    this.bitrate = 192,
    this.bitDepth = 16,
    this.channels,
  });

  /// Идентификатор формата (`mp3`, `flac`, `wav`, …).
  final String format;

  /// Частота дискретизации; `null` — как у исходного файла.
  final int? sampleRate;

  /// Битрейт для форматов с потерями, кбит/с.
  final int bitrate;

  /// Разрядность для форматов без потерь.
  final int bitDepth;

  /// Число каналов; `null` — как у исходного файла.
  final int? channels;

  ExportSettings copyWith({String? format, int? sampleRate, int? bitrate, int? bitDepth, int? channels}) =>
      ExportSettings(
        format: format ?? this.format,
        sampleRate: sampleRate ?? this.sampleRate,
        bitrate: bitrate ?? this.bitrate,
        bitDepth: bitDepth ?? this.bitDepth,
        channels: channels ?? this.channels,
      );
}
