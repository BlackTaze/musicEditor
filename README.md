# Аудиоредактор

Аудиоредактор с консольным интерфейсом на Dart и мобильным приложением для iOS. Поддерживает редактирование фрагментов, звуковые эффекты, отмену правок и экспорт аудио.

## Консоль

Из корня репозитория выполните команды ниже. Для работы с MP3 в консоли нужен FFmpeg с `libmp3lame`.

```sh
cd audio_editor
dart pub get
dart run bin/audio_editor.dart
```

[Документация ядра и консоли](audio_editor/README.md)

## Приложение для iOS

Понадобятся macOS, Flutter и Xcode. На iOS можно импортировать MP3, FLAC и WAV, а экспортировать — FLAC и WAV.

```sh
cd audio_editor_app
flutter pub get
flutter run
```

[Документация приложения](audio_editor_app/README.md)
