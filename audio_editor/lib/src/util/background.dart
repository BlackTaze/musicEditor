import 'dart:async';

/// Запуск тяжёлой задачи (декодирование, рендеринг, кодирование).
///
/// Консоль выполняет задачи в текущем изоляте ([runInCurrentIsolate]);
/// Flutter-приложение передаёт `Isolate.run`, чтобы интерфейс не замирал.
/// Задача не должна захватывать объекты, которые нельзя передать в другой
/// изолят (виджеты, каналы платформы).
typedef BackgroundRunner = Future<R> Function<R>(FutureOr<R> Function() task);

Future<R> runInCurrentIsolate<R>(FutureOr<R> Function() task) async => task();
