import 'dart:typed_data';

enum MpegVersion { mpeg1, mpeg2, mpeg25 }

/// Четырёхбайтовый заголовок кадра MPEG Audio (Layer I/II/III).
class Mp3FrameHeader {
  const Mp3FrameHeader({
    required this.version,
    required this.layer,
    required this.hasCrc,
    required this.bitrateKbps,
    required this.sampleRate,
    required this.padding,
    required this.channelMode,
    required this.frameLength,
    required this.samplesPerFrame,
  });

  final MpegVersion version;

  /// 1, 2 или 3.
  final int layer;
  final bool hasCrc;
  final int bitrateKbps;
  final int sampleRate;
  final bool padding;

  /// 0 — стерео, 1 — joint stereo, 2 — два канала, 3 — моно.
  final int channelMode;

  /// Полная длина кадра в байтах вместе с заголовком.
  final int frameLength;
  final int samplesPerFrame;

  int get channels => channelMode == 3 ? 1 : 2;

  String get versionLabel => switch (version) {
        MpegVersion.mpeg1 => 'MPEG-1',
        MpegVersion.mpeg2 => 'MPEG-2',
        MpegVersion.mpeg25 => 'MPEG-2.5',
      };

  String get layerLabel => const ['', 'I', 'II', 'III'][layer];

  String get channelModeLabel => const ['стерео', 'joint stereo', 'два канала', 'моно'][channelMode];

  /// Размер side info Layer III — после него может стоять тег Xing/Info.
  int get sideInfoSize => version == MpegVersion.mpeg1 ? (channels == 1 ? 17 : 32) : (channels == 1 ? 9 : 17);

  /// Кадры одного потока совпадают по версии, слою и частоте —
  /// проверка защищает от ложной синхронизации на случайных байтах.
  bool isCompatibleWith(Mp3FrameHeader other) =>
      other.version == version && other.layer == layer && other.sampleRate == sampleRate;

  static const _bitratesV1 = [
    [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448],
    [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],
    [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
  ];
  static const _bitratesV2 = [
    [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],
    [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
    [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
  ];
  static const _sampleRates = {
    MpegVersion.mpeg1: [44100, 48000, 32000],
    MpegVersion.mpeg2: [22050, 24000, 16000],
    MpegVersion.mpeg25: [11025, 12000, 8000],
  };

  /// Разбирает заголовок по смещению [offset]; `null`, если это не заголовок
  /// кадра (или битрейт «free format», который не поддерживается).
  static Mp3FrameHeader? parse(Uint8List bytes, [int offset = 0]) {
    if (bytes.length < offset + 4) return null;
    final b1 = bytes[offset + 1], b2 = bytes[offset + 2], b3 = bytes[offset + 3];
    if (bytes[offset] != 0xFF || (b1 & 0xE0) != 0xE0) return null;
    final versionBits = (b1 >> 3) & 3;
    final layerBits = (b1 >> 1) & 3;
    final bitrateIndex = b2 >> 4;
    final sampleRateIndex = (b2 >> 2) & 3;
    if (versionBits == 1 || layerBits == 0 || bitrateIndex == 0 || bitrateIndex == 15) return null;
    if (sampleRateIndex == 3 || (b3 & 3) == 2) return null;

    final version = switch (versionBits) {
      3 => MpegVersion.mpeg1,
      2 => MpegVersion.mpeg2,
      _ => MpegVersion.mpeg25,
    };
    final layer = 4 - layerBits;
    final bitrate = (version == MpegVersion.mpeg1 ? _bitratesV1 : _bitratesV2)[layer - 1][bitrateIndex];
    final sampleRate = _sampleRates[version]![sampleRateIndex];
    final padding = (b2 >> 1) & 1;

    final int length, samples;
    if (layer == 1) {
      length = (12 * bitrate * 1000 ~/ sampleRate + padding) * 4;
      samples = 384;
    } else if (layer == 2) {
      length = 144 * bitrate * 1000 ~/ sampleRate + padding;
      samples = 1152;
    } else {
      final mpeg1 = version == MpegVersion.mpeg1;
      length = (mpeg1 ? 144 : 72) * bitrate * 1000 ~/ sampleRate + padding;
      samples = mpeg1 ? 1152 : 576;
    }

    return Mp3FrameHeader(
      version: version,
      layer: layer,
      hasCrc: (b1 & 1) == 0,
      bitrateKbps: bitrate,
      sampleRate: sampleRate,
      padding: padding == 1,
      channelMode: b3 >> 6,
      frameLength: length,
      samplesPerFrame: samples,
    );
  }
}
