/// Метаданные, извлечённые из заголовков аудиофайла.
class AudioFileMetadata {
  const AudioFileMetadata({
    required this.title,
    required this.format,
    required this.duration,
    required this.sampleRate,
    required this.channels,
    this.bitDepth,
    this.bitrate,
    this.artist,
    this.album,
    this.tags = const {},
    this.technical = const {},
  });

  /// Название трека (из тегов, иначе — имя файла).
  final String title;

  /// Идентификатор формата: `mp3`, `flac`, `wav`, …
  final String format;
  final Duration duration;
  final int sampleRate;
  final int channels;

  /// Разрядность (для форматов без потерь); `null` для MP3.
  final int? bitDepth;

  /// Средний битрейт, кбит/с.
  final int? bitrate;
  final String? artist;
  final String? album;

  /// «Сырые» теги в терминах формата (ID3-кадры, Vorbis comments, RIFF INFO).
  final Map<String, String> tags;

  /// Технические сведения из заголовков (версия MPEG, блоки FLAC и т.п.).
  final Map<String, String> technical;

  String get channelLayout => switch (channels) {
        1 => 'моно',
        2 => 'стерео',
        _ => '$channels кан.',
      };

  String get summary => [
        format.toUpperCase(),
        '$sampleRate Гц',
        channelLayout,
        if (bitDepth != null) '$bitDepth бит',
        if (bitrate != null) '$bitrate кбит/с',
      ].join(', ');

  AudioFileMetadata copyWith({
    String? title,
    String? format,
    Duration? duration,
    int? sampleRate,
    int? channels,
    int? bitDepth,
    int? bitrate,
    String? artist,
    String? album,
    Map<String, String>? tags,
    Map<String, String>? technical,
  }) =>
      AudioFileMetadata(
        title: title ?? this.title,
        format: format ?? this.format,
        duration: duration ?? this.duration,
        sampleRate: sampleRate ?? this.sampleRate,
        channels: channels ?? this.channels,
        bitDepth: bitDepth ?? this.bitDepth,
        bitrate: bitrate ?? this.bitrate,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        tags: tags ?? this.tags,
        technical: technical ?? this.technical,
      );
}
