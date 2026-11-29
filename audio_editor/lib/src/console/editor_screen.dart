import 'dart:io';

import '../app/editor_view_model.dart';
import '../codecs/audio_codec.dart';
import '../domain/audio_file_metadata.dart';
import '../domain/audio_project.dart';
import '../errors.dart';
import '../io/export_settings.dart';
import '../operations/operation_params.dart';
import '../operations/param_spec.dart';
import '../util/paths.dart';
import '../util/time_format.dart';
import 'console_io.dart';

/// Консольный экран редактора — аналог `EditorScreen` из UML:
/// [build] рисует состояние, [handle] выполняет пункт меню.
class EditorScreen {
  EditorScreen(this.viewModel, this.io);

  final EditorViewModel viewModel;
  final ConsoleIO io;

  static final _rule = '─' * 64;
  static final _doubleRule = '═' * 64;

  String build() {
    final b = StringBuffer()
      ..writeln()
      ..writeln(_doubleRule)
      ..writeln('  МОБИЛЬНЫЙ АУДИОРЕДАКТОР')
      ..writeln(_doubleRule);
    final meta = viewModel.metadata;
    if (meta == null) {
      b.writeln('  Файл не открыт. Пункт «1» — открыть MP3, FLAC или WAV.');
    } else {
      b
        ..writeln('  Трек:   ${meta.title}${meta.artist == null ? '' : ' — ${meta.artist}'}')
        ..writeln('  Файл:   ${viewModel.sourcePath}')
        ..writeln('  Формат: ${meta.summary}')
        ..writeln('  Длина:  ${formatDuration(meta.duration)}')
        ..writeln(_rule);
      final fragments = viewModel.fragments;
      if (fragments.isEmpty) {
        b.writeln('  Фрагментов нет — создайте фрагмент пунктом «2».');
      } else {
        b.writeln('  Фрагменты ([x] — выбран):');
        for (final f in fragments) {
          b.writeln('   [${f.isSelected ? 'x' : ' '}] ${f.id.padRight(4)} ${f.range}'
              '  (${formatSeconds(f.range.length)} с)');
          for (var i = 0; i < f.transformations.length; i++) {
            b.writeln('          ${i + 1}. ${viewModel.describeTransformation(f.transformations[i])}');
          }
        }
      }
    }
    b
      ..writeln(_rule)
      ..writeln('  1  Открыть аудиофайл             6  Отменить последнее действие')
      ..writeln('  2  Создать фрагмент              7  Повторить отменённое')
      ..writeln('  3  Выбрать фрагмент(ы)           8  Сбросить преобразования')
      ..writeln('  4  Применить операцию            9  Удалить фрагмент')
      ..writeln('  5  Вкл/выкл преобразование       s  Сохранить изменённый файл')
      ..writeln('  i  Информация о файле            h  Справка            0  Выход')
      ..write(_rule);
    return b.toString();
  }

  /// Выполняет пункт меню; `false` — пора выходить.
  Future<bool> handle(String choice) async {
    switch (choice.trim().toLowerCase()) {
      case '1' || 'o':
        await openFile();
      case '2':
        _createFragment();
      case '3':
        _selectFragments();
      case '4':
        _applyOperation();
      case '5':
        _toggleTransformation();
      case '6' || 'u':
        final command = viewModel.undo();
        io.writeln(command == null ? 'Отменять нечего.' : 'Отменено: ${command.description}.');
      case '7' || 'r':
        final command = viewModel.redo();
        io.writeln(command == null ? 'Повторять нечего.' : 'Повторено: ${command.description}.');
      case '8':
        _requireSelection();
        viewModel.resetSelectedFragment();
        io.writeln('Преобразования сброшены.');
      case '9':
        _deleteFragment();
      case 's' || '10':
        await _save();
      case 'i':
        _info();
      case 'h' || '?':
        _help();
      case '0' || 'q' || 'exit' || 'выход':
        return false;
      case '':
        break;
      default:
        io.writeln('Неизвестная команда «${choice.trim()}». Введите h для справки.');
    }
    return true;
  }

  // ---------------------------------------------------------------- пункты

