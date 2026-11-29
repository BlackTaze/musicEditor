import 'dart:typed_data';

import '../../errors.dart';
import '../byte_stream_reader.dart';
import 'id3_tags.dart';
import 'mp3_frame_header.dart';

/// Сведения, собранные по всем заголовкам MP3-потока.
class Mp3StreamInfo {
  Mp3StreamInfo({
    required this.firstFrame,
    required this.frameCount,
    required this.totalSamples,
    required this.audioBytes,
    required this.bitrates,
    this.id3v2,
    this.id3v1,
    this.vbrHeader,
    this.encoder,
    this.encoderDelay = 0,
    this.encoderPadding = 0,
    this.junkBytes = 0,
  });

  final Mp3FrameHeader firstFrame;
  final int frameCount;
  final int totalSamples;
  final int audioBytes;
  final Set<int> bitrates;
  final Id3v2Tag? id3v2;
  final Id3v1Tag? id3v1;

  /// `Xing`, `Info` или `VBRI`, если в первом кадре есть такой тег.
  final String? vbrHeader;
  final String? encoder;
  final int encoderDelay;
  final int encoderPadding;
  final int junkBytes;

  bool get isVbr => bitrates.length > 1 || vbrHeader == 'Xing' || vbrHeader == 'VBRI';

  /// Длительность без задержки и добивки кодера (gapless).
  Duration get duration {
    var samples = totalSamples - encoderDelay - encoderPadding;
    if (samples <= 0) samples = totalSamples;
    return Duration(microseconds: (samples * 1e6 / firstFrame.sampleRate).round());
  }

  int get averageBitrateKbps {
    final seconds = totalSamples / firstFrame.sampleRate;
    return seconds > 0 ? (audioBytes * 8 / seconds / 1000).round() : firstFrame.bitrateKbps;
  }
}

/// Последовательно читает ВСЕ заголовки MP3-потока: теги ID3v2/ID3v1/APE,
/// заголовок каждого MPEG-кадра (тело кадра пропускается) и тег Xing/LAME/VBRI.
class Mp3HeaderScanner {
  static const _maxJunk = 1 << 20;

  static Future<Mp3StreamInfo> scan(ByteStreamReader reader) async {
    Id3v2Tag? id3v2;
    Id3v1Tag? id3v1;
    while (await reader.ensure(10) && isId3v2Header(reader.peek(3))) {
      final tag = Id3v2Tag.parse(await reader.read(Id3v2Tag.totalSize(reader.peek(10))));
      id3v2 ??= tag;
    }

    var junk = 0;
    final first = await _findFrame(reader, null, (n) => junk += n);
    if (first == null) {
      throw const CorruptedAudioException('В файле не найдено ни одного MPEG-кадра — это не MP3');
    }

    var frames = 0, samples = 0, audioBytes = 0;
    final bitrates = <int>{};
    final firstBytes = await reader.readUpTo(first.frameLength);
    final vbr = _VbrHeader.parse(firstBytes, first);
    if (vbr == null || vbr.kind == 'VBRI') {
      // Кадр с тегом Xing/Info — служебный «тихий» кадр, в аудио не входит.
      frames++;
      samples += first.samplesPerFrame;
      audioBytes += firstBytes.length;
      bitrates.add(first.bitrateKbps);
    }

    while (await reader.ensure(4)) {
      final header = Mp3FrameHeader.parse(reader.peek(4));
      if (header != null && header.isCompatibleWith(first)) {
        final skipped = await reader.skipUpTo(header.frameLength);
        frames++;
        samples += header.samplesPerFrame;
        audioBytes += skipped;
        bitrates.add(header.bitrateKbps);
        continue;
      }
      if (await reader.ensure(3) && _ascii(reader.peek(3)) == 'TAG' && await reader.ensure(128)) {
        id3v1 = Id3v1Tag.parse(await reader.read(128));
        continue;
      }
      if (await reader.ensure(32) && _ascii(reader.peek(8)) == 'APETAGEX') {
        final ape = ByteData.sublistView(reader.peek(32));
        final size = ape.getUint32(12, Endian.little);
        final isHeader = (ape.getUint32(20, Endian.little) & (1 << 29)) != 0;
        await reader.skipUpTo(isHeader ? 32 + size : 32);
        continue;
      }
      reader.consume(1);
      junk++;
      final next = await _findFrame(reader, first, (n) => junk += n);
      if (next == null) break;
    }

    return Mp3StreamInfo(
      firstFrame: first,
      frameCount: frames,
      totalSamples: samples,
      audioBytes: audioBytes,
      bitrates: bitrates,
      id3v2: id3v2,
      id3v1: id3v1,
      vbrHeader: vbr?.kind,
      encoder: vbr?.encoder,
      encoderDelay: vbr?.delay ?? 0,
      encoderPadding: vbr?.padding ?? 0,
      junkBytes: junk,
    );
  }

