import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'operations_test.dart' show toneAmplitude;

/// Кадр MPEG-1 Layer III 128 кбит/с, 44.1 кГц, joint stereo (тело — нули).
Uint8List mp3Frame({bool padding = false, List<int>? body}) {
  final length = 417 + (padding ? 1 : 0);
  final frame = Uint8List(length)
    ..[0] = 0xFF
    ..[1] = 0xFB
    ..[2] = 0x90 | (padding ? 0x02 : 0)
    ..[3] = 0x44;
  if (body != null) frame.setRange(4, 4 + body.length, body);
  return frame;
}

Uint8List id3v1(String title) {
  final tag = Uint8List(128)..setRange(0, 3, 'TAG'.codeUnits);
  tag.setRange(3, 3 + title.length, title.codeUnits);
  return tag;
}

Mp3Codec codec() => Mp3Codec(backend: FfmpegMp3Backend());

void main() {
  test('чтение всех заголовков: ID3v2, кадры, ID3v1', () async {
    final bytes = BytesBuilder()..add(Id3v2Writer.build({'TIT2': 'Тестовый трек', 'TPE1': 'Artist', 'TALB': 'Альбом'}));
    for (var i = 0; i < 100; i++) {
      bytes.add(mp3Frame(padding: i.isOdd));
    }
    bytes.add(id3v1('Old title'));
    final meta = await codec().readMetadata(AudioByteSource.memory(bytes.takeBytes(), name: 'song.mp3'));
    expect(meta.title, 'Тестовый трек');
    expect(meta.artist, 'Artist');
    expect(meta.album, 'Альбом');
    expect(meta.sampleRate, 44100);
    expect(meta.channels, 2);
    expect(meta.bitrate, 128);
    expect(meta.duration.inMicroseconds, closeTo(100 * 1152 / 44100 * 1e6, 1));
    expect(meta.technical['MPEG-кадров'], '100');
    expect(meta.technical['Каналы'], 'joint stereo');
    expect(meta.tags['ID3v1 название'], 'Old title');
  });

  test('служебный кадр Info/LAME не считается аудио, gapless-длительность', () async {
    final info = Uint8List(200);
    info.setRange(32, 36, 'Info'.codeUnits); // смещение 36 от начала кадра
    info.setRange(36, 40, [0, 0, 0, 0]); // без необязательных полей
    info.setRange(40, 49, 'LAME3.100'.codeUnits);
    // задержка 576, добивка 1000: 0x240 | 0x3E8 → 24 0 3E 8 → байты 0x24 0x03 0xE8
    info.setRange(40 + 21, 40 + 24, [0x24, 0x03, 0xE8]);
    final bytes = BytesBuilder()..add(mp3Frame(body: info));
    for (var i = 0; i < 50; i++) {
      bytes.add(mp3Frame());
    }
    final meta = await codec().readMetadata(AudioByteSource.memory(bytes.takeBytes(), name: 'x.mp3'));
    expect(meta.technical['MPEG-кадров'], '50');
    expect(meta.technical['Кодировщик'], 'LAME3.100');
    expect(meta.technical['Задержка/добивка кодера'], '576 / 1000 сэмплов');
    expect(meta.duration.inMicroseconds, closeTo((50 * 1152 - 1576) / 44100 * 1e6, 1));
  });

  test('ID3v2 в Windows-1251 и мусор между кадрами', () async {
    final title = [0xCF, 0xE5, 0xF1, 0xED, 0xFF]; // «Песня» в cp1251
    final frame = [0, ...title];
    final tagBody = [...'TIT2'.codeUnits, 0, 0, 0, frame.length, 0, 0, ...frame];
    final tag = [0x49, 0x44, 0x33, 3, 0, 0, 0, 0, 0, tagBody.length, ...tagBody];
    final bytes = BytesBuilder()..add(tag);
    for (var i = 0; i < 10; i++) {
      bytes.add(mp3Frame());
    }
    bytes.add(List.filled(57, 0x11));
    for (var i = 0; i < 10; i++) {
      bytes.add(mp3Frame());
    }
    final meta = await codec().readMetadata(AudioByteSource.memory(bytes.takeBytes(), name: 'x.mp3'));
    expect(meta.title, 'Песня');
    expect(meta.technical['MPEG-кадров'], '20');
    expect(meta.technical['Пропущено посторонних байт'], '57');
  });

  test('не MP3 — понятная ошибка', () {
    expect(codec().readMetadata(AudioByteSource.memory(Uint8List(5000), name: 'x.mp3')),
        throwsA(isA<CorruptedAudioException>()));
  });

  test('реестр выбирает кодек по сигнатуре, а не только по расширению', () async {
    final registry = CodecRegistry.withDefaults();
    final flac = await collect(FlacCodec().encode(sineBuffer(seconds: 0.1), const ExportSettings(format: 'flac')));
    expect((await registry.resolve(AudioByteSource.memory(flac, name: 'wrong.mp3'))).formatId, 'flac');
    final mp3 = BytesBuilder()
      ..add(mp3Frame())
      ..add(mp3Frame());
    expect((await registry.resolve(AudioByteSource.memory(mp3.takeBytes(), name: 'noext'))).formatId, 'mp3');
  });

  group('MP3 через ffmpeg', () {
    final ffmpeg = findFfmpeg();

    test('кодирование → разбор заголовков → декодирование', () async {
      final mp3 = Mp3Codec(backend: FfmpegMp3Backend(executable: ffmpeg));
      final pcm = sineBuffer(seconds: 2);
      final bytes = await collect(mp3.encode(pcm, const ExportSettings(format: 'mp3', bitrate: 160),
          metadata: AudioFileMetadata(
              title: 'Синус', format: 'mp3', duration: pcm.duration, sampleRate: 44100, channels: 2)));
      final source = AudioByteSource.memory(bytes, name: 'sine.mp3');

      final meta = await mp3.readMetadata(source);
      expect(meta.title, 'Синус');
      expect(meta.bitrate, closeTo(160, 2));
      expect(meta.duration.inMilliseconds, closeTo(2000, 60));

      final decoded = await mp3.decode(source);
      expect(decoded.pcm.channels, 2);
      expect(decoded.pcm.duration.inMilliseconds, closeTo(2000, 60));
      // Каналы не перепутаны: слева 440 Гц, справа 660 Гц (MP3 — с потерями,
      // поэтому амплитуда сравнивается с допуском).
      final left = decoded.pcm.channelData[0].sublist(20000, 60000);
      final right = decoded.pcm.channelData[1].sublist(20000, 60000);
      expect(toneAmplitude(left, 440, 44100), closeTo(0.5, 0.05));
      expect(toneAmplitude(right, 660, 44100), closeTo(0.5, 0.05));
      expect(toneAmplitude(left, 660, 44100), lessThan(0.01));
      expect(toneAmplitude(right, 440, 44100), lessThan(0.01));
    }, skip: ffmpeg == null ? 'ffmpeg не найден' : false);
  });
}
