import 'dart:typed_data';

import '../audio/audio_buffer.dart';
import '../audio/decoded_audio.dart';
import '../domain/audio_file_metadata.dart';
import '../io/audio_byte_source.dart';
import '../io/export_settings.dart';

/// Кодек аудиоформата — точка расширения для поддержки новых форматов.
///
/// Чтобы добавить формат, реализуйте этот класс и зарегистрируйте его в
/// `CodecRegistry`. Пример полной реализации — `WavCodec`.
abstract class AudioCodec {
  const AudioCodec();

  /// Идентификатор формата (`mp3`, `flac`, …).
  String get formatId;

  String get displayName;

  /// Расширения файлов без точки, в нижнем регистре.
  List<String> get extensions;

  bool get canDecode => true;
  bool get canEncode => true;
  bool get isLossy => false;

  /// Допустимые битрейты (кбит/с) для экспорта; пусто — не применимо.
  List<int> get supportedBitrates => const [];

  /// Допустимые разрядности для экспорта; пусто — не применимо.
  List<int> get supportedBitDepths => const [];

  /// Проверка сигнатуры по первым байтам содержимого.
  bool sniff(Uint8List head);

  /// Читает только заголовки и метаданные.
  Future<AudioFileMetadata> readMetadata(AudioByteSource source);

  /// Читает заголовки, затем декодирует аудиоданные в PCM.
  Future<DecodedAudio> decode(AudioByteSource source);

  /// Кодирует PCM в поток байт файла этого формата.
  Stream<Uint8List> encode(AudioBuffer pcm, ExportSettings settings, {AudioFileMetadata? metadata});

  /// Ближайшая допустимая для формата частота дискретизации.
  int conformSampleRate(int sampleRate) => sampleRate;

  /// Допустимое для формата число каналов.
  int conformChannels(int channels) => channels;

  /// `null`, если кодек готов к работе, иначе — причина недоступности.
  Future<String?> checkAvailability({bool forEncoding = false}) async => null;

  /// Можно ли выполнять [decode]/[encode] в фоновом изоляте
  /// (`false` для кодеков, работающих через каналы платформы Flutter).
  bool get supportsBackgroundIsolate => true;
}
