import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Mp3Decoder") {
      Mp3Decoder.register(with: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreviewPlayer") {
      PreviewPlayer.shared.register(with: registrar.messenger())
    }
  }
}

/// Декодирование MP3 системным декодером iOS для `PlatformMp3Backend`.
///
/// Канал `audio_editor/mp3`, метод `decode` с аргументами `path`, `sampleRate`,
/// `channels`. PCM (float32 little-endian, каналы чередуются) пишется во
/// временный файл, в Dart возвращаются `pcmPath`, `sampleRate`, `channels`, `frames`.
enum Mp3Decoder {
  static let channelName = "audio_editor/mp3"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "decode" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
        result(FlutterError(code: "bad_args", message: "Не передан путь к файлу", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let output = try decode(path: path)
          DispatchQueue.main.async { result(output) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "decode_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  static func decode(path: String) throws -> [String: Any] {
    let file = try AVAudioFile(
      forReading: URL(fileURLWithPath: path),
      commonFormat: .pcmFormatFloat32,
      interleaved: true
    )
    let format = file.processingFormat
    let channels = Int(format.channelCount)
    let output = FileManager.default.temporaryDirectory
      .appendingPathComponent("pcm_\(UUID().uuidString).f32")
    guard FileManager.default.createFile(atPath: output.path, contents: nil) else {
      throw NSError(domain: "Mp3Decoder", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Не удалось создать временный файл"])
    }
    let handle = try FileHandle(forWritingTo: output)
    defer { try? handle.close() }

    let capacity: AVAudioFrameCount = 65_536
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
      throw NSError(domain: "Mp3Decoder", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Не удалось выделить буфер PCM"])
    }
    var frames: Int64 = 0
    while file.framePosition < file.length {
      try file.read(into: buffer, frameCount: capacity)
      if buffer.frameLength == 0 { break }
      guard let samples = buffer.floatChannelData else {
        throw NSError(domain: "Mp3Decoder", code: 3,
                      userInfo: [NSLocalizedDescriptionKey: "Декодер не вернул сэмплы"])
      }
      // В чередующемся формате все каналы лежат в первом буфере.
      let byteCount = Int(buffer.frameLength) * channels * MemoryLayout<Float>.size
      try handle.write(contentsOf: Data(bytes: samples[0], count: byteCount))
      frames += Int64(buffer.frameLength)
    }
    return [
      "pcmPath": output.path,
      "sampleRate": Int(format.sampleRate),
      "channels": channels,
      "frames": frames,
    ]
  }
}

/// Прослушивание результата: проигрывает WAV, собранный ядром на Dart.
///
/// Канал `audio_editor/player`: методы `play` (аргумент `path`) и `stop`;
/// по окончании воспроизведения в Dart вызывается метод `completed`.
final class PreviewPlayer: NSObject, AVAudioPlayerDelegate {
  static let shared = PreviewPlayer()

  private var player: AVAudioPlayer?
  private var channel: FlutterMethodChannel?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "audio_editor/player", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "play":
        guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
          result(FlutterError(code: "bad_args", message: "Не передан путь к файлу", details: nil))
          return
        }
        do {
          try self.play(path: path)
          result(nil)
        } catch {
          result(FlutterError(code: "play_failed", message: error.localizedDescription, details: nil))
        }
      case "stop":
        self.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func play(path: String) throws {
    stop()
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playback, mode: .default)
    try session.setActive(true)
    let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
    player.delegate = self
    player.prepareToPlay()
    guard player.play() else {
      throw NSError(domain: "PreviewPlayer", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Не удалось начать воспроизведение"])
    }
    self.player = player
  }

  func stop() {
    player?.stop()
    player = nil
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    self.player = nil
    channel?.invokeMethod("completed", arguments: nil)
  }
}
