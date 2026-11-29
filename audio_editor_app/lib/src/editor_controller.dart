import 'dart:io';

import 'package:audio_editor/audio_editor.dart';
import 'package:flutter/foundation.dart';

import 'platform/file_access.dart';
import 'platform/preview_player.dart';

/// Связка ядра с Flutter: пробрасывает изменения [EditorViewModel] в
/// [ChangeNotifier] и хранит чисто интерфейсное состояние (выделение на волне,
/// что сейчас проигрывается).
class EditorController extends ChangeNotifier {
  EditorController({required this.viewModel, required this.files, required this.player}) {
    viewModel.addListener(notifyListeners);
    player.onCompleted = () {
      _playing = null;
      notifyListeners();
    };
  }

  /// Ключ прослушивания всего трека (фрагменты слушаются по своему id).
  static const wholeTrack = '*';

  final EditorViewModel viewModel;
  final FileAccess files;
  final PreviewPlayer player;

  TimeRange? _pendingRange;
  String? _playing;

  /// Собранные файлы прослушивания: ключ «ревизия:что слушаем» → путь.
  final Map<String, String> _previews = {};

  /// Диапазон, выделенный пальцем на волне, но ещё не ставший фрагментом.
  TimeRange? get pendingRange => _pendingRange;

  /// Фрагмент, с которым пересекается выделение (создать его нельзя).
  AudioFragment? get pendingConflict {
    final pending = _pendingRange;
    if (pending == null) return null;
    for (final fragment in viewModel.fragments) {
      if (fragment.range.overlaps(pending)) return fragment;
    }
    return null;
  }

  /// Что сейчас играет: [wholeTrack], id фрагмента или `null`.
  String? get playing => _playing;

  bool isPlaying([String target = wholeTrack]) => _playing == target;

  @override
  void dispose() {
    viewModel.removeListener(notifyListeners);
    player.onCompleted = null;
    player.stop();
    _clearPreviews();
    super.dispose();
  }

  /// «Слушать»/«Стоп»: весь трек со всеми правками или один фрагмент
  /// ([fragmentId]) с его преобразованиями. Повторное нажатие останавливает.
  Future<void> togglePlayback([String target = wholeTrack]) async {
    if (_playing == target) return stopPlayback();
    await player.stop();
    _playing = null;
    final key = '${viewModel.revision}:$target';
    var path = _previews[key];
    if (path == null || !File(path).existsSync()) {
      final name = target == wholeTrack ? 'track' : target;
      path = joinPath(Directory.systemTemp.path, 'preview_${DateTime.now().microsecondsSinceEpoch}_$name.wav');
      await viewModel.renderPreview(path, fragmentId: target == wholeTrack ? null : target);
      _previews[key] = path;
    }
    await player.play(path);
    _playing = target;
    notifyListeners();
  }

  Future<void> stopPlayback() async {
    await player.stop();
    _playing = null;
    notifyListeners();
  }

  void _clearPreviews() {
    for (final path in _previews.values) {
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // временный файл уже удалён системой
      }
    }
    _previews.clear();
  }

  /// Выбор и открытие файла; `false`, если пользователь отменил выбор.
  Future<bool> openFile() async {
    final path = await files.pickAudioFile();
    if (path == null) return false;
    await stopPlayback();
    await viewModel.loadAudioFile(path);
    _clearPreviews();
    _pendingRange = null;
    notifyListeners();
    return true;
  }

  void setPendingRange(TimeRange? range) {
    _pendingRange = range;
    notifyListeners();
  }

  AudioFragment createFragment(TimeRange range) {
    final fragment = viewModel.selectRange(range);
    _pendingRange = null;
    notifyListeners();
    return fragment;
  }

  String get suggestedExportName => '${fileStem(viewModel.sourcePath ?? 'track')}_edited';

  /// Сохраняет результат в папку приложения под свободным именем.
  Future<ExportResult> export(String baseName, ExportSettings settings) async {
    final codec = viewModel.fileService.codecs.forFormat(settings.format);
    final directory = await files.outputDirectory();
    final path = _uniquePath(directory, _sanitize(baseName), codec.extensions.first);
    return viewModel.exportAudio(path, settings);
  }

  static String _sanitize(String name) {
    final cleaned = name.trim().replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_');
    return cleaned.isEmpty ? 'track' : cleaned;
  }

  static String _uniquePath(String directory, String base, String extension) {
    var candidate = joinPath(directory, '$base.$extension');
    for (var i = 2; File(candidate).existsSync(); i++) {
      candidate = joinPath(directory, '$base ($i).$extension');
    }
    return candidate;
  }
}
