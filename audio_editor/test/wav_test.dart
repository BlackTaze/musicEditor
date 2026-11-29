import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  for (final bits in [8, 16, 24]) {
    test('WAV $bits бит: запись и чтение', () async {
      final pcm = sineBuffer(seconds: 0.3, channels: bits == 8 ? 1 : 2);
      final bytes = await collect(const WavCodec().encode(pcm, ExportSettings(format: 'wav', bitDepth: bits),
          metadata: AudioFileMetadata(
              title: 'Волна', format: 'wav', duration: pcm.duration, sampleRate: 44100, channels: pcm.channels)));
      final decoded = await const WavCodec().decode(AudioByteSource.memory(bytes, name: 'x.wav'));
      expect(decoded.metadata.title, 'Волна');
      expect(decoded.metadata.bitDepth, bits);
      for (var c = 0; c < pcm.channels; c++) {
        expect(decoded.pcm.quantizeChannel(c, bits), pcm.quantizeChannel(c, bits));
      }
    });
  }

  test('WAV IEEE float и чанк LIST после data', () async {
    final samples = [0.25, -0.5, 0.75, -1.0];
    final data = ByteData(samples.length * 4);
    for (var i = 0; i < samples.length; i++) {
      data.setFloat32(i * 4, samples[i], Endian.little);
    }
    List<int> le32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];
    final info = [...'INFO'.codeUnits, ...'INAM'.codeUnits, ...le32(4), ...'abc'.codeUnits, 0];
    final bytes = Uint8List.fromList([
      ...'RIFF'.codeUnits,
      ...le32(4 + 24 + 8 + 16 + 8 + info.length),
      ...'WAVE'.codeUnits,
      ...'fmt '.codeUnits,
      ...le32(16),
      3,
      0,
      1,
      0,
      ...le32(8000),
      ...le32(32000),
      4,
      0,
      32,
      0,
      ...'data'.codeUnits,
      ...le32(16),
      ...data.buffer.asUint8List(),
      ...'LIST'.codeUnits,
      ...le32(info.length),
      ...info,
    ]);
    final decoded = await const WavCodec().decode(AudioByteSource.memory(bytes, name: 'f.wav'));
    expect(decoded.pcm.channelData[0], samples);
    expect(decoded.metadata.title, 'abc');
    expect(decoded.metadata.technical['Кодирование'], 'IEEE float');
  });
}
