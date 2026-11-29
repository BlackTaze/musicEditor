/// Ядро мобильного аудиоредактора.
///
/// Не зависит от UI: консоль (`package:audio_editor/console.dart`) и будущий
/// Flutter-интерфейс работают через [EditorViewModel].
library;

export 'src/app/editor_view_model.dart';
export 'src/audio/audio_buffer.dart';
export 'src/audio/decoded_audio.dart';
export 'src/audio/waveform.dart';
export 'src/codecs/audio_codec.dart';
export 'src/codecs/byte_stream_reader.dart';
export 'src/codecs/codec_registry.dart';
export 'src/codecs/flac/flac_codec.dart';
export 'src/codecs/flac/flac_encoder.dart';
export 'src/codecs/mp3/ffmpeg_mp3_backend.dart';
export 'src/codecs/mp3/id3_tags.dart';
export 'src/codecs/mp3/mp3_backend.dart';
export 'src/codecs/mp3/mp3_codec.dart';
export 'src/codecs/mp3/mp3_frame_header.dart';
export 'src/codecs/mp3/mp3_header_scanner.dart';
export 'src/codecs/wav/wav_codec.dart';
export 'src/commands/command_history.dart';
export 'src/commands/commands.dart';
export 'src/commands/edit_command.dart';
export 'src/domain/audio_file_metadata.dart';
export 'src/domain/audio_fragment.dart';
export 'src/domain/audio_project.dart';
export 'src/domain/audio_transformation.dart';
export 'src/domain/time_range.dart';
export 'src/dsp/biquad.dart';
export 'src/dsp/resampler.dart';
export 'src/engine/audio_engine.dart';
export 'src/errors.dart';
export 'src/io/audio_byte_source.dart';
export 'src/io/audio_file_service.dart';
export 'src/io/export_settings.dart';
export 'src/operations/builtin_operations.dart';
export 'src/operations/cut_operation.dart';
export 'src/operations/distortion_operation.dart';
export 'src/operations/duplicate_operation.dart';
export 'src/operations/equalizer_operation.dart';
export 'src/operations/fragment_operation.dart';
export 'src/operations/operation_params.dart';
export 'src/operations/operation_registry.dart';
export 'src/operations/param_spec.dart';
export 'src/operations/reverb_operation.dart';
export 'src/operations/speed_change_operation.dart';
export 'src/util/background.dart';
export 'src/util/paths.dart';
export 'src/util/time_format.dart';
