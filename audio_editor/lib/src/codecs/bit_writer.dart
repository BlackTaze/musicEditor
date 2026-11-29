import 'dart:typed_data';

/// Запись битового потока (старший бит первым) в растущий буфер.
class BitWriter {
  BitWriter([int initialCapacity = 1 << 16]) : _buffer = Uint8List(initialCapacity);

  Uint8List _buffer;
  int _length = 0;
  int _acc = 0;
  int _accBits = 0;

  /// Число полностью записанных байт.
  int get lengthInBytes => _length;
  bool get isByteAligned => _accBits == 0;

  /// Записывает младшие [count] бит значения (до 32 бит за вызов).
  void writeBits(int value, int count) {
    if (count == 0) return;
    _acc = (_acc << count) | (value & ((1 << count) - 1));
    _accBits += count;
    while (_accBits >= 8) {
      _accBits -= 8;
      _put((_acc >> _accBits) & 0xFF);
    }
    _acc &= (1 << _accBits) - 1;
  }

  /// Число со знаком в дополнительном коде.
  void writeSigned(int value, int count) => writeBits(value, count);

  /// [zeros] нулей и завершающая единица.
  void writeUnary(int zeros) {
    var remaining = zeros;
    while (remaining >= 31) {
      writeBits(0, 31);
      remaining -= 31;
    }
    writeBits(1, remaining + 1);
  }

  /// Код Райса с zigzag-кодированием знака.
  void writeRice(int value, int k) {
    final unsigned = value >= 0 ? value << 1 : ((-value) << 1) - 1;
    writeUnary(unsigned >> k);
    if (k > 0) writeBits(unsigned, k);
  }

  /// «UTF-8-подобная» запись номера кадра (FLAC).
  void writeUtf8Number(int value) {
    if (value < 0x80) {
      writeBits(value, 8);
      return;
    }
    final length = value < 0x800
        ? 2
        : value < 0x10000
            ? 3
            : value < 0x200000
                ? 4
                : value < 0x4000000
                    ? 5
                    : value < 0x80000000
                        ? 6
                        : 7;
    final prefix = (0xFF << (8 - length)) & 0xFF;
    writeBits(prefix | (value >> (6 * (length - 1))), 8);
    for (var i = length - 2; i >= 0; i--) {
      writeBits(0x80 | ((value >> (6 * i)) & 0x3F), 8);
    }
  }

  void writeBytes(List<int> bytes) {
    if (_accBits == 0) {
      _ensure(bytes.length);
      _buffer.setRange(_length, _length + bytes.length, bytes);
      _length += bytes.length;
    } else {
      for (final b in bytes) {
        writeBits(b, 8);
      }
    }
  }

  void alignToByte() {
    if (_accBits > 0) writeBits(0, 8 - _accBits);
  }

  /// Представление уже записанных байт (без копирования).
  Uint8List view(int start, int end) => Uint8List.sublistView(_buffer, start, end);

  /// Забирает записанные байты и очищает буфер.
  Uint8List takeBytes() {
    if (_accBits != 0) throw StateError('Битовый поток не выровнен по байту');
    final result = Uint8List.fromList(Uint8List.sublistView(_buffer, 0, _length));
    _length = 0;
    return result;
  }

  void _put(int byte) {
    if (_length == _buffer.length) _ensure(1);
    _buffer[_length++] = byte;
  }

  void _ensure(int extra) {
    if (_length + extra <= _buffer.length) return;
    var capacity = _buffer.length * 2;
    while (capacity < _length + extra) {
      capacity *= 2;
    }
    _buffer = Uint8List(capacity)..setRange(0, _length, _buffer);
  }
}
