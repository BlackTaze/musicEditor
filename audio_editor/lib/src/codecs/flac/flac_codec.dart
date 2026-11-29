import 'dart:typed_data';

import '../../audio/audio_buffer.dart';
import '../../audio/decoded_audio.dart';
import '../../domain/audio_file_metadata.dart';
import '../../errors.dart';
import '../../io/audio_byte_source.dart';
import '../../io/export_settings.dart';
import '../../util/paths.dart';
import '../audio_codec.dart';
import '../bit_reader.dart';
import '../byte_stream_reader.dart';
import 'flac_encoder.dart';
import 'flac_frame_decoder.dart';
import 'flac_metadata.dart';

/// FLAC — полностью на Dart: чтение заголовков, декодирование и кодирование.
class FlacCodec extends AudioCodec {
  FlacCodec({FlacEncoder? encoder}) : _encoder = encoder ?? FlacEncoder();

  final FlacEncoder _encoder;

  @override
  String get formatId => 'flac';

  @override
  String get displayName => 'FLAC (сжатие без потерь)';

  @override
  List<String> get extensions => const ['flac', 'fla'];

  @override
  List<int> get supportedBitDepths => const [16, 24];

  @override
  bool sniff(Uint8List head) =>
      head.length >= 4 && head[0] == 0x66 && head[1] == 0x4C && head[2] == 0x61 && head[3] == 0x43;

  @override
  int conformChannels(int channels) => channels.clamp(1, 8);

  @override
  int conformSampleRate(int sampleRate) => sampleRate.clamp(1, 655350);

  @override
  Future<AudioFileMetadata> readMetadata(AudioByteSource source) async {
    final reader = ByteStreamReader(source.bytes);
    try {
      return _metadata(await FlacMetadataReader.read(reader), source);
    } finally {
      await reader.cancel();
    }
  }

  @override
  Future<DecodedAudio> decode(AudioByteSource source) async {
    final reader = ByteStreamReader(source.bytes);
    try {
      // 1. Все заголовки (блоки метаданных) — до аудиоданных.
      final header = await FlacMetadataReader.read(reader);
      final info = header.streamInfo;
      final decoder = FlacFrameDecoder(info);
      final collector = _PcmCollector(info.channels);
      final window = info.maxFrameSize > 0 ? info.maxFrameSize + 64 : 1 << 16;
      var want = window;
      var damagedFrames = 0;

      // 2. Кадры читаются из потока по мере поступления.
      while (await reader.ensure(1)) {
        await reader.ensure(want);
        try {
          final frame = decoder.decode(reader.buffered);
          if (frame.channels.length != info.channels) {
            throw const CorruptedAudioException('FLAC: число каналов в кадре не совпадает с STREAMINFO');
          }
          collector.add(frame);
          reader.consume(frame.length);
          want = window;
        } on BitReaderUnderflow {
          if (reader.isExhausted) break; // обрезанный последний кадр
          want = reader.available * 2;
        } on CorruptedAudioException {
          if (!_resync(reader)) break;
          damagedFrames++;
        }
      }
      if (collector.frames == 0) {
        throw const CorruptedAudioException('FLAC: не удалось декодировать ни одного кадра');
      }
      final pcm = collector.build(info.sampleRate);
      var metadata = _metadata(header, source, duration: pcm.duration);
      if (damagedFrames > 0) {
        metadata = metadata.copyWith(
          technical: {...metadata.technical, 'Пропущено повреждённых участков': '$damagedFrames'},
        );
      }
      return DecodedAudio(metadata: metadata, pcm: pcm);
    } finally {
      await reader.cancel();
    }
  }

  /// Пропускает байт и ищет следующий синхрокод кадра `0xFFF8/0xFFF9`
  /// в уже прочитанных данных.
  bool _resync(ByteStreamReader reader) {
    final data = reader.buffered;
    for (var i = 1; i + 1 < data.length; i++) {
      if (data[i] == 0xFF && (data[i + 1] & 0xFE) == 0xF8) {
        reader.consume(i);
        return true;
      }
    }
    if (reader.isExhausted) return false;
    reader.consume(data.length > 1 ? data.length - 1 : data.length);
    return true;
  }

  @override
  Stream<Uint8List> encode(AudioBuffer pcm, ExportSettings settings, {AudioFileMetadata? metadata}) {
    final bits = supportedBitDepths.contains(settings.bitDepth) ? settings.bitDepth : 16;
    return _encoder.encode(pcm, bitsPerSample: bits, tags: {
      if (metadata != null) 'TITLE': metadata.title,
      if (metadata?.artist != null) 'ARTIST': metadata!.artist!,
      if (metadata?.album != null) 'ALBUM': metadata!.album!,
      'ENCODER': 'audio_editor (Dart)',
    });
  }

  AudioFileMetadata _metadata(FlacHeader header, AudioByteSource source, {Duration? duration}) {
    final info = header.streamInfo;
    final length = duration ?? info.duration;
    final seconds = length.inMicroseconds / 1e6;
    final size = source.length;
    return AudioFileMetadata(
      title: header.comments['TITLE'] ?? fileStem(source.path),
      format: formatId,
      duration: length,
      sampleRate: info.sampleRate,
      channels: info.channels,
      bitDepth: info.bitsPerSample,
      bitrate: size != null && seconds > 0 ? (size * 8 / seconds / 1000).round() : null,
      artist: header.comments['ARTIST'],
      album: header.comments['ALBUM'],
      tags: header.comments,
      technical: {
        'Блоки метаданных': header.blockNames.join(', '),
        'Кодировщик': header.vendor ?? '—',
        'Размер блока': info.minBlockSize == info.maxBlockSize
            ? '${info.maxBlockSize}'
            : '${info.minBlockSize}…${info.maxBlockSize}',
        'Всего сэмплов': info.totalSamples == 0 ? 'не указано' : '${info.totalSamples}',
        'MD5 аудиоданных': info.md5Hex,
        'Обложка': header.hasPicture ? 'есть' : 'нет',
      },
    );
  }
}

/// Накопление декодированных кадров с переводом в float.
class _PcmCollector {
  _PcmCollector(this.channels);

  final int channels;
  final List<List<Float32List>> _chunks = [];
  int frames = 0;

  void add(FlacFrame frame) {
    final scale = 1.0 / (1 << (frame.bitsPerSample - 1));
    _chunks.add([
      for (final channel in frame.channels) Float32List(frame.blockSize)..setAll(0, channel.map((v) => v * scale)),
    ]);
    frames += frame.blockSize;
  }

  AudioBuffer build(int sampleRate) {
    final data = List.generate(channels, (_) => Float32List(frames));
    var offset = 0;
    for (final chunk in _chunks) {
      final length = chunk.first.length;
      for (var c = 0; c < channels; c++) {
        data[c].setRange(offset, offset + length, chunk[c]);
      }
      offset += length;
    }
    return AudioBuffer(sampleRate: sampleRate, channelData: data);
  }
}
