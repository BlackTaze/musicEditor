import 'package:flutter/services.dart';

/// Проигрыватель для прослушивания результата.
abstract class PreviewPlayer {
  Future<void> play(String path);

  Future<void> stop();

  /// Вызывается, когда трек доиграл до конца.
  set onCompleted(void Function()? callback);
}

/// Проигрывание через `AVAudioPlayer` (канал `audio_editor/player`, код в
/// `ios/Runner/AppDelegate.swift`).
class PlatformPreviewPlayer implements PreviewPlayer {
  PlatformPreviewPlayer({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('audio_editor/player') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'completed') _onCompleted?.call();
    });
  }

  final MethodChannel _channel;
  void Function()? _onCompleted;

  @override
  set onCompleted(void Function()? callback) => _onCompleted = callback;

  @override
  Future<void> play(String path) => _channel.invokeMethod<void>('play', {'path': path});

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}