  /// Ищет следующий заголовок кадра. Найденный заголовок подтверждается
  /// следующим за ним кадром, чтобы не синхронизироваться на мусоре.
  /// Останавливается на тегах «TAG»/«APETAGEX», не поглощая их.
  static Future<Mp3FrameHeader?> _findFrame(
    ByteStreamReader reader,
    Mp3FrameHeader? reference,
    void Function(int) onJunk,
  ) async {
    var skipped = 0;
    while (skipped < _maxJunk && await reader.ensure(4)) {
      final head = reader.peek(4);
      final header = Mp3FrameHeader.parse(head);
      if (header != null && (reference == null || header.isCompatibleWith(reference))) {
        if (!await reader.ensure(header.frameLength + 4)) return header; // конец файла
        final next = Mp3FrameHeader.parse(reader.peek(header.frameLength + 4), header.frameLength);
        if (next != null && next.isCompatibleWith(header)) return header;
      }
      if (reference != null && (_ascii(head.sublist(0, 3)) == 'TAG' || _ascii(head) == 'APET')) {
        return reference;
      }
      reader.consume(1);
      skipped++;
      onJunk(1);
    }
    return null;
  }

  static String _ascii(Uint8List bytes) => String.fromCharCodes(bytes);
}

/// Тег Xing/Info (+ расширение LAME) или VBRI из первого кадра.
class _VbrHeader {
  _VbrHeader(this.kind, {this.encoder, this.delay = 0, this.padding = 0});

  final String kind;
  final String? encoder;
  final int delay;
  final int padding;

  static _VbrHeader? parse(Uint8List frame, Mp3FrameHeader header) {
    final xing = 4 + (header.hasCrc ? 2 : 0) + header.sideInfoSize;
    if (frame.length >= xing + 8) {
      final tag = String.fromCharCodes(frame, xing, xing + 4);
      if (tag == 'Xing' || tag == 'Info') {
        final flags = _be32(frame, xing + 4);
        var p = xing + 8;
        if ((flags & 1) != 0) p += 4; // число кадров
        if ((flags & 2) != 0) p += 4; // число байт
        if ((flags & 4) != 0) p += 100; // таблица перемотки
        if ((flags & 8) != 0) p += 4; // качество
        String? encoder;
        var delay = 0, padding = 0;
        if (p + 24 <= frame.length) {
          final version = String.fromCharCodes(frame, p, p + 9).replaceAll('\x00', '').trim();
          if (version.isNotEmpty && RegExp(r'^[\x20-\x7E]+$').hasMatch(version)) {
            encoder = version;
            final d = p + 21;
            delay = (frame[d] << 4) | (frame[d + 1] >> 4);
            padding = ((frame[d + 1] & 0x0F) << 8) | frame[d + 2];
          }
        }
        return _VbrHeader(tag, encoder: encoder, delay: delay, padding: padding);
      }
    }
    if (frame.length >= 36 + 18 && String.fromCharCodes(frame, 36, 40) == 'VBRI') {
      return _VbrHeader('VBRI', encoder: 'Fraunhofer (VBRI)');
    }
    return null;
  }

  static int _be32(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
}