  Future<void> openFile([String? presetPath]) async {
    final input =
        presetPath ?? _ask('Путь к файлу (${viewModel.fileService.codecs.supportedExtensions().join(', ')}): ');
    if (input == null || input.isEmpty) return _cancelled();
    final path = normalizeUserPath(input);
    if (viewModel.hasProject && viewModel.canUndo && presetPath == null) {
      if (!_confirm('Правки текущего файла будут потеряны. Открыть новый файл?')) return _cancelled();
    }
    io.writeln('Чтение заголовков и декодирование «${fileName(path)}»…');
    final stopwatch = Stopwatch()..start();
    final meta = await viewModel.loadAudioFile(path);
    io
      ..writeln('Готово за ${stopwatch.elapsedMilliseconds} мс.')
      ..writeln('Название трека: ${meta.title}');
  }

  void _createFragment() {
    final meta = _requireOpened();
    final input = _ask('Диапазон, например «0:10 0:25.5», «10-25.5» или «1:00 конец» '
        '(трек ${formatDuration(meta.duration)}): ');
    if (input == null || input.isEmpty) return _cancelled();
    final fragment = viewModel.selectRange(parseTimeRange(input, trackDuration: meta.duration));
    io.writeln('Фрагмент ${fragment.id} (${fragment.range}) создан и выбран.');
  }

  void _selectFragments() {
    _requireOpened();
    if (viewModel.fragments.isEmpty) {
      throw const EditorStateException('Фрагментов пока нет — создайте фрагмент пунктом «2»');
    }
    final input = _ask('Фрагменты через пробел («F1 F3» или «1 3»); «+F2» — добавить к выбору, '
        '«все» — выбрать все, «-» — снять выбор: ');
    if (input == null || input.isEmpty) return _cancelled();
    final text = input.trim().toLowerCase();
    if (text == 'все' || text == 'all' || text == '*') {
      viewModel.selectAllFragments();
    } else if (text == '-') {
      viewModel.clearSelection();
    } else {
      final additive = text.startsWith('+');
      final ids = text.replaceFirst('+', '').split(RegExp(r'[\s,;]+')).where((s) => s.isNotEmpty);
      viewModel.selectFragments(ids.map(normalizeFragmentId), additive: additive);
    }
    final selected = viewModel.selectedFragments.map((f) => f.id);
    io.writeln(selected.isEmpty ? 'Выбор снят.' : 'Выбрано: ${selected.join(', ')}.');
  }

  void _applyOperation() {
    _requireSelection();
    final operations = viewModel.availableOperations;
    io.writeln('Операции:');
    for (var i = 0; i < operations.length; i++) {
      final d = operations[i];
      io.writeln('  ${i + 1}. ${d.label}${d.description.isEmpty ? '' : ' — ${d.description}'}');
    }
    final choice = _ask('Номер операции: ');
    if (choice == null || choice.isEmpty) return _cancelled();
    final index = int.tryParse(choice.trim());
    if (index == null || index < 1 || index > operations.length) {
      throw FormatException('Нет операции с номером «${choice.trim()}»');
    }
    final descriptor = operations[index - 1];
    final params = _editParams(descriptor.defaultParams);
    if (params == null) return _cancelled();
    viewModel.applyOperation(descriptor.id, params);
    io.writeln('«${descriptor.label}» добавлена к: '
        '${viewModel.selectedFragments.map((f) => f.id).join(', ')}.');
  }

  /// Универсальный редактор параметров по их описаниям ([ParamSpec]).
  OperationParams? _editParams(OperationParams defaults) {
    if (defaults.specs.isEmpty) return defaults;
    io.writeln('Параметры (Enter — оставить значение в скобках):');
    final current = defaults.toMap();
    final values = <String, Object?>{};
    for (final spec in defaults.specs) {
      if (spec.hint != null) io.writeln('  · ${spec.label}: ${spec.hint}');
      if (spec is ChoiceParamSpec) {
        for (var i = 0; i < spec.options.length; i++) {
          io.writeln('      ${i + 1}) ${spec.describeOption(spec.options[i])}');
        }
      }
      while (true) {
        final answer = _ask('  ${spec.label} [${spec.format(current[spec.key])}] (${spec.constraints}): ');
        if (answer == null) return null;
        if (answer.isEmpty) break;
        try {
          values[spec.key] = spec.parse(answer);
          break;
        } on Object catch (e) {
          io.writeln('  ${describeError(e)}');
        }
      }
    }
    return defaults.copyWithValues(values);
  }

