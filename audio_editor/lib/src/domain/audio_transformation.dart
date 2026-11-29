import '../operations/operation_params.dart';

/// Преобразование, применённое к фрагменту: ссылка на операцию по `id`
/// и параметры, с которыми её нужно выполнить при рендеринге.
///
/// Объект неизменяемый — это упрощает снимки состояния для отмены действий.
class AudioTransformation {
  const AudioTransformation({
    required this.operationId,
    required this.params,
    this.enabled = true,
  });

  final String operationId;
  final OperationParams params;
  final bool enabled;

  AudioTransformation copyWith({OperationParams? params, bool? enabled}) => AudioTransformation(
        operationId: operationId,
        params: params ?? this.params,
        enabled: enabled ?? this.enabled,
      );
}
