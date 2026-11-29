import '../audio/audio_buffer.dart';
import '../audio/decoded_audio.dart';
import '../audio/waveform.dart';
import '../codecs/audio_codec.dart';
import '../codecs/codec_registry.dart';
import '../codecs/mp3/mp3_backend.dart';
import '../codecs/wav/wav_codec.dart';
import '../commands/command_history.dart';
import '../commands/commands.dart';
import '../commands/edit_command.dart';
import '../domain/audio_file_metadata.dart';
import '../domain/audio_fragment.dart';
import '../domain/audio_project.dart';
import '../domain/audio_transformation.dart';
import '../domain/time_range.dart';
import '../engine/audio_engine.dart';
import '../errors.dart';
import '../io/audio_file_service.dart';
import '../io/export_settings.dart';
import '../operations/operation_params.dart';
import '../operations/operation_registry.dart';
import '../util/background.dart';

typedef EditorListener = void Function();

/// Результат сохранения файла.
class ExportResult {
  const ExportResult({
    required this.path,
    required this.sizeBytes,
    required this.duration,
    required this.format,
    required this.sampleRate,
    required this.channels,
  });

  final String path;
  final int sizeBytes;
  final Duration duration;
  final String format;
  final int sampleRate;
  final int channels;
}

/// Состояние и действия редактора — без зависимости от конкретного UI.
///
/// Консоль вызывает методы напрямую; во Flutter достаточно обернуть объект в
/// `ChangeNotifier` (подписавшись через [addListener]) и перерисовывать экран.
class EditorViewModel {
  EditorViewModel({
    required this.fileService,
    required this.operations,
    AudioEngine? engine,
    CommandHistory? history,
    BackgroundRunner? runner,
  })  : engine = engine ?? AudioEngine(operations),
        history = history ?? CommandHistory(),
        runner = runner ?? runInCurrentIsolate;

  /// Стандартная сборка: встроенные операции и кодеки MP3/FLAC/WAV.
  factory EditorViewModel.standard({Mp3Backend? mp3Backend, BackgroundRunner? runner}) => EditorViewModel(
        fileService: AudioFileService(CodecRegistry.withDefaults(mp3Backend: mp3Backend)),
        operations: OperationRegistry.withBuiltins(),
        runner: runner,
      );

  final AudioFileService fileService;
  final OperationRegistry operations;
  final AudioEngine engine;
  final CommandHistory history;

  /// Где выполнять тяжёлые задачи (во Flutter — `Isolate.run`).
  final BackgroundRunner runner;

  AudioProject? _project;
  DecodedAudio? _source;
  String? _sourcePath;
  Waveform? _waveform;
  String? _busyMessage;
  int _loadCount = 0;
  final List<EditorListener> _listeners = [];

  // ------------------------------------------------------------- состояние

  AudioProject? get project => _project;
  bool get hasProject => _project != null;
  String get trackTitle => _project?.metadata.title ?? 'Файл не открыт';
  String? get sourcePath => _sourcePath;
  AudioFileMetadata? get metadata => _project?.metadata;
  List<AudioFragment> get fragments => _project?.fragments ?? const [];
  List<AudioFragment> get selectedFragments => _project?.selectedFragments ?? const [];
  AudioFragment? get selectedFragment {
    final selected = selectedFragments;
    return selected.isEmpty ? null : selected.first;
  }

  TimeRange? get selectedRange => selectedFragment?.range;

  /// Меняется при открытии файла и при любой правке: если ревизия та же,
  /// ранее собранное предпрослушивание можно проиграть повторно.
  String get revision => '$_loadCount.${history.version}';

  bool get canUndo => history.canUndo;
  bool get canRedo => history.canRedo;
  bool get isBusy => _busyMessage != null;

  /// Что сейчас выполняется (для индикатора прогресса); `null` — ничего.
  String? get busyMessage => _busyMessage;

  /// Огибающая исходного сигнала для отрисовки волны.
  Waveform? get waveform => _waveform;
  List<OperationDescriptor> get availableOperations => operations.list();
  List<AudioCodec> get exportFormats => [
        for (final codec in fileService.codecs.codecs)
          if (codec.canEncode) codec,
      ];