  void _toggleTransformation() {
    _requireOpened();
    final withTransformations = viewModel.fragments.where((f) => f.transformations.isNotEmpty).toList();
    if (withTransformations.isEmpty) {
      throw const EditorStateException('Ни у одного фрагмента нет преобразований');
    }
    final fallback = viewModel.selectedFragment?.transformations.isNotEmpty == true
        ? viewModel.selectedFragment!.id
        : withTransformations.first.id;
    final idInput = _ask('Фрагмент [$fallback]: ');
    if (idInput == null) return _cancelled();
    final fragment = viewModel.project!.requireFragment(idInput.isEmpty ? fallback : idInput);
    for (var i = 0; i < fragment.transformations.length; i++) {
      io.writeln('  ${i + 1}. ${viewModel.describeTransformation(fragment.transformations[i])}');
    }
    final indexInput = _ask('Номер преобразования: ');
    if (indexInput == null || indexInput.isEmpty) return _cancelled();
    final index = (int.tryParse(indexInput.trim()) ?? 0) - 1;
    if (index < 0 || index >= fragment.transformations.length) {
      throw FormatException('Нет преобразования с номером «${indexInput.trim()}»');
    }
    final enable = !fragment.transformations[index].enabled;
    viewModel.setTransformationEnabled(fragment.id, index, enable);
    io.writeln('Преобразование ${index + 1} фрагмента ${fragment.id} ${enable ? 'включено' : 'выключено'}.');
  }

  void _deleteFragment() {
    final ids = _requireSelection();
    if (!_confirm('Удалить ${ids.join(', ')} вместе с преобразованиями?')) return _cancelled();
    viewModel.deleteSelectedFragment();
    io.writeln('Удалено: ${ids.join(', ')}.');
  }

  Future<void> _save() async {
    final meta = _requireOpened();
    final formats = viewModel.exportFormats;
    final sourceIndex = formats.indexWhere((c) => c.formatId == meta.format);
    io.writeln('Формат сохранения:');
    for (var i = 0; i < formats.length; i++) {
      io.writeln('  ${i + 1}. ${formats[i].displayName} (.${formats[i].extensions.first})');
    }
    final defaultIndex = sourceIndex < 0 ? 0 : sourceIndex;
    final formatInput = _ask('Номер формата [${defaultIndex + 1}]: ');
    if (formatInput == null) return _cancelled();
    final formatIndex = formatInput.isEmpty ? defaultIndex : (int.tryParse(formatInput.trim()) ?? 0) - 1;
    if (formatIndex < 0 || formatIndex >= formats.length) {
      throw FormatException('Нет формата с номером «${formatInput.trim()}»');
    }
    final codec = formats[formatIndex];
    final problem = await codec.checkAvailability(forEncoding: true);
    if (problem != null) throw CodecUnavailableException(problem);

    var settings = ExportSettings(format: codec.formatId);
    if (codec.supportedBitrates.isNotEmpty) {
      final bitrate = _askNumber('Битрейт, кбит/с', codec.supportedBitrates,
          codec.supportedBitrates.contains(192) ? 192 : codec.supportedBitrates.last);
      if (bitrate == null) return _cancelled();
      settings = settings.copyWith(bitrate: bitrate);
    }
    if (codec.supportedBitDepths.isNotEmpty) {
      final sourceDepth = meta.bitDepth;
      final depth = _askNumber('Разрядность, бит', codec.supportedBitDepths,
          sourceDepth != null && codec.supportedBitDepths.contains(sourceDepth) ? sourceDepth : 16);
      if (depth == null) return _cancelled();
      settings = settings.copyWith(bitDepth: depth);
    }
    final rateInput = _ask('Частота дискретизации, Гц [${codec.conformSampleRate(meta.sampleRate)}]: ');
    if (rateInput == null) return _cancelled();
    if (rateInput.isNotEmpty) {
      final rate = int.tryParse(rateInput.trim());
      if (rate == null || rate < 8000 || rate > 192000) {
        throw const FormatException('Частота должна быть целым числом от 8000 до 192000');
      }
      settings = settings.copyWith(sampleRate: rate);
    }

    final suggested = _suggestPath(codec);
    final pathInput = _ask('Куда сохранить [$suggested]: ');
    if (pathInput == null) return _cancelled();
    final path = pathInput.isEmpty ? suggested : normalizeUserPath(pathInput);
    if (File(path).existsSync() && !_confirm('Файл $path уже существует. Перезаписать?')) {
      return _cancelled();
    }

    io.writeln('Применение преобразований, рендеринг и кодирование в ${codec.formatId.toUpperCase()}…');
    final stopwatch = Stopwatch()..start();
    final result = await viewModel.exportAudio(path, settings);
    io
      ..writeln('Сохранено за ${stopwatch.elapsedMilliseconds} мс: ${result.path}')
      ..writeln('  ${result.format.toUpperCase()}, ${result.sampleRate} Гц, '
          '${result.channels == 1 ? 'моно' : '${result.channels} кан.'}, '
          'длительность ${formatDuration(result.duration)}, размер ${_formatSize(result.sizeBytes)}');
  }

