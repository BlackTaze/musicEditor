import 'dart:io';

import 'package:audio_editor/audio_editor.dart';
import 'package:flutter/services.dart';

/// MP3 на телефоне: разбор заголовков остаётся в ядре на Dart, а звук
/// декодирует системный декодер (iOS — AVAudioFile) через канал платформы.
/// Нативная сторона пишет PCM (float32 LE, чередующиеся каналы) во временный
/// файл, Dart читает его потоком.
///
/// Системного MP3-кодера нет ни в iOS, ни в Android, поэтому сохранение
/// в MP3 на устройстве недоступно (FLAC и WAV кодируются ядром на Dart).
class PlatformMp3Backend implements Mp3Backend {
  PlatformMp3Backend({MethodChannel? channel}) : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'audio_editor/mp3';
  final MethodChannel _channel;

  @override
  String get name => 'системный декодер';

  @override
  bool get supportsBackgroundIsolate => false;

  @override
  Future<String?> checkAvailability({bool forEncoding = false}) async {
    if (!Platform.isIOS && !Platform.isAndroid) return 'системный MP3-декодер есть только в iOS и Android';
    if (forEncoding) {
      return 'в iOS и Android нет системного MP3-кодера — сохраните результат в FLAC или WAV';
    }
    return null;
  }

  @override
  Stream<Uint8List> decode(
    Stream<Uint8List> mp3, {
    required int sampleRate,
    required int channels,
    String? sourcePath,
  }) async* {
    File? copy;
    var path = sourcePath;
    if (path == null) {
      copy = File('${Directory.systemTemp.path}/mp3_${DateTime.now().microsecondsSinceEpoch}.mp3');
      final sink = copy.openWrite();
      await sink.addStream(mp3);
      await sink.close();
      path = copy.path;
    }
    final Map<String, Object?>? result;
    try {
      result = await _channel.invokeMapMethod<String, Object?>('decode', {
        'path': path,
        'sampleRate': sampleRate,
        'channels': channels,
      });
    } on PlatformException catch (e) {
      throw CorruptedAudioException('Системный декодер не смог прочитать MP3: ${e.message ?? e.code}');
    } on MissingPluginException {
      throw const CodecUnavailableException('Системный MP3-декодер не подключён в этой сборке');
    } finally {
      await copy?.delete();
    }
    final pcmPath = result?['pcmPath'] as String?;
    if (pcmPath == null) throw const CorruptedAudioException('Системный декодер не вернул данные');
    final gotRate = result?['sampleRate'] as int?;
    final gotChannels = result?['channels'] as int?;
    final pcm = File(pcmPath);
    try {
      if (gotRate != sampleRate || gotChannels != channels) {
        throw CorruptedAudioException(
          'Декодер вернул $gotRate Гц/$gotChannels кан., '
          'а в заголовках MP3 указано $sampleRate Гц/$channels кан.',
        );
      }
      await for (final chunk in pcm.openRead()) {
        yield chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      }
    } finally {
      if (await pcm.exists()) await pcm.delete();
    }
  }

  @override
  Stream<Uint8List> encode(
    Stream<Uint8List> pcmFloat32, {
    required int sampleRate,
    required int channels,
    required int bitrateKbps,
  }) => throw const CodecUnavailableException(
    'В iOS и Android нет системного MP3-кодера — сохраните результат в FLAC или WAV',
  );
}
