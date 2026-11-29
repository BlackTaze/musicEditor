import 'dart:convert';
import 'dart:typed_data';

import '../../errors.dart';
import '../bit_reader.dart';
import '../bit_writer.dart';
import '../byte_stream_reader.dart';
import '../text_decoding.dart';

/// Блок STREAMINFO — обязательный первый блок метаданных FLAC.
class FlacStreamInfo {
  const FlacStreamInfo({
    required this.minBlockSize,
    required this.maxBlockSize,
    required this.minFrameSize,
    required this.maxFrameSize,
    required this.sampleRate,
    required this.channels,
    required this.bitsPerSample,
    required this.totalSamples,
    required this.md5,
  });

  factory FlacStreamInfo.parse(Uint8List block) {
    if (block.length < 34) {
      throw const CorruptedAudioException('FLAC: блок STREAMINFO короче 34 байт');
    }
    final r = BitReader(block);
    final info = FlacStreamInfo(
      minBlockSize: r.readBits(16),
      maxBlockSize: r.readBits(16),
      minFrameSize: r.readBits(24),
      maxFrameSize: r.readBits(24),
      sampleRate: r.readBits(20),
      channels: r.readBits(3) + 1,
      bitsPerSample: r.readBits(5) + 1,
      totalSamples: (r.readBits(4) << 32) | r.readBits(32),
      md5: Uint8List.fromList(block.sublist(18, 34)),
    );
    if (info.sampleRate == 0) {
      throw const CorruptedAudioException('FLAC: нулевая частота дискретизации');
    }
    return info;
  }

  final int minBlockSize;
  final int maxBlockSize;
  final int minFrameSize;
  final int maxFrameSize;
  final int sampleRate;
  final int channels;
  final int bitsPerSample;

  /// 0 — неизвестно.
  final int totalSamples;
  final Uint8List md5;

  Duration get duration => Duration(microseconds: (totalSamples * 1000000 / sampleRate).round());

  String get md5Hex =>
      md5.every((b) => b == 0) ? 'не задан' : md5.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  Uint8List toBytes() {
    final w = BitWriter(34)
      ..writeBits(minBlockSize, 16)
      ..writeBits(maxBlockSize, 16)
      ..writeBits(minFrameSize, 24)
      ..writeBits(maxFrameSize, 24)
      ..writeBits(sampleRate, 20)
      ..writeBits(channels - 1, 3)
      ..writeBits(bitsPerSample - 1, 5)
      ..writeBits(totalSamples >> 32, 4)
      ..writeBits(totalSamples & 0xFFFFFFFF, 32)
      ..writeBytes(md5);
    return w.takeBytes();
  }
}

/// Все заголовки FLAC-файла: STREAMINFO, Vorbis comments и перечень блоков.
class FlacHeader {
  const FlacHeader({
    required this.streamInfo,
    required this.comments,
    required this.blockNames,
    this.vendor,
    this.hasPicture = false,
  });

  final FlacStreamInfo streamInfo;
  final Map<String, String> comments;
  final List<String> blockNames;
  final String? vendor;
  final bool hasPicture;
}

/// Чтение сигнатуры `fLaC` и всех блоков метаданных из потока.
class FlacMetadataReader {
  static const _blockNames = {
    0: 'STREAMINFO',
    1: 'PADDING',
    2: 'APPLICATION',
    3: 'SEEKTABLE',
    4: 'VORBIS_COMMENT',
    5: 'CUESHEET',
    6: 'PICTURE',
  };

  static Future<FlacHeader> read(ByteStreamReader reader) async {
    // Некоторые программы дописывают ID3v2 перед потоком FLAC.
    if (await reader.ensure(10) && _startsWith(reader.peek(3), 'ID3')) {
      final h = reader.peek(10);
      final size = (h[6] << 21) | (h[7] << 14) | (h[8] << 7) | h[9];
      await reader.skip(10 + size + ((h[5] & 0x10) != 0 ? 10 : 0));
    }
    final magic = await reader.readUpTo(4);
    if (!_startsWith(magic, 'fLaC')) {
      throw const CorruptedAudioException('Нет сигнатуры «fLaC» — это не FLAC-файл');
    }

    FlacStreamInfo? info;
    String? vendor;
    final comments = <String, String>{};
    final names = <String>[];
    var hasPicture = false;
    var last = false;
    while (!last) {
      final header = await reader.read(4);
      last = (header[0] & 0x80) != 0;
      final type = header[0] & 0x7F;
      final length = (header[1] << 16) | (header[2] << 8) | header[3];
      if (type == 127) throw const CorruptedAudioException('FLAC: недопустимый тип блока метаданных');
      names.add(_blockNames[type] ?? 'RESERVED($type)');
      switch (type) {
        case 0:
          info = FlacStreamInfo.parse(await reader.read(length));
        case 4:
          vendor = _parseVorbisComment(await reader.read(length), comments);
        case 6:
          hasPicture = true;
          await reader.skip(length);
        default:
          await reader.skip(length);
      }
    }
    if (info == null) throw const CorruptedAudioException('FLAC: отсутствует блок STREAMINFO');
    return FlacHeader(
      streamInfo: info,
      comments: comments,
      blockNames: names,
      vendor: vendor,
      hasPicture: hasPicture,
    );
  }

  /// Vorbis comments: длины little-endian, строки `КЛЮЧ=значение` в UTF-8.
  static String? _parseVorbisComment(Uint8List block, Map<String, String> into) {
    final data = ByteData.sublistView(block);
    try {
      var p = 0;
      final vendorLength = data.getUint32(p, Endian.little);
      p += 4;
      final vendor = decodeUtf8OrSingleByte(block.sublist(p, p + vendorLength));
      p += vendorLength;
      final count = data.getUint32(p, Endian.little);
      p += 4;
      for (var i = 0; i < count; i++) {
        final length = data.getUint32(p, Endian.little);
        p += 4;
        final entry = decodeUtf8OrSingleByte(block.sublist(p, p + length));
        p += length;
        final eq = entry.indexOf('=');
        if (eq <= 0) continue;
        final key = entry.substring(0, eq).toUpperCase();
        final value = entry.substring(eq + 1).trim();
        if (value.isEmpty) continue;
        into[key] = into.containsKey(key) ? '${into[key]}; $value' : value;
      }
      return vendor;
    } on RangeError {
      return null; // повреждённый блок комментариев не мешает воспроизведению
    }
  }

  /// Блок VORBIS_COMMENT для записи.
  static Uint8List buildVorbisComment(String vendor, Map<String, String> tags) {
    final b = BytesBuilder();
    void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
    final vendorBytes = utf8.encode(vendor);
    u32(vendorBytes.length);
    b.add(vendorBytes);
    final entries = [
      for (final e in tags.entries)
        if (e.value.trim().isNotEmpty) utf8.encode('${e.key.toUpperCase()}=${e.value.trim()}'),
    ];
    u32(entries.length);
    for (final e in entries) {
      u32(e.length);
      b.add(e);
    }
    return b.takeBytes();
  }

  static bool _startsWith(Uint8List data, String ascii) {
    if (data.length < ascii.length) return false;
    for (var i = 0; i < ascii.length; i++) {
      if (data[i] != ascii.codeUnitAt(i)) return false;
    }
    return true;
  }
}
