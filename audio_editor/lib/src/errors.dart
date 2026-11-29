/// Исключения аудиоредактора. Сообщения рассчитаны на показ пользователю.
library;

class AudioEditorException implements Exception {
  const AudioEditorException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Формат файла не поддерживается (нет подходящего кодека).
class UnsupportedFormatException extends AudioEditorException {
  const UnsupportedFormatException(super.message, [super.cause]);
}

/// Файл повреждён или не соответствует спецификации формата.
class CorruptedAudioException extends AudioEditorException {
  const CorruptedAudioException(super.message, [super.cause]);
}

/// Кодек зарегистрирован, но его внешний бэкенд недоступен
/// (например, не установлен ffmpeg для MP3).
class CodecUnavailableException extends AudioEditorException {
  const CodecUnavailableException(super.message, [super.cause]);
}

/// Действие невозможно в текущем состоянии редактора.
class EditorStateException extends AudioEditorException {
  const EditorStateException(super.message, [super.cause]);
}

/// Человекочитаемый текст ошибки.
String describeError(Object error) {
  if (error is AudioEditorException) return error.message;
  if (error is ArgumentError) return '${error.message}';
  if (error is FormatException) return error.message;
  return error.toString();
}
