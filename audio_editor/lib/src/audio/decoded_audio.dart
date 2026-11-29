import '../domain/audio_file_metadata.dart';
import 'audio_buffer.dart';

/// Результат декодирования: метаданные из заголовков и PCM-сэмплы.
class DecodedAudio {
  const DecodedAudio({required this.metadata, required this.pcm});

  final AudioFileMetadata metadata;
  final AudioBuffer pcm;
}
