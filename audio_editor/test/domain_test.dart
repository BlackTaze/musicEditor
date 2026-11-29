import 'package:audio_editor/audio_editor.dart';
import 'package:test/test.dart';

AudioProject _project({int seconds = 60}) => AudioProject(AudioFileMetadata(
      title: 'Тест',
      format: 'wav',
      duration: Duration(seconds: seconds),
      sampleRate: 44100,
      channels: 2,
    ));

void main() {
  group('время', () {
    test('разбор отметок времени', () {
      expect(parseTimecode('83.5'), const Duration(milliseconds: 83500));
      expect(parseTimecode('1:23,5'), const Duration(milliseconds: 83500));
      expect(parseTimecode('0:01:23.5'), const Duration(milliseconds: 83500));
      expect(() => parseTimecode('-1'), throwsFormatException);
      expect(() => parseTimecode('abc'), throwsFormatException);
    });

    test('разбор диапазонов', () {
      expect(parseTimeRange('10-25.5'), TimeRange.seconds(10, 25.5));
      expect(parseTimeRange('0:10 0:25'), TimeRange.seconds(10, 25));
      expect(parseTimeRange('1:00 конец', trackDuration: const Duration(seconds: 90)), TimeRange.seconds(60, 90));
      expect(() => parseTimeRange('10'), throwsFormatException);
      expect(() => parseTimeRange('20 10'), throwsArgumentError);
    });

    test('форматирование', () {
      expect(formatDuration(const Duration(milliseconds: 83500)), '1:23.500');
      expect(formatDuration(const Duration(hours: 1, seconds: 5)), '1:00:05.000');
    });
  });

  group('проект и фрагменты', () {
    test('фрагменты сортируются, не пересекаются и не выходят за трек', () {
      final project = _project();
      project.addFragment(TimeRange.seconds(30, 40));
      project.addFragment(TimeRange.seconds(5, 10));
      expect(project.fragments.map((f) => f.id), ['F2', 'F1']);
      expect(() => project.addFragment(TimeRange.seconds(35, 45)), throwsA(isA<EditorStateException>()));
      expect(() => project.addFragment(TimeRange.seconds(50, 61)), throwsA(isA<EditorStateException>()));
      expect(project.fragmentById('f1'), isNotNull);
      expect(project.fragmentById('2')!.id, 'F2');
    });

    test('выбор нескольких фрагментов', () {
      final project = _project();
      for (final s in [0, 10, 20]) {
        project.addFragment(TimeRange.seconds(s, s + 5));
      }
      project.select(['F1', 'F3']);
      expect(project.selectedFragments.map((f) => f.id), ['F1', 'F3']);
      project.select(['F2'], additive: true);
      expect(project.selectedFragments, hasLength(3));
      project.select(['F2']);
      expect(project.selectedFragments.map((f) => f.id), ['F2']);
    });
  });

  group('команды и история', () {
    test('применение, отмена и повтор операции', () {
      final project = _project();
      final history = CommandHistory();
      history.execute(CreateFragmentCommand(project, TimeRange.seconds(1, 2)));
      history.execute(ApplyOperationCommand(project,
          targetIds: ['F1'], operation: const ReverbOperation(), params: ReverbParams(mix: 0.5)));
      expect(project.requireFragment('F1').transformations, hasLength(1));

      history.undo();
      expect(project.requireFragment('F1').transformations, isEmpty);
      history.redo();
      expect((project.requireFragment('F1').transformations.single.params as ReverbParams).mix, 0.5);

      history.undo();
      history.undo();
      expect(project.fragments, isEmpty);
      expect(history.canUndo, isFalse);
      history.redo();
      expect(project.fragments.single.id, 'F1');
    });

    test('удаление и сброс отменяются', () {
      final project = _project();
      final history = CommandHistory();
      history.execute(CreateFragmentCommand(project, TimeRange.seconds(1, 2)));
      history.execute(ApplyOperationCommand(project,
          targetIds: ['F1'], operation: const CutOperation(), params: const CutParams()));
      history.execute(ResetFragmentCommand(project, ['F1']));
      expect(project.requireFragment('F1').transformations, isEmpty);
      history.execute(DeleteFragmentCommand(project, ['F1']));
      expect(project.fragments, isEmpty);
      history.undo();
      history.undo();
      expect(project.requireFragment('F1').transformations, hasLength(1));
    });

    test('новая правка очищает стек повтора', () {
      final project = _project();
      final history = CommandHistory();
      history.execute(CreateFragmentCommand(project, TimeRange.seconds(1, 2)));
      history.undo();
      expect(history.canRedo, isTrue);
      history.execute(CreateFragmentCommand(project, TimeRange.seconds(3, 4)));
      expect(history.canRedo, isFalse);
    });

    test('ошибочная команда не меняет проект и не попадает в историю', () {
      final project = _project();
      final history = CommandHistory();
      history.execute(CreateFragmentCommand(project, TimeRange.seconds(1, 2)));
      expect(
        () => history.execute(ApplyOperationCommand(project,
            targetIds: ['F1', 'F9'], operation: const CutOperation(), params: const CutParams())),
        throwsA(isA<EditorStateException>()),
      );
      expect(project.requireFragment('F1').transformations, isEmpty);
      expect(history.undoStack, hasLength(1));
    });

    test('параметры не той операции отклоняются', () {
      final project = _project()..addFragment(TimeRange.seconds(1, 2));
      expect(
        () => ApplyOperationCommand(project,
                targetIds: ['F1'], operation: const ReverbOperation(), params: const CutParams())
            .execute(),
        throwsArgumentError,
      );
    });
  });
}