  void addListener(EditorListener listener) => _listeners.add(listener);
  void removeListener(EditorListener listener) => _listeners.remove(listener);

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  // --------------------------------------------------------------- действия

  /// Открывает файл: чтение заголовков → метаданные → декодирование.
  Future<AudioFileMetadata> loadAudioFile(String path) async {
    _setBusy('Чтение заголовков и декодирование…');
    try {
      final decoded = await fileService.openFile(path, runner: runner);
      _source = decoded;
      _sourcePath = path;
      _loadCount++;
      _waveform = Waveform.fromBuffer(decoded.pcm);
      _project = AudioProject(decoded.metadata);
      history.clear();
      return decoded.metadata;
    } finally {
      _setBusy(null);
    }
  }

  /// Выбирает диапазон: создаёт фрагмент (или выбирает уже существующий
  /// с таким же диапазоном) и делает его единственным выбранным.
  AudioFragment selectRange(TimeRange range) {
    final project = _requireProject();
    final existing = project.findByRange(range);
    if (existing != null) {
      project.select([existing.id]);
      _notify();
      return existing;
    }
    final command = CreateFragmentCommand(project, range);
    history.execute(command);
    _notify();
    return project.requireFragment(command.createdId!);
  }

  void selectFragments(Iterable<String> ids, {bool additive = false}) {
    _requireProject().select(ids, additive: additive);
    _notify();
  }

  void toggleFragmentSelection(String id) {
    _requireProject().toggleSelection(id);
    _notify();
  }

  void selectAllFragments() {
    _requireProject().selectAll();
    _notify();
  }

  void clearSelection() {
    _requireProject().clearSelection();
    _notify();
  }

  OperationParams defaultParamsFor(String operationId) => operations.descriptor(operationId).defaultParams;

  /// Применяет операцию к выбранным фрагментам.
  void applyOperation(String operationId, [OperationParams? params]) {
    final project = _requireProject();
    final targets = _requireSelection(project);
    final operation = operations.create(operationId);
    history.execute(ApplyOperationCommand(
      project,
      targetIds: targets,
      operation: operation,
      params: params ?? operation.createDefaultParams(),
    ));
    _notify();
  }

  void setTransformationEnabled(String fragmentId, int index, bool enabled) {
    final project = _requireProject();
    history.execute(ToggleTransformationCommand(project, project.requireFragment(fragmentId).id, index, enabled));
    _notify();
  }

  EditCommand? undo() {
    final command = history.undo();
    _notify();
    return command;
  }

  EditCommand? redo() {
    final command = history.redo();
    _notify();
    return command;
  }

  void deleteSelectedFragment() {
    final project = _requireProject();
    history.execute(DeleteFragmentCommand(project, _requireSelection(project)));
    _notify();
  }

  void resetSelectedFragment() {
    final project = _requireProject();
    history.execute(ResetFragmentCommand(project, _requireSelection(project)));
    _notify();
  }

  /// Итоговый звук со всеми преобразованиями.
  AudioBuffer renderProject() => engine.renderProject(_requireProject(), _source!);

  /// Сохранение: применение преобразований → рендеринг → кодирование.
  /// Если кодек позволяет, всё выполняется через [runner] (в фоне).
  Future<ExportResult> exportAudio(String path, ExportSettings settings) async {
    final project = _requireProject();
    final source = _source!;
    _setBusy('Рендеринг и кодирование в ${settings.format.toUpperCase()}…');
    try {
      final codec = await fileService.requireEncoder(settings.format);
      final metadata = project.metadata.copyWith(format: codec.formatId);
      if (codec.supportsBackgroundIsolate) {
        return await _exportIn(runner, engine, project, source, codec, path, settings, metadata);
      }
      final rendered = await _renderIn(runner, engine, project, source);
      return await _encode(codec, rendered, path, settings, metadata);
    } finally {
      _setBusy(null);
    }
  }

