import '../audio/audio_buffer.dart';
import 'operation_params.dart';

/// Операция над звуком фрагмента — точка расширения редактора.
///
/// Чтобы добавить новую операцию, достаточно унаследоваться от этого класса
/// (и при необходимости от [OperationParams]) и зарегистрировать экземпляр в
/// `OperationRegistry`. Движок, команды и интерфейс менять не нужно.
///
/// Операции не хранят состояния: параметры передаются в [apply].
abstract class FragmentOperation<P extends OperationParams> {
  const FragmentOperation();

  /// Стабильный идентификатор (сохраняется в преобразованиях фрагментов).
  String get id;

  String get displayName;

  String get description => '';

  /// Меняет ли операция длительность фрагмента.
  bool get changesTimeline;

  P createDefaultParams();

  /// Обрабатывает PCM фрагмента и возвращает новый буфер
  /// (частота и число каналов должны сохраниться).
  AudioBuffer apply(AudioBuffer input, P params);

  bool accepts(OperationParams params) => params is P;

  /// Если `true`, при рендеринге остаются только фрагменты с этим
  /// преобразованием, а остальной звук отбрасывается (обрезка трека).
  bool isolatesFragment(P params) => false;

  /// Короткое описание параметров для списка фрагментов.
  String describe(P params) => params.summary();
}
