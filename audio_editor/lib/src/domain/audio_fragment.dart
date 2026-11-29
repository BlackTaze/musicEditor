import 'audio_transformation.dart';
import 'time_range.dart';

/// Фрагмент трека, выбранный пользователем, и цепочка его преобразований.
///
/// Редактирование неразрушающее: исходные сэмплы не меняются, преобразования
/// применяются по порядку при рендеринге ([AudioEngine.renderProject]).
class AudioFragment {
  AudioFragment({
    required this.id,
    required this.range,
    List<AudioTransformation>? transformations,
    this.isSelected = false,
  }) : transformations = transformations ?? <AudioTransformation>[];

  final String id;
  final TimeRange range;
  final List<AudioTransformation> transformations;
  bool isSelected;

  bool get hasActiveTransformations => transformations.any((t) => t.enabled);

  /// Глубокая копия (преобразования неизменяемы, поэтому копируется список).
  AudioFragment copy() => AudioFragment(
        id: id,
        range: range,
        transformations: List.of(transformations),
        isSelected: isSelected,
      );
}