  /// Предпрослушивание: собирает во временный WAV по пути [path] весь трек
  /// со всеми правками или, если задан [fragmentId], только этот фрагмент
  /// с его преобразованиями. Сборка идёт через [runner] (в фоне).
  Future<String> renderPreview(String path, {String? fragmentId}) async {
    final project = _requireProject();
    final source = _source!;
    final fragment = fragmentId == null ? null : project.requireFragment(fragmentId).copy();
    _setBusy(fragment == null ? 'Подготовка прослушивания…' : 'Подготовка фрагмента ${fragment.id}…');
    try {
      await _previewIn(runner, engine, project, source, fragment, path);
      return path;
    } finally {
      _setBusy(null);
    }
  }

  static Future<void> _previewIn(
    BackgroundRunner runner,
    AudioEngine engine,
    AudioProject project,
    DecodedAudio source,
    AudioFragment? fragment,
    String path,
  ) =>
      runner(() async {
        final AudioBuffer audio;
        if (fragment == null) {
          audio = _render(engine, project, source);
        } else {
          final pcm = source.pcm;
          audio = engine.renderFragment(
            fragment,
            pcm.slice(pcm.frameAt(fragment.range.start), pcm.frameAt(fragment.range.end)),
          );
          if (audio.isEmpty) {
            throw EditorStateException('Фрагмент ${fragment.id} вырезан — слушать нечего');
          }
        }
        await AudioFileService.encodeToFile(const WavCodec(), audio, path, const ExportSettings(format: 'wav'));
      });

  // Статические помощники: замыкания для фонового изолята не должны
  // захватывать `this` (слушатели могут ссылаться на виджеты).

  static Future<ExportResult> _exportIn(
    BackgroundRunner runner,
    AudioEngine engine,
    AudioProject project,
    DecodedAudio source,
    AudioCodec codec,
    String path,
    ExportSettings settings,
    AudioFileMetadata metadata,
  ) =>
      runner(() => _encode(codec, _render(engine, project, source), path, settings, metadata));

  static Future<AudioBuffer> _renderIn(
    BackgroundRunner runner,
    AudioEngine engine,
    AudioProject project,
    DecodedAudio source,
  ) =>
      runner(() => _render(engine, project, source));

  static AudioBuffer _render(AudioEngine engine, AudioProject project, DecodedAudio source) {
    final rendered = engine.renderProject(project, source);
    if (rendered.isEmpty) {
      throw const EditorStateException('После преобразований звука не осталось — сохранять нечего');
    }
    return rendered;
  }

  static Future<ExportResult> _encode(
    AudioCodec codec,
    AudioBuffer rendered,
    String path,
    ExportSettings settings,
    AudioFileMetadata metadata,
  ) async {
    final file = await AudioFileService.encodeToFile(codec, rendered, path, settings, metadata: metadata);
    return ExportResult(
      path: file.path,
      sizeBytes: await file.length(),
      duration: rendered.duration,
      format: codec.formatId,
      sampleRate: codec.conformSampleRate(settings.sampleRate ?? rendered.sampleRate),
      channels: codec.conformChannels(settings.channels ?? rendered.channels),
    );
  }

  String describeTransformation(AudioTransformation transformation) {
    final suffix = transformation.enabled ? '' : '  [выключено]';
    if (!operations.contains(transformation.operationId)) {
      return '${transformation.operationId} (неизвестная операция)$suffix';
    }
    final operation = operations.create(transformation.operationId);
    return '${operation.displayName}: ${operation.describe(transformation.params)}$suffix';
  }

  // ------------------------------------------------------------ служебное

  AudioProject _requireProject() => _project ?? (throw const EditorStateException('Сначала откройте аудиофайл'));

  List<String> _requireSelection(AudioProject project) {
    final ids = [for (final f in project.selectedFragments) f.id];
    if (ids.isEmpty) {
      throw const EditorStateException('Не выбран ни один фрагмент — создайте или выберите фрагмент');
    }
    return ids;
  }

  void _setBusy(String? message) {
    _busyMessage = message;
    _notify();
  }
}
