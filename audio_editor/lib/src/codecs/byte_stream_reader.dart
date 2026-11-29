import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../errors.dart';

/// Последовательное асинхронное чтение потока байт с буферизацией.
///
/// Кодеки читают через него сначала заголовки (точное число байт),
/// а потом аудиоданные — без загрузки всего файла в память целиком.
class ByteStreamReader {
  ByteStreamReader(Stream<Uint8List> stream) : _source = StreamIterator(stream);

  final StreamIterator<Uint8List> _source;
  Uint8List _buffer = Uint8List(0);
  int _offset = 0;
  int _position = 0;
  bool _exhausted = false;

  /// Абсолютная позиция следующего байта в потоке.
  int get position => _position;

  /// Сколько байт уже в буфере.
  int get available => _buffer.length - _offset;

  /// Поток закончился (больше данных не будет, кроме уже буферизованных).
  bool get isExhausted => _exhausted;

  /// Буферизованные, но ещё не прочитанные байты.
  Uint8List get buffered => Uint8List.sublistView(_buffer, _offset);

  /// Гарантирует наличие [count] байт в буфере; `false`, если поток кончился раньше.
  Future<bool> ensure(int count) async {
    while (available < count) {
      if (!await _pull()) return false;
    }
    return true;
  }

  Uint8List peek(int count) {
    if (count > available) throw StateError('Недостаточно данных в буфере');
    return Uint8List.sublistView(_buffer, _offset, _offset + count);
  }

  void consume(int count) {
    RangeError.checkValueInInterval(count, 0, available, 'count');
    _offset += count;
    _position += count;
  }

  /// Ровно [count] байт; иначе [CorruptedAudioException].
  Future<Uint8List> read(int count) async {
    final data = await readUpTo(count);
    if (data.length < count) {
      throw CorruptedAudioException('Неожиданный конец файла: нужно $count байт, прочитано ${data.length}');
    }
    return data;
  }

  /// До [count] байт (меньше, если поток закончился).
  Future<Uint8List> readUpTo(int count) async {
    if (count <= available) {
      final result = Uint8List.fromList(Uint8List.sublistView(_buffer, _offset, _offset + count));
      consume(count);
      return result;
    }
    final builder = BytesBuilder(copy: false);
    var remaining = count;
    while (remaining > 0) {
      if (available == 0 && !await _pull()) break;
      final n = math.min(remaining, available);
      builder.add(Uint8List.fromList(Uint8List.sublistView(_buffer, _offset, _offset + n)));
      consume(n);
      remaining -= n;
    }
    return builder.takeBytes();
  }

  /// Всё до конца потока.
  Future<Uint8List> readToEnd() async {
    final builder = BytesBuilder(copy: false);
    while (available > 0 || await _pull()) {
      builder.add(Uint8List.fromList(buffered));
      consume(available);
    }
    return builder.takeBytes();
  }

  /// Пропускает до [count] байт и возвращает, сколько удалось пропустить.
  Future<int> skipUpTo(int count) async {
    var remaining = count;
    while (remaining > 0) {
      if (available == 0 && !await _pull()) break;
      final n = math.min(remaining, available);
      consume(n);
      remaining -= n;
    }
    return count - remaining;
  }

  Future<void> skip(int count) async {
    final skipped = await skipUpTo(count);
    if (skipped < count) {
      throw const CorruptedAudioException('Неожиданный конец файла');
    }
  }

  Future<void> cancel() async {
    await _source.cancel();
  }

  Future<bool> _pull() async {
    if (_exhausted) return false;
    while (await _source.moveNext()) {
      final chunk = _source.current;
      if (chunk.isEmpty) continue;
      if (available == 0) {
        _buffer = chunk;
      } else {
        final merged = Uint8List(available + chunk.length)
          ..setRange(0, available, _buffer, _offset)
          ..setRange(available, available + chunk.length, chunk);
        _buffer = merged;
      }
      _offset = 0;
      return true;
    }
    _exhausted = true;
    return false;
  }
}
