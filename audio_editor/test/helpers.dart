import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_editor/audio_editor.dart';
import 'package:audio_editor/console.dart';

/// Стереосигнал: синус [frequency] в левом канале, синус ×1.5 в правом.
AudioBuffer sineBuffer({
  double seconds = 1,
  int sampleRate = 44100,
  int channels = 2,
  double frequency = 440,
  double amplitude = 0.5,
}) {
  final frames = (seconds * sampleRate).round();
  return AudioBuffer(
    sampleRate: sampleRate,
    channelData: [
      for (var c = 0; c < channels; c++)
        Float32List.fromList([
          for (var i = 0; i < frames; i++)
            amplitude * math.sin(2 * math.pi * frequency * (1 + 0.5 * c) * i / sampleRate),
        ]),
    ],
  );
}

/// Белый шум с фиксированным зерном (плохо сжимается — проверка остатков Райса).
AudioBuffer noiseBuffer({int frames = 10000, int sampleRate = 44100, int channels = 2, int seed = 1}) {
  final random = math.Random(seed);
  return AudioBuffer(
    sampleRate: sampleRate,
    channelData: [
      for (var c = 0; c < channels; c++)
        Float32List.fromList([for (var i = 0; i < frames; i++) random.nextDouble() * 1.6 - 0.8]),
    ],
  );
}

Future<Uint8List> collect(Stream<Uint8List> stream) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

/// ffmpeg для интеграционных тестов (null — тесты пропускаются).
String? findFfmpeg() {
  final candidate = Platform.environment['AUDIO_EDITOR_FFMPEG'] ?? 'ffmpeg';
  try {
    final result = Process.runSync(candidate, ['-hide_banner', '-version']);
    return result.exitCode == 0 ? candidate : null;
  } on ProcessException {
    return null;
  }
}

Directory createTempDir() => Directory.systemTemp.createTempSync('audio_editor_test_');

/// Консоль со сценарием ввода и записью вывода.
class ScriptedConsole implements ConsoleIO {
  ScriptedConsole(List<String> input) : _input = List.of(input);

  final List<String> _input;
  final StringBuffer output = StringBuffer();

  @override
  String? readLine() {
    if (_input.isEmpty) return null;
    final line = _input.removeAt(0);
    output.writeln(line);
    return line;
  }

  @override
  void write(String text) => output.write(text);

  @override
  void writeln([String text = '']) => output.writeln(text);
}