  void _info() {
    final meta = _requireOpened();
    io
      ..writeln('Название:    ${meta.title}')
      ..writeln('Исполнитель: ${meta.artist ?? '—'}')
      ..writeln('Альбом:      ${meta.album ?? '—'}')
      ..writeln('Формат:      ${meta.summary}')
      ..writeln('Длина:       ${formatDuration(meta.duration)}');
    if (meta.technical.isNotEmpty) {
      io.writeln('Заголовки:');
      meta.technical.forEach((k, v) => io.writeln('  $k: $v'));
    }
    if (meta.tags.isNotEmpty) {
      io.writeln('Теги:');
      meta.tags.forEach((k, v) => io.writeln('  $k: $v'));
    }
  }

  void _help() {
    io
      ..writeln('Порядок работы: открыть файл (1) → создать фрагмент (2) или выбрать')
      ..writeln('существующие (3) → применить к выбранным операцию с параметрами (4) →')
      ..writeln('сохранить (s). Правки неразрушающие: исходный файл не меняется, все')
      ..writeln('операции применяются при сохранении; любую правку можно отменить (6).')
      ..writeln('Время: «83.5», «1:23.5», «0:01:23.5»; диапазон: «10 20», «10-20», «1:00 конец».')
      ..writeln('Фрагменты не пересекаются; время всегда указывается по исходному треку.')
      ..writeln('«Вырезание» с ответом «нет» оставляет в треке только этот фрагмент.');
  }

  // ------------------------------------------------------------ помощники

  String? _ask(String prompt) {
    io.write(prompt);
    return io.readLine()?.trim();
  }

  bool _confirm(String question) {
    final answer = _ask('$question (да/нет): ');
    return answer != null && const {'да', 'д', 'yes', 'y'}.contains(answer.toLowerCase());
  }

  int? _askNumber(String label, List<int> options, int fallback) {
    while (true) {
      final input = _ask('$label (${options.join(', ')}) [$fallback]: ');
      if (input == null) return null;
      if (input.isEmpty) return fallback;
      final value = int.tryParse(input);
      if (value != null && options.contains(value)) return value;
      io.writeln('  Выберите одно из значений: ${options.join(', ')}');
    }
  }

  void _cancelled() => io.writeln('Отменено.');

  AudioFileMetadata _requireOpened() =>
      viewModel.metadata ?? (throw const EditorStateException('Сначала откройте аудиофайл (пункт «1»)'));

  List<String> _requireSelection() {
    _requireOpened();
    final ids = [for (final f in viewModel.selectedFragments) f.id];
    if (ids.isEmpty) {
      throw const EditorStateException('Не выбран ни один фрагмент — создайте (2) или выберите (3) фрагмент');
    }
    return ids;
  }

  String _suggestPath(AudioCodec codec) {
    final source = viewModel.sourcePath ?? 'track';
    return joinPath(directoryOf(source), '${fileStem(source)}_edited.${codec.extensions.first}');
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} МБ';
  }
}
