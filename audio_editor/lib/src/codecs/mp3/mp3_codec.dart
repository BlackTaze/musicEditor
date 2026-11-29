import 'dart:math' as math;
import 'dart:typed_data';

import '../../audio/audio_buffer.dart';
import '../../audio/decoded_audio.dart';
import '../../domain/audio_file_metadata.dart';
import '../../errors.dart';
import '../../io/audio_byte_source.dart';
import '../../io/export_settings.dart';
import '../../util/paths.dart';
import '../audio_codec.dart';
import '../byte_stream_reader.dart';
import 'id3_tags.dart';
import 'mp3_backend.dart';
import 'mp3_frame_header.dart';
import 'mp3_header_scanner.dart';

/// MP3: заголовки, теги и структура кадров разбираются на Dart,
/// сжатие/распаковка звука — через подключаемый [Mp3Backend].
class Mp3Codec extends AudioCodec {
  Mp3Codec({required this.backend});

  final Mp3Backend backend;

  static const _sampleRates = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000];

  @override
  String get formatId => 'mp3';

  @override
  String get displayName => 'MP3 (сжатие с потерями)';

  @override
  List<String> get extensions => const ['mp3', 'mp2', 'mpga'];

  @override
  bool get isLossy => true;

  @override
  List<int> get supportedBitrates => const [96, 128, 160, 192, 256, 320];

  @override
  bool sniff(Uint8List head) => isId3v2Header(head) || Mp3FrameHeader.parse(head) != null;

  @override
  int conformSampleRate(int sampleRate) =>
      _sampleRates.firstWhere((r) => r >= sampleRate, orElse: () => _sampleRates.last);

  @override
  int conformChannels(int channels) => math.min(channels, 2);

  @override
  Future<String?> checkAvailability({bool forEncoding = false}) => backend.checkAvailability(forEncoding: forEncoding);

  @override
  bool get supportsBackgroundIsolate => backend.supportsBackgroundIsolate;

  @override
  Future<AudioFileMetadata> readMetadata(AudioByteSource source) async {
    final reader = ByteStreamReader(source.bytes);
    try {
      return _toMetadata(await Mp3HeaderScanner.scan(reader), source);
    } finally {
      await reader.cancel();
    }
  }

  @override
  Future<DecodedAudio> decode(AudioByteSource source) async {
    final metadata = await readMetadata(source); // сначала — все заголовки
    await _requireBackend(forEncoding: false);
    final builder = BytesBuilder(copy: false);
    await for (final chunk in backend.decode(
      source.bytes,
      sampleRate: metadata.sampleRate,
      channels: metadata.channels,
      sourcePath: source.isFile ? source.path : null,
    )) {
      builder.add(chunk);
    }
    final pcm = AudioBuffer.fromPcmBytes(
      builder.takeBytes(),
      sampleRate: metadata.sampleRate,
      channels: metadata.channels,
      bitDepth: 32,
      isFloat: true,
    );
    if (pcm.isEmpty) throw const CorruptedAudioException('MP3: декодер не вернул ни одного сэмпла');
    return DecodedAudio(metadata: metadata.copyWith(duration: pcm.duration), pcm: pcm);
  }

  @override
  Stream<Uint8List> encode(AudioBuffer pcm, ExportSettings settings, {AudioFileMetadata? metadata}) async* {
    await _requireBackend(forEncoding: true);
    // MPEG-2/2.5 (частоты ниже 32 кГц) допускают битрейт не выше 160 кбит/с.
    final bitrate = pcm.sampleRate < 32000 ? math.min(settings.bitrate, 160) : settings.bitrate;
    yield Id3v2Writer.build({
      if (metadata != null) 'TIT2': metadata.title,
      if (metadata?.artist != null) 'TPE1': metadata!.artist!,
      if (metadata?.album != null) 'TALB': metadata!.album!,
      'TSSE': 'audio_editor (Dart) + ${backend.name.split(' ').first}',
    });
    yield* backend.encode(
      _pcmChunks(pcm),
      sampleRate: pcm.sampleRate,
      channels: pcm.channels,
      bitrateKbps: bitrate,
    );
  }

  Stream<Uint8List> _pcmChunks(AudioBuffer pcm) async* {
    const chunk = 32768;
    for (var start = 0; start < pcm.frameCount; start += chunk) {
      yield pcm.toFloat32Bytes(startFrame: start, endFrame: math.min(pcm.frameCount, start + chunk));
    }
  }

  Future<void> _requireBackend({required bool forEncoding}) async {
    final problem = await backend.checkAvailability(forEncoding: forEncoding);
    if (problem != null) {
      throw CodecUnavailableException('MP3 ${forEncoding ? 'кодирование' : 'декодирование'} недоступно: $problem');
    }
  }

  AudioFileMetadata _toMetadata(Mp3StreamInfo info, AudioByteSource source) {
    final frame = info.firstFrame;
    final id3 = info.id3v2;
    final v1 = info.id3v1;
    String? pick(String? a, String? b) => (a != null && a.isNotEmpty) ? a : ((b != null && b.isNotEmpty) ? b : null);
    return AudioFileMetadata(
      title: pick(id3?.title, v1?.title) ?? fileStem(source.path),
      format: formatId,
      duration: info.duration,
      sampleRate: frame.sampleRate,
      channels: frame.channels,
      bitrate: info.averageBitrateKbps,
      artist: pick(id3?.artist, v1?.artist),
      album: pick(id3?.album, v1?.album),
      tags: {...?id3?.frames, ...?v1?.toMap()},
      technical: {
        'Поток': '${frame.versionLabel} Layer ${frame.layerLabel}',
        'Каналы': frame.channelModeLabel,
        'Битрейт': info.isVbr
            ? 'переменный (VBR), в среднем ${info.averageBitrateKbps} кбит/с'
            : 'постоянный (CBR), ${frame.bitrateKbps} кбит/с',
        'MPEG-кадров': '${info.frameCount}',
        'Сэмплов на кадр': '${frame.samplesPerFrame}',
        'Заголовок VBR': info.vbrHeader ?? 'нет',
        if (info.encoder != null) 'Кодировщик': info.encoder!,
        if (info.encoderDelay > 0 || info.encoderPadding > 0)
          'Задержка/добивка кодера': '${info.encoderDelay} / ${info.encoderPadding} сэмплов',
        'ID3v2': id3 == null ? 'нет' : 'v2.${id3.version}, ${id3.size} байт${id3.hasPicture ? ', с обложкой' : ''}',
        'ID3v1': v1 == null ? 'нет' : 'есть',
        if (info.junkBytes > 0) 'Пропущено посторонних байт': '${info.junkBytes}',
      },
    );
  }
}
