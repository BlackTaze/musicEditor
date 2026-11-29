import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../errors.dart';
import 'mp3_backend.dart';

/// MP3-бэкенд на внешнем `ffmpeg`: байты передаются через stdin/stdout
/// потоково, без временных файлов.
///
/// Путь к исполняемому файлу: параметр конструктора, переменная окружения
/// `AUDIO_EDITOR_FFMPEG` или `ffmpeg` из `PATH`.
class FfmpegMp3Backend implements Mp3Backend {
  FfmpegMp3Backend({String? executable})
      : executable = executable ?? Platform.environment['AUDIO_EDITOR_FFMPEG'] ?? 'ffmpeg';

  final String executable;
  String? _decodeProblem;
  String? _encodeProblem;
  bool _checked = false;

  @override
  String get name => 'ffmpeg ($executable)';

  @override
  Future<String?> checkAvailability({bool forEncoding = false}) async {
    if (!_checked) {
      try {
        final result = await Process.run(executable, ['-hide_banner', '-encoders']);
        if (result.exitCode != 0) {
          _decodeProblem = _encodeProblem = 'ffmpeg завершился с кодом ${result.exitCode}';
        } else if (!'${result.stdout}'.contains('libmp3lame')) {
          _encodeProblem = 'ffmpeg собран без libmp3lame — сохранение в MP3 недоступно';
        }
      } on ProcessException {
        _decodeProblem = _encodeProblem = 'не найден «$executable». Установите ffmpeg '
            '(macOS: brew install ffmpeg) или укажите путь: --ffmpeg=/путь/к/ffmpeg';
      }
      _checked = true;
    }
    return forEncoding ? _encodeProblem : _decodeProblem;
  }

  @override
  bool get supportsBackgroundIsolate => true;

  @override
  Stream<Uint8List> decode(
    Stream<Uint8List> mp3, {
    required int sampleRate,
    required int channels,
    String? sourcePath,
  }) =>
      _run([
        '-hide_banner',
        '-loglevel',
        'error',
        '-f',
        'mp3',
        '-i',
        'pipe:0',
        '-vn',
        '-ac',
        '$channels',
        '-ar',
        '$sampleRate',
        '-f',
        'f32le',
        '-acodec',
        'pcm_f32le',
        'pipe:1',
      ], mp3);

  @override
  Stream<Uint8List> encode(
    Stream<Uint8List> pcmFloat32, {
    required int sampleRate,
    required int channels,
    required int bitrateKbps,
  }) =>
      _run([
        '-hide_banner',
        '-loglevel',
        'error',
        '-f',
        'f32le',
        '-ar',
        '$sampleRate',
        '-ac',
        '$channels',
        '-i',
        'pipe:0',
        '-vn',
        '-map_metadata',
        '-1',
        '-codec:a',
        'libmp3lame',
        '-b:a',
        '${bitrateKbps}k',
        '-write_xing',
        '0',
        '-id3v2_version',
        '0',
        '-write_id3v1',
        '0',
        '-f',
        'mp3',
        'pipe:1',
      ], pcmFloat32);

  Stream<Uint8List> _run(List<String> arguments, Stream<Uint8List> input) async* {
    final Process process;
    try {
      process = await Process.start(executable, arguments);
    } on ProcessException catch (e) {
      throw CodecUnavailableException('Не удалось запустить «$executable»', e);
    }
    final errors = process.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
    process.stdin.done.catchError((Object _) {});
    final feeding = () async {
      try {
        await process.stdin.addStream(input);
        await process.stdin.close();
      } catch (_) {
        // ffmpeg закрыл вход раньше времени — причина будет в коде выхода.
      }
    }();

    var finished = false;
    try {
      await for (final chunk in process.stdout) {
        yield chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      }
      await feeding;
      final code = await process.exitCode;
      finished = true;
      if (code != 0) {
        final message = (await errors).trim();
        throw CorruptedAudioException('ffmpeg завершился с ошибкой (код $code)${message.isEmpty ? '' : ': $message'}');
      }
    } finally {
      if (!finished) process.kill();
    }
  }
}
