import 'dart:convert';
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
import '../text_decoding.dart';

/// WAV (RIFF/WAVE, PCM и IEEE float).
///
/// Это пример расширения редактора новым форматом: класс реализует
/// [AudioCodec] и регистрируется в `CodecRegistry` — больше ничего менять
/// не нужно.
class WavCodec extends AudioCodec {
  const WavCodec();

  @override
  String get formatId => 'wav';

  @override
  String get displayName => 'WAV (PCM без сжатия)';

  @override
  List<String> get extensions => const ['wav', 'wave'];

  @override
  List<int> get supportedBitDepths => const [16, 24, 8];

  @override
  bool sniff(Uint8List head) => head.length >= 12 && _ascii(head, 0, 4) == 'RIFF' && _ascii(head, 8, 12) == 'WAVE';

  @override
  Future<AudioFileMetadata> readMetadata(AudioByteSource source) async {
    final reader = ByteStreamReader(source.bytes);
    try {
      final header = await _read(reader, loadData: false);
      return _metadata(header, source);
    } finally {
      await reader.cancel();
    }
  }

  @override
  Future<DecodedAudio> decode(AudioByteSource source) async {
    final reader = ByteStreamReader(source.bytes);
    try {
      final header = await _read(reader, loadData: true);
      final format = header.format!;
      final pcm = AudioBuffer.fromPcmBytes(
        header.data!,
        sampleRate: format.sampleRate,
        channels: format.channels,
        bitDepth: format.containerBits,
        isFloat: format.isFloat,
      );
      return DecodedAudio(metadata: _metadata(header, source).copyWith(duration: pcm.duration), pcm: pcm);
    } finally {
      await reader.cancel();
    }
  }

  /// Проходит все чанки RIFF. Данные `data` читаются, только если [loadData];
  /// чанки после `data` (например, LIST INFO) тоже разбираются.
  Future<_WavHeader> _read(ByteStreamReader reader, {required bool loadData}) async {
    final riff = await reader.readUpTo(12);
    if (!sniff(riff)) throw const CorruptedAudioException('Нет сигнатуры RIFF/WAVE — это не WAV-файл');
    final header = _WavHeader();
    while (await reader.ensure(8)) {
      final chunk = await reader.read(8);
      final id = _ascii(chunk, 0, 4);
      final size = ByteData.sublistView(chunk).getUint32(4, Endian.little);
      header.chunks.add(id.trim());
      switch (id) {
        case 'fmt ':
          header.format = _WavFormat.parse(await reader.read(size));
        case 'data':
          header.dataSize = size;
          if (loadData) {
            header.data = size == 0xFFFFFFFF ? await reader.readToEnd() : await reader.readUpTo(size);
          } else {
            await reader.skipUpTo(size);
          }
        case 'LIST':
          final body = await reader.readUpTo(size);
          if (body.length >= 4 && _ascii(body, 0, 4) == 'INFO') header.info.addAll(_parseInfo(body));
        default:
          await reader.skipUpTo(size);
      }
      if (size.isOdd) await reader.skipUpTo(1);
    }
    final format = header.format;
    if (format == null) throw const CorruptedAudioException('WAV: нет чанка fmt');
    if (header.dataSize == null) throw const CorruptedAudioException('WAV: нет чанка data');
    if (!format.isPcm && !format.isFloat) {
      throw UnsupportedFormatException('WAV: кодирование 0x${format.effectiveTag.toRadixString(16)} '
          'не поддерживается (только PCM и IEEE float)');
    }
    return header;
  }

  AudioFileMetadata _metadata(_WavHeader header, AudioByteSource source) {
    final format = header.format!;
    final frames = format.blockAlign == 0 ? 0 : header.dataSize! ~/ format.blockAlign;
    return AudioFileMetadata(
      title: header.info['INAM'] ?? fileStem(source.path),
      format: formatId,
      duration: Duration(microseconds: (frames * 1e6 / format.sampleRate).round()),
      sampleRate: format.sampleRate,
      channels: format.channels,
      bitDepth: format.bitsPerSample,
      bitrate: (format.sampleRate * format.blockAlign * 8 / 1000).round(),
      artist: header.info['IART'],
      album: header.info['IPRD'],
      tags: header.info,
      technical: {
        'Кодирование': format.isFloat ? 'IEEE float' : 'PCM (целые)',
        'Чанки RIFF': header.chunks.join(', '),
        'Размер блока': '${format.blockAlign} байт',
      },
    );
  }

