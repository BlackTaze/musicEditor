import 'dart:typed_data';

import '../errors.dart';
import '../io/audio_byte_source.dart';
import 'audio_codec.dart';
import 'flac/flac_codec.dart';
import 'mp3/ffmpeg_mp3_backend.dart';
import 'mp3/id3_tags.dart';
import 'mp3/mp3_backend.dart';
import 'mp3/mp3_codec.dart';
import 'wav/wav_codec.dart';

/// Реестр кодеков: выбор кодека по формату, расширению или сигнатуре.
class CodecRegistry {
  CodecRegistry();

  /// MP3 и FLAC (по заданию) + WAV как пример расширения.
  factory CodecRegistry.withDefaults({Mp3Backend? mp3Backend}) => CodecRegistry()
    ..register(Mp3Codec(backend: mp3Backend ?? FfmpegMp3Backend()))
    ..register(FlacCodec())
    ..register(const WavCodec());

  final Map<String, AudioCodec> _codecs = {};

  List<AudioCodec> get codecs => List.unmodifiable(_codecs.values);

  void register(AudioCodec codec, {bool replace = false}) {
    final id = codec.formatId.toLowerCase();
    if (!replace && _codecs.containsKey(id)) {
      throw ArgumentError('Кодек формата «$id» уже зарегистрирован');
    }
    _codecs[id] = codec;
  }

  List<String> supportedFormats() => _codecs.keys.toList();

  List<String> supportedExtensions() => [for (final c in _codecs.values) ...c.extensions];

  AudioCodec? resolveByExtension(String extension) {
    final ext = extension.toLowerCase().replaceFirst('.', '');
    for (final codec in _codecs.values) {
      if (codec.extensions.contains(ext)) return codec;
    }
    return null;
  }

  AudioCodec forFormat(String format) =>
      _codecs[format.toLowerCase()] ??
      resolveByExtension(format) ??
      (throw UnsupportedFormatException(
          'Формат «$format» не поддерживается. Доступны: ${supportedFormats().join(', ')}'));

  AudioCodec? resolveBySignature(Uint8List head) {
    for (final codec in _codecs.values) {
      if (codec.sniff(head)) return codec;
    }
    return null;
  }

  /// Определяет кодек: по расширению с проверкой сигнатуры, иначе — по сигнатуре.
  /// Тег ID3v2 в начале пропускается: он бывает и перед FLAC.
  Future<AudioCodec> resolve(AudioByteSource source) async {
    var head = await source.readHead(16);
    final byExtension = resolveByExtension(source.extension);
    if (head.length >= 10 && isId3v2Header(head)) {
      final afterTag = await source.readHead(16, offset: Id3v2Tag.totalSize(head));
      if (afterTag.isNotEmpty) head = afterTag;
    }
    if (byExtension != null && byExtension.sniff(head)) return byExtension;
    final bySignature = resolveBySignature(head);
    if (bySignature != null) return bySignature;
    if (byExtension != null) return byExtension; // кодек сам сообщит, что не так
    throw UnsupportedFormatException('Не удалось определить формат «${source.name}». '
        'Поддерживаются: ${supportedExtensions().join(', ')}');
  }
}
