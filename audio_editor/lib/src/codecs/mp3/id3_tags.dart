import 'dart:convert';
import 'dart:typed_data';

import '../../errors.dart';
import '../text_decoding.dart';

bool isId3v2Header(Uint8List bytes) => bytes.length >= 3 && bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33;

int _syncsafe(Uint8List b, int o) =>
    ((b[o] & 0x7F) << 21) | ((b[o + 1] & 0x7F) << 14) | ((b[o + 2] & 0x7F) << 7) | (b[o + 3] & 0x7F);

int _be32(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

/// Тег ID3v2 (версии 2.2, 2.3, 2.4) в начале MP3-файла.
class Id3v2Tag {
  const Id3v2Tag({
    required this.version,
    required this.size,
    required this.frames,
    this.hasPicture = false,
  });

  /// Полный размер тега (вместе с заголовком и футером) по 10-байтовому заголовку.
  static int totalSize(Uint8List header) {
    final footer = header[3] == 4 && (header[5] & 0x10) != 0;
    return 10 + _syncsafe(header, 6) + (footer ? 10 : 0);
  }

  /// Разбор тега целиком (заголовок + тело).
  factory Id3v2Tag.parse(Uint8List data) {
    if (data.length < 10 || !isId3v2Header(data)) {
      throw const CorruptedAudioException('Неверный заголовок ID3v2');
    }
    final major = data[3];
    final flags = data[5];
    final size = _syncsafe(data, 6);
    var body = Uint8List.sublistView(data, 10, (10 + size).clamp(10, data.length));
    if ((flags & 0x80) != 0 && major < 4) body = _removeUnsync(body);

    var pos = 0;
    if ((flags & 0x40) != 0 && body.length >= 4) {
      pos = major == 3 ? 4 + _be32(body, 0) : _syncsafe(body, 0);
    }

    final frames = <String, String>{};
    var picture = false;
    final idLength = major == 2 ? 3 : 4;
    final headerLength = major == 2 ? 6 : 10;
    final validId = RegExp(r'^[A-Z0-9]+$');
    while (pos + headerLength <= body.length) {
      final id = String.fromCharCodes(body, pos, pos + idLength);
      if (!validId.hasMatch(id)) break; // началось заполнение нулями
      final int frameSize;
      if (major == 2) {
        frameSize = (body[pos + 3] << 16) | (body[pos + 4] << 8) | body[pos + 5];
      } else if (major == 3) {
        frameSize = _be32(body, pos + 4);
      } else {
        frameSize = _syncsafe(body, pos + 4);
      }
      final frameFlags = major >= 3 ? (body[pos + 8] << 8) | body[pos + 9] : 0;
      pos += headerLength;
      if (frameSize <= 0 || pos + frameSize > body.length) break;
      var content = Uint8List.sublistView(body, pos, pos + frameSize);
      pos += frameSize;

      // Сжатые и зашифрованные кадры пропускаем.
      if (major == 3 && (frameFlags & 0x00C0) != 0) continue;
      if (major == 4) {
        if ((frameFlags & 0x000C) != 0) continue;
        if ((frameFlags & 0x0001) != 0) {
          if (content.length < 4) continue;
          content = Uint8List.sublistView(content, 4);
        }
        if ((frameFlags & 0x0002) != 0) content = _removeUnsync(content);
      }

      if (id == 'APIC' || id == 'PIC') {
        picture = true;
      } else if (id == 'COMM' || id == 'COM') {
        final text = _decodeComment(content);
        if (text.isNotEmpty) frames['COMM'] = text;
      } else if (id.startsWith('T') && id != 'TXXX' && id != 'TXX') {
        final text = decodeId3Text(content);
        if (text.isNotEmpty) frames[id] = text;
      }
    }
    return Id3v2Tag(version: major, size: data.length, frames: frames, hasPicture: picture);
  }

  final int version;
  final int size;

  /// Текстовые кадры: идентификатор → значение.
  final Map<String, String> frames;
  final bool hasPicture;

  String? get title => frames['TIT2'] ?? frames['TT2'];
  String? get artist => frames['TPE1'] ?? frames['TP1'];
  String? get album => frames['TALB'] ?? frames['TAL'];

  static Uint8List _removeUnsync(Uint8List data) {
    final out = BytesBuilder();
    for (var i = 0; i < data.length; i++) {
      out.addByte(data[i]);
      if (data[i] == 0xFF && i + 1 < data.length && data[i + 1] == 0x00) i++;
    }
    return out.takeBytes();
  }

  static String _decodeComment(Uint8List content) {
    if (content.length < 5) return '';
    final encoding = content[0];
    final payload = Uint8List.sublistView(content, 4); // кодировка + язык (3 байта)
    final parts = _splitTerminated(payload, encoding);
    final text = parts.length > 1 ? parts.sublist(1).join(' ') : parts.join(' ');
    return text.trim();
  }
}

/// Текст кадра ID3v2: первый байт — кодировка (0 Latin-1, 1 UTF-16 с BOM,
/// 2 UTF-16BE, 3 UTF-8); в v2.4 значений может быть несколько.
String decodeId3Text(Uint8List content) {
  if (content.isEmpty) return '';
  final parts = _splitTerminated(Uint8List.sublistView(content, 1), content[0]);
  return parts.map((s) => s.trim()).where((s) => s.isNotEmpty).join(' / ');
}

List<String> _splitTerminated(Uint8List data, int encoding) {
  final parts = <String>[];
  if (encoding == 1 || encoding == 2) {
    var start = 0;
    for (var i = 0; i + 1 < data.length; i += 2) {
      if (data[i] == 0 && data[i + 1] == 0) {
        parts.add(decodeUtf16(data.sublist(start, i), bigEndian: encoding == 2));
        start = i + 2;
      }
    }
    if (start < data.length) parts.add(decodeUtf16(data.sublist(start), bigEndian: encoding == 2));
  } else {
    var start = 0;
    for (var i = 0; i <= data.length; i++) {
      if (i == data.length || data[i] == 0) {
        if (i > start) {
          final bytes = data.sublist(start, i);
          parts.add(encoding == 3 ? utf8.decode(bytes, allowMalformed: true) : decodeSingleByteText(bytes));
        }
        start = i + 1;
      }
    }
  }
  return parts;
}

/// Тег ID3v1 — последние 128 байт файла, начинаются с «TAG».
class Id3v1Tag {
  const Id3v1Tag({
    required this.title,
    required this.artist,
    required this.album,
    required this.year,
    required this.comment,
  });

  static Id3v1Tag? parse(Uint8List b) {
    if (b.length < 128 || b[0] != 0x54 || b[1] != 0x41 || b[2] != 0x47) return null;
    String field(int start, int length) {
      var end = start + length;
      while (end > start && (b[end - 1] == 0 || b[end - 1] == 0x20)) {
        end--;
      }
      final zero = b.sublist(start, end).indexOf(0);
      return decodeSingleByteText(b.sublist(start, zero < 0 ? end : start + zero)).trim();
    }

    return Id3v1Tag(
      title: field(3, 30),
      artist: field(33, 30),
      album: field(63, 30),
      year: field(93, 4),
      comment: field(97, 28),
    );
  }

  final String title;
  final String artist;
  final String album;
  final String year;
  final String comment;

  Map<String, String> toMap() => {
        if (title.isNotEmpty) 'ID3v1 название': title,
        if (artist.isNotEmpty) 'ID3v1 исполнитель': artist,
        if (album.isNotEmpty) 'ID3v1 альбом': album,
        if (year.isNotEmpty) 'ID3v1 год': year,
        if (comment.isNotEmpty) 'ID3v1 комментарий': comment,
      };
}

/// Запись тега ID3v2.3 с текстовыми кадрами.
class Id3v2Writer {
  static Uint8List build(Map<String, String> textFrames, {int padding = 128}) {
    final body = BytesBuilder();
    for (final entry in textFrames.entries) {
      final value = entry.value.trim();
      if (value.isEmpty) continue;
      final data = BytesBuilder();
      if (value.codeUnits.every((c) => c < 0x80)) {
        data
          ..addByte(0)
          ..add(value.codeUnits);
      } else {
        data
          ..addByte(1)
          ..add(const [0xFF, 0xFE]);
        for (final unit in value.codeUnits) {
          data.add([unit & 0xFF, unit >> 8]);
        }
      }
      final bytes = data.takeBytes();
      final n = bytes.length;
      body
        ..add(ascii.encode(entry.key))
        ..add([(n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF, 0, 0])
        ..add(bytes);
    }
    body.add(Uint8List(padding));
    final content = body.takeBytes();
    final s = content.length;
    return Uint8List.fromList([
      0x49, 0x44, 0x33, 3, 0, 0, // «ID3», версия 2.3.0, без флагов
      (s >> 21) & 0x7F, (s >> 14) & 0x7F, (s >> 7) & 0x7F, s & 0x7F,
      ...content,
    ]);
  }
}
