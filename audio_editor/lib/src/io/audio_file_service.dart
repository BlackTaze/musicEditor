import 'dart:io';

import '../audio/audio_buffer.dart';
import '../audio/decoded_audio.dart';
import '../codecs/audio_codec.dart';
import '../codecs/codec_registry.dart';
import '../domain/audio_file_metadata.dart';
import '../dsp/resampler.dart';
import '../errors.dart';
import '../util/background.dart';
import 'audio_byte_source.dart';
import 'export_settings.dart';

/// Открытие и сохранение аудиофайлов через реестр кодеков.
class AudioFileService {
  AudioFileService(this.codecs);

  final CodecRegistry codecs;

  /// Только заголовки и теги, без декодирования звука.
  Future<AudioFileMetadata> readMetadata(String path) async {
    final source = await _fileSource(path);
    return (await codecs.resolve(source)).readMetadata(source);
  }

  /// Открывает файл. Если кодек позволяет, декодирование идёт через [runner]
  /// (во Flutter — в фоновом изоляте).
  Future<DecodedAudio> openFile(String path, {BackgroundRunner runner = runInCurrentIsolate}) async =>
      openSource(await _fileSource(path), runner: runner);

  Future<DecodedAudio> openSource(AudioByteSource source, {BackgroundRunner runner = runInCurrentIsolate}) async {
    final codec = await codecs.resolve(source);
    return codec.supportsBackgroundIsolate ? _decodeIn(runner, codec, source) : decodeWith(codec, source);
  }

  static Future<DecodedAudio> _decodeIn(BackgroundRunner runner, AudioCodec codec, AudioByteSource source) =>
      runner(() => decodeWith(codec, source));

  static Future<DecodedAudio> decodeWith(AudioCodec codec, AudioByteSource source) async {
    final decoded = await codec.decode(source);
    if (decoded.pcm.isEmpty) {
      throw const CorruptedAudioException('Файл не содержит аудиоданных');
    }
    return decoded;
  }

  /// Кодирует [pcm] и записывает файл.
  Future<File> export(
    AudioBuffer pcm,
    String path,
    ExportSettings settings, {
    AudioFileMetadata? metadata,
  }) async {
    final codec = await requireEncoder(settings.format);
    return encodeToFile(codec, pcm, path, settings, metadata: metadata);
  }

  /// Кодек формата, проверенный на готовность к записи.
  Future<AudioCodec> requireEncoder(String format) async {
    final codec = codecs.forFormat(format);
    if (!codec.canEncode) {
      throw UnsupportedFormatException('Сохранение в ${codec.displayName} не поддерживается');
    }
    final problem = await codec.checkAvailability(forEncoding: true);
    if (problem != null) throw CodecUnavailableException(problem);
    return codec;
  }

  /// Приводит PCM к ограничениям формата и настройкам экспорта.
  static AudioBuffer prepareForExport(AudioBuffer pcm, AudioCodec codec, ExportSettings settings) {
    var result = pcm;
    final channels = codec.conformChannels(settings.channels ?? pcm.channels);
    if (channels != result.channels) result = result.withChannelCount(channels);
    final sampleRate = codec.conformSampleRate(settings.sampleRate ?? pcm.sampleRate);
    if (sampleRate != result.sampleRate) result = Resampler.resample(result, sampleRate);
    return result;
  }

  /// Приводит PCM к формату, кодирует и атомарно записывает файл (через `.part`).
  /// Статический метод без ссылок на сервис — его можно вызывать в фоновом изоляте.
  static Future<File> encodeToFile(
    AudioCodec codec,
    AudioBuffer pcm,
    String path,
    ExportSettings settings, {
    AudioFileMetadata? metadata,
  }) async {
    final prepared = prepareForExport(pcm, codec, settings);
    final target = File(path);
    await target.parent.create(recursive: true);
    final temp = File('$path.part');
    final sink = temp.openWrite();
    try {
      await sink.addStream(codec.encode(prepared, settings, metadata: metadata));
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
    return temp.rename(path);
  }

  Future<AudioByteSource> _fileSource(String path) async {
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.notFound) {
      throw AudioEditorException('Файл не найден: $path');
    }
    if (type == FileSystemEntityType.directory) {
      throw AudioEditorException('Это каталог, а не файл: $path');
    }
    return AudioByteSource.file(path);
  }
}
