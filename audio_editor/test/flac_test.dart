import 'dart:io';
import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Future<Uint8List> encodeFlac(AudioBuffer pcm, {int bits = 16, String title = 'Тест'}) =>
    collect(FlacCodec().encode(pcm, ExportSettings(format: 'flac', bitDepth: bits),
        metadata: AudioFileMetadata(
            title: title,
            format: 'flac',
            duration: pcm.duration,
            sampleRate: pcm.sampleRate,
            channels: pcm.channels,
            artist: 'Исполнитель')));

void expectLossless(AudioBuffer original, AudioBuffer decoded, int bits) {
  expect(decoded.frameCount, original.frameCount);
  expect(decoded.channels, original.channels);
  for (var c = 0; c < original.channels; c++) {
    expect(decoded.quantizeChannel(c, bits), original.quantizeChannel(c, bits), reason: 'канал $c');
  }
}

void main() {
  group('FLAC без внешних инструментов', () {
    test('16 бит стерео: кодирование и декодирование без потерь', () async {
      final pcm = sineBuffer(seconds: 1.3);
      final bytes = await encodeFlac(pcm);
      expect(bytes.length, lessThan(pcm.frameCount * 4 * 0.8), reason: 'файл должен сжиматься');
      final decoded = await FlacCodec().decode(AudioByteSource.memory(bytes, name: 'a.flac'));
      expectLossless(pcm, decoded.pcm, 16);
      expect(decoded.metadata.title, 'Тест');
      expect(decoded.metadata.artist, 'Исполнитель');
      expect(decoded.metadata.bitDepth, 16);
    });

    test('24 бит, моно, шум, неполный последний блок', () async {
      final pcm = noiseBuffer(frames: 10001, channels: 1, sampleRate: 48000);
      final decoded = await FlacCodec()
          .decode(AudioByteSource.memory(await encodeFlac(pcm, bits: 24), name: 'b.flac', chunkSize: 777));
      expectLossless(pcm, decoded.pcm, 24);
      expect(decoded.metadata.sampleRate, 48000);
    });

    test('тишина, нестандартная частота и 3 канала', () async {
      final pcm = AudioBuffer(sampleRate: 37800, channelData: [
        Float32List(5000),
        Float32List.fromList(sineBuffer(channels: 1, sampleRate: 37800).channelData[0].sublist(0, 5000)),
        Float32List(5000)..fillRange(0, 5000, -0.25),
      ]);
      final decoded = await FlacCodec().decode(AudioByteSource.memory(await encodeFlac(pcm), name: 'c.flac'));
      expectLossless(pcm, decoded.pcm, 16);
    });

    test('заголовки читаются без декодирования, MD5 совпадает с сэмплами', () async {
      final pcm = sineBuffer(seconds: 0.5);
      final bytes = await encodeFlac(pcm, title: 'Заголовок');
      final meta = await FlacCodec().readMetadata(AudioByteSource.memory(bytes, name: 'd.flac'));
      expect(meta.title, 'Заголовок');
      expect(meta.duration, pcm.duration);
      expect(meta.technical['Блоки метаданных'], 'STREAMINFO, VORBIS_COMMENT');
      final interleaved = pcm.toPcmBytes();
      expect(meta.technical['MD5 аудиоданных'], md5.convert(interleaved).toString());
    });

    test('повреждённый байт в середине — остальное декодируется', () async {
      final pcm = sineBuffer(seconds: 1);
      final bytes = await encodeFlac(pcm);
      bytes[bytes.length ~/ 2] ^= 0xFF;
      final decoded = await FlacCodec().decode(AudioByteSource.memory(bytes, name: 'e.flac'));
      expect(decoded.pcm.frameCount, lessThan(pcm.frameCount));
      expect(decoded.pcm.frameCount, greaterThan(pcm.frameCount ~/ 2));
      expect(decoded.metadata.technical['Пропущено повреждённых участков'], isNotNull);
    });

    test('не FLAC — понятная ошибка', () {
      expect(FlacCodec().decode(AudioByteSource.memory(Uint8List.fromList(List.filled(100, 7)))),
          throwsA(isA<CorruptedAudioException>()));
    });
  });

  group('FLAC: сверка с эталонным декодером/кодером ffmpeg', () {
    final ffmpeg = findFfmpeg();
    late Directory dir;
    setUp(() => dir = createTempDir());
    tearDown(() => dir.deleteSync(recursive: true));

    test('ffmpeg декодирует наш FLAC в те же сэмплы', () async {
      final pcm = noiseBuffer(frames: 30000);
      final file = File('${dir.path}/ours.flac')..writeAsBytesSync(await encodeFlac(pcm));
      final result =
          Process.runSync(ffmpeg!, ['-v', 'error', '-i', file.path, '-f', 's16le', '-'], stdoutEncoding: null);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout as List<int>, pcm.toPcmBytes());
    }, skip: ffmpeg == null ? 'ffmpeg не найден' : false);

    test('наш декодер читает FLAC от libFLAC-совместимого кодера ffmpeg (LPC)', () async {
      final pcm = sineBuffer(seconds: 2, frequency: 523);
      final wav = File('${dir.path}/src.wav')
        ..writeAsBytesSync(await collect(const WavCodec().encode(pcm, const ExportSettings(format: 'wav'))));
      for (final level in ['0', '5', '12']) {
        final flac = '${dir.path}/ffmpeg_$level.flac';
        final run = Process.runSync(ffmpeg!, ['-v', 'error', '-y', '-i', wav.path, '-compression_level', level, flac]);
        expect(run.exitCode, 0, reason: '${run.stderr}');
        final decoded = await FlacCodec().decode(AudioByteSource.file(flac));
        expectLossless(pcm, decoded.pcm, 16);
      }
    }, skip: ffmpeg == null ? 'ffmpeg не найден' : false);
  });
}
