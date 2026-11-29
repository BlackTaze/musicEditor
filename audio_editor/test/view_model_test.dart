import 'dart:io';
import 'dart:isolate';

import 'package:audio_editor/audio_editor.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late Directory dir;
  setUp(() => dir = createTempDir());
  tearDown(() => dir.deleteSync(recursive: true));

  test('открытие и сохранение через Isolate.run (как во Flutter)', () async {
    final input = '${dir.path}/in.wav';
    await File(input).writeAsBytes(await collect(const WavCodec().encode(
        sineBuffer(seconds: 3), const ExportSettings(format: 'wav'),
        metadata: const AudioFileMetadata(
            title: 'Изолят', format: 'wav', duration: Duration.zero, sampleRate: 44100, channels: 2))));

    final busy = <String?>[];
    final vm = EditorViewModel.standard(runner: Isolate.run, mp3Backend: FfmpegMp3Backend(executable: findFfmpeg()));
    vm.addListener(() => busy.add(vm.busyMessage));

    await vm.loadAudioFile(input);
    expect(vm.trackTitle, 'Изолят');
    expect(vm.waveform!.length, 1200);
    expect(vm.waveform!.max.reduce((a, b) => a > b ? a : b), closeTo(0.5, 0.01));

    vm.selectRange(TimeRange.seconds(1, 2));
    vm.applyOperation('reverb', ReverbParams(mix: 0.6));
    vm.applyOperation('duplicate');

    final result = await vm.exportAudio('${dir.path}/out.flac', const ExportSettings(format: 'flac', bitDepth: 24));
    expect(result.duration.inMilliseconds, closeTo(4000 - 10, 2));
    expect(File(result.path).existsSync(), isTrue);
    expect(busy.whereType<String>(), isNotEmpty);
    expect(vm.isBusy, isFalse);

    final reopened = await FlacCodec().decode(AudioByteSource.file(result.path));
    expect(reopened.metadata.bitDepth, 24);
    expect(reopened.metadata.title, 'Изолят');
  });

  test('предпрослушивание: весь трек и отдельный фрагмент, ревизия меняется при правках', () async {
    final input = '${dir.path}/p.wav';
    await File(input).writeAsBytes(
      await collect(const WavCodec().encode(sineBuffer(seconds: 2), const ExportSettings(format: 'wav'))),
    );
    final vm = EditorViewModel.standard(runner: Isolate.run);
    await vm.loadAudioFile(input);
    final r0 = vm.revision;

    vm.selectRange(TimeRange.seconds(0.5, 1));
    vm.applyOperation('duplicate', DuplicateParams(count: 2));
    expect(vm.revision, isNot(r0));

    final whole = await vm.renderPreview('${dir.path}/whole.wav');
    final fragment = await vm.renderPreview('${dir.path}/f1.wav', fragmentId: 'F1');
    final wholeAudio = await const WavCodec().decode(AudioByteSource.file(whole));
    final fragmentAudio = await const WavCodec().decode(AudioByteSource.file(fragment));
    expect(wholeAudio.pcm.duration.inMilliseconds, closeTo(3000 - 10, 2));
    expect(fragmentAudio.pcm.duration.inMilliseconds, closeTo(1500, 2));

    final r1 = vm.revision;
    vm.undo();
    expect(vm.revision, isNot(r1));

    vm.selectRange(TimeRange.seconds(1.5, 1.8));
    vm.applyOperation('cut');
    await expectLater(
      vm.renderPreview('${dir.path}/cut.wav', fragmentId: 'F2'),
      throwsA(isA<EditorStateException>()),
    );
  });

  test('ошибка в фоновом изоляте доходит до вызывающего с исходным типом', () async {
    final vm = EditorViewModel.standard(runner: Isolate.run);
    final bad = File('${dir.path}/bad.flac')..writeAsBytesSync(List.filled(64, 1));
    await expectLater(vm.loadAudioFile(bad.path), throwsA(isA<CorruptedAudioException>()));
    expect(vm.hasProject, isFalse);
  });
}
