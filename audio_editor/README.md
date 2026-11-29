# Мобильный аудиоредактор — ядро на Dart + консольный интерфейс

Консольное приложение на Dart, реализующее мобильный аудиоредактор по
диаграмме вариантов использования и UML-диаграмме классов. Ядро не зависит
от интерфейса и подготовлено к подключению во Flutter.

**Что умеет**

- открывает **MP3**, **FLAC** (и WAV — как пример расширения), предварительно
  читая из потока байт все заголовки: ID3v2/ID3v1/APE, заголовок каждого
  MPEG-кадра, Xing/Info/LAME/VBRI; у FLAC — сигнатуру `fLaC` и все блоки
  метаданных (STREAMINFO, VORBIS_COMMENT, …); показывает название трека;
- фрагменты: создание по диапазону времени, выбор одного или нескольких;
- операции над выбранными фрагментами с параметрами:
  ускорение/замедление, вырезание, дублирование, реверберация, перегруз,
  эквалайзер; новые операции добавляются без изменения ядра;
- отмена/повтор любой правки, сброс преобразований фрагмента, удаление фрагмента;
- сохранение с применением всех правок: рендеринг → кодирование в MP3, FLAC или WAV
  (битрейт, разрядность, частота дискретизации).

## Запуск

Нужен Dart SDK ≥ 3.5. Для MP3 — ещё `ffmpeg` с `libmp3lame` (FLAC и WAV
работают без внешних программ).

```bash
cd audio_editor
dart pub get
dart run bin/audio_editor.dart путь/к/песне.mp3
```

Параметры: `--ffmpeg=/путь/к/ffmpeg` (или переменная `AUDIO_EDITOR_FFMPEG`), `-h`.
Нативный бинарник: `dart compile exe bin/audio_editor.dart -o audio_editor`.

Пример сеанса: `1` открыть файл → `2` диапазон `0:30 0:45` → `4` операция `4`
(реверберация), Enter — значения по умолчанию → `3` `все` → `4` `6` (эквалайзер)
`100:4:0.7; 8000:3:0.7` → `6` отменить → `s` сохранить.

Время можно указать как `83.5`, `1:23.5` или `0:01:23.5`, диапазон — как `10 20`,
`10-20` или `1:00 конец`.

## Тесты

```bash
dart analyze
dart test
```

44 теста: модель и команды, каждая операция (по спектру — частоты, гармоники,
усиление полос), движок рендеринга, FLAC без потерь (16/24 бит, 1–3 канала,
повреждённые данные), WAV, разбор MP3-заголовков на синтетических потоках,
сценарии консоли. Если доступен ffmpeg, дополнительно проверяется совместимость:
ffmpeg декодирует наш FLAC в те же сэмплы, наш декодер читает FLAC с LPC от
ffmpeg, MP3 кодируется и декодируется. Без ffmpeg эти 3 теста пропускаются.

## Архитектура

```
lib/
  audio_editor.dart        — публичное API ядра (без UI)
  console.dart             — консольный интерфейс
  src/domain/              — AudioProject, ProjectSnapshot, AudioFragment, TimeRange,
                             AudioTransformation, AudioFileMetadata
  src/commands/            — EditCommand (+ Create/ApplyOperation/Delete/Reset/Toggle),
                             CommandHistory
  src/operations/          — FragmentOperation, OperationParams, ParamSpec,
                             OperationRegistry/Descriptor, 6 встроенных операций
  src/engine/              — AudioEngine (renderProject, applyOperationToBuffer)
  src/codecs/              — AudioCodec, CodecRegistry, ByteStreamReader, BitReader/Writer,
                             flac/ (декодер и кодер на Dart), mp3/ (заголовки, ID3, бэкенд),
                             wav/
  src/io/                  — AudioByteSource, AudioFileService, ExportSettings
  src/app/                 — EditorViewModel (общий для консоли и Flutter)
  src/console/             — AudioEditorApp, EditorScreen
```

### Соответствие UML