  static Map<String, String> _parseInfo(Uint8List body) {
    final result = <String, String>{};
    final view = ByteData.sublistView(body);
    var p = 4;
    while (p + 8 <= body.length) {
      final id = _ascii(body, p, p + 4);
      final size = view.getUint32(p + 4, Endian.little);
      p += 8;
      if (p + size > body.length) break;
      var end = p + size;
      while (end > p && body[end - 1] == 0) {
        end--;
      }
      final value = decodeUtf8OrSingleByte(body.sublist(p, end)).trim();
      if (value.isNotEmpty) result[id] = value;
      p += size + (size & 1);
    }
    return result;
  }

  @override
  Stream<Uint8List> encode(AudioBuffer pcm, ExportSettings settings, {AudioFileMetadata? metadata}) async* {
    final bits = supportedBitDepths.contains(settings.bitDepth) ? settings.bitDepth : 16;
    final bytesPerSample = bits ~/ 8;
    final blockAlign = pcm.channels * bytesPerSample;
    final dataSize = pcm.frameCount * blockAlign;

    final info = BytesBuilder();
    void infoEntry(String id, String? value) {
      if (value == null || value.trim().isEmpty) return;
      final text = [...utf8.encode(value.trim()), 0];
      if (text.length.isOdd) text.add(0);
      info
        ..add(ascii.encode(id))
        ..add(_le32(text.length))
        ..add(text);
    }

    infoEntry('INAM', metadata?.title);
    infoEntry('IART', metadata?.artist);
    infoEntry('IPRD', metadata?.album);
    infoEntry('ISFT', 'audio_editor (Dart)');
    final infoBytes = info.takeBytes();

    final header = BytesBuilder()
      ..add(ascii.encode('RIFF'))
      ..add(_le32(4 + (8 + 16) + (8 + 4 + infoBytes.length) + (8 + dataSize + (dataSize & 1))))
      ..add(ascii.encode('WAVE'))
      ..add(ascii.encode('fmt '))
      ..add(_le32(16))
      ..add(_le16(1)) // PCM
      ..add(_le16(pcm.channels))
      ..add(_le32(pcm.sampleRate))
      ..add(_le32(pcm.sampleRate * blockAlign))
      ..add(_le16(blockAlign))
      ..add(_le16(bits))
      ..add(ascii.encode('LIST'))
      ..add(_le32(4 + infoBytes.length))
      ..add(ascii.encode('INFO'))
      ..add(infoBytes)
      ..add(ascii.encode('data'))
      ..add(_le32(dataSize));
    yield header.takeBytes();

    const chunk = 32768;
    for (var start = 0; start < pcm.frameCount; start += chunk) {
      yield pcm.toPcmBytes(
        bitDepth: bits,
        startFrame: start,
        endFrame: math.min(pcm.frameCount, start + chunk),
      );
    }
    if (dataSize.isOdd) yield Uint8List(1);
  }

  static List<int> _le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

  static List<int> _le32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];

  static String _ascii(Uint8List bytes, int start, int end) => String.fromCharCodes(bytes, start, end);
}

class _WavHeader {
  _WavFormat? format;
  int? dataSize;
  Uint8List? data;
  final Map<String, String> info = {};
  final List<String> chunks = [];
}

class _WavFormat {
  _WavFormat(this.formatTag, this.channels, this.sampleRate, this.blockAlign, this.bitsPerSample, this.subFormat);

  factory _WavFormat.parse(Uint8List b) {
    if (b.length < 16) throw const CorruptedAudioException('WAV: слишком короткий чанк fmt');
    final v = ByteData.sublistView(b);
    final tag = v.getUint16(0, Endian.little);
    final format = _WavFormat(
      tag,
      v.getUint16(2, Endian.little),
      v.getUint32(4, Endian.little),
      v.getUint16(12, Endian.little),
      v.getUint16(14, Endian.little),
      tag == 0xFFFE && b.length >= 26 ? v.getUint16(24, Endian.little) : tag,
    );
    if (format.channels == 0 || format.sampleRate == 0 || format.blockAlign == 0) {
      throw const CorruptedAudioException('WAV: неверные параметры в чанке fmt');
    }
    return format;
  }

  final int formatTag;
  final int channels;
  final int sampleRate;
  final int blockAlign;
  final int bitsPerSample;
  final int subFormat;

  int get effectiveTag => formatTag == 0xFFFE ? subFormat : formatTag;
  bool get isPcm => effectiveTag == 1;
  bool get isFloat => effectiveTag == 3;
  int get containerBits => blockAlign ~/ channels * 8;
}