| Класс из диаграммы | Реализация |
|---|---|
| `AudioEditorApp.run()`, `EditorScreen.build()` | `console/audio_editor_app.dart`, `console/editor_screen.dart`; во Flutter их заменят виджеты |
| `EditorViewModel` | `app/editor_view_model.dart`: `loadAudioFile`, `selectRange`, `applyOperation`, `undo/redo`, `deleteSelectedFragment`, `resetSelectedFragment`, `exportAudio` |
| `AudioProject` + `ProjectSnapshot` | снимки для отмены (паттерн «Хранитель») |
| `CommandHistory`, `EditCommand` и наследники | паттерн «Команда»; добавлены `CreateFragmentCommand` и `ToggleTransformationCommand`, чтобы отменялось любое действие |
| `FragmentOperation`, `OperationParams` и наследники | операции без состояния; параметры типизированы (`FragmentOperation<SpeedParams>`) |
| `OperationRegistry`, `OperationDescriptor` | регистрация операций по `id` |
| `AudioFileService`, `AudioByteSource`, `CodecRegistry`, `AudioCodec`, `Mp3Codec`, `FlacCodec` | ввод-вывод и кодеки |
| `DecodedAudio`, `AudioBuffer` | PCM в памяти; `AudioBuffer.bytes` из UML — это `toPcmBytes()` / `fromPcmBytes()` |
| `ExportSettings`, `AudioEngine` | настройки сохранения и рендеринг |

### Как устроено редактирование

Правки **неразрушающие**: исходные сэмплы не меняются, у фрагмента хранится
цепочка преобразований (`operationId` + параметры). При сохранении `AudioEngine`
проходит по исходной шкале времени: участки вне фрагментов копирует побайтно,
фрагменты пропускает через их операции по порядку и склеивает результат с
кроссфейдом 5 мс на изменённых стыках (без щелчков). Поэтому фрагменты задаются
во времени исходного трека и не пересекаются, а любая правка отменяется.

«Вырезание» с параметром «удалить выбранный фрагмент = нет» оставляет в треке
только помеченные так фрагменты (обрезка).

### Форматы

- **FLAC** — полностью на Dart: подкадры CONSTANT/VERBATIM/FIXED/LPC, коды
  Райса, все режимы стерео, проверка CRC-8/CRC-16, восстановление после
  повреждённых кадров; кодер — фиксированные предсказатели порядков 0–4,
  подбор разбиения остатка, выбор стереорежима на каждый кадр, MD5 в STREAMINFO.
- **MP3** — заголовки, теги (ID3v2.2/2.3/2.4 с UTF-16/UTF-8, автоопределение
  Windows-1251, ID3v1, APE), все заголовки кадров, Xing/Info/LAME (gapless-
  длительность), VBRI разбираются на Dart. Сжатие и распаковку звука выполняет
  подключаемый `Mp3Backend`; в консольной версии это `FfmpegMp3Backend`
  (потоковая передача через stdin/stdout).
- **WAV** — пример того, как добавить формат.

## Расширение

**Новая операция** — наследник `FragmentOperation<P>` (и `OperationParams`,
если нужны настройки), затем `registry.registerOperation(...)`. Консоль сама
построит запрос параметров по их `ParamSpec`; движок, команды и UI не меняются.
Готовый пример с операциями «Реверс» и «Громкость»:

```bash
dart run example/custom_operation_example.dart песня.mp3
```

**Новый формат** — реализовать `AudioCodec` (`sniff`, `readMetadata`, `decode`,
`encode`) и вызвать `codecRegistry.register(...)`. Образец — `WavCodec`.

## Интеграция с Flutter

Готовое приложение — [`../audio_editor_app`](../audio_editor_app). Ядро не
импортирует Flutter и подключается как path-зависимость; что для этого есть в ядре:

- `EditorViewModel.addListener` — приложение оборачивает его в `ChangeNotifier`;
- `BackgroundRunner` — приложение передаёт `Isolate.run`, и декодирование,
  рендеринг и кодирование идут в фоновом изоляте (кодеки, которым нужен канал
  платформы, сообщают об этом через `supportsBackgroundIsolate`);
- `Waveform` — огибающая для отрисовки волны;
- `ParamSpec` — по этим описаниям строятся экраны параметров любых операций;
- `Mp3Backend` — на телефоне вместо ffmpeg подставляется системный декодер.

## Ограничения

- MP3 открывается и сохраняется только при доступном `Mp3Backend` (в консоли —
  ffmpeg); без него остаются FLAC и WAV, а заголовки MP3 всё равно читаются.
- Ускорение/замедление меняет высоту тона (как скорость плёнки).
- Хвост реверберации обрезается по границе фрагмента.
- FLAC с разрядностью 32 бита не поддерживается (16/24 — да).
