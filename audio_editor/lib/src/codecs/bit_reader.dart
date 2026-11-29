import 'dart:typed_data';

/// Сигнал «данных в буфере не хватило» — декодер дочитает поток и повторит.
class BitReaderUnderflow implements Exception {
  const BitReaderUnderflow();
}

/// Чтение битового потока (старший бит первым), как требует FLAC.
class BitReader {
  BitReader(this._data, [int offset = 0]) : _byte = offset;

  final Uint8List _data;
  int _byte;
  int _bit = 0;

  /// Позиция в байтах (точная, если поток выровнен по байту).
  int get bytePosition => _byte;
  bool get isByteAligned => _bit == 0;

  int readBits(int count) {
    var result = 0;
    var remaining = count;
    final data = _data;
    while (remaining > 0) {
      if (_byte >= data.length) throw const BitReaderUnderflow();
      final availableBits = 8 - _bit;
      final current = data[_byte] & (0xFF >> _bit);
      if (remaining >= availableBits) {
        result = (result << availableBits) | current;
        remaining -= availableBits;
        _bit = 0;
        _byte++;
      } else {
        result = (result << remaining) | (current >> (availableBits - remaining));
        _bit += remaining;
        remaining = 0;
      }
    }
    return result;
  }

  /// Целое со знаком в дополнительном коде.
  int readSigned(int count) {
    if (count == 0) return 0;
    final value = readBits(count);
    return (value & (1 << (count - 1))) != 0 ? value - (1 << count) : value;
  }

  /// Унарный код: число нулей до первой единицы.
  int readUnary() {
    var count = 0;
    final data = _data;
    while (true) {
      if (_byte >= data.length) throw const BitReaderUnderflow();
      final current = (data[_byte] << _bit) & 0xFF;
      if (current == 0) {
        count += 8 - _bit;
        _bit = 0;
        _byte++;
        continue;
      }
      final zeros = _leadingZeros[current];
      count += zeros;
      _bit += zeros + 1;
      if (_bit == 8) {
        _bit = 0;
        _byte++;
      }
      return count;
    }
  }

  /// Код Райса с параметром [k] и zigzag-декодированием знака.
  int readRice(int k) {
    final quotient = readUnary();
    final unsigned = k == 0 ? quotient : (quotient << k) | readBits(k);
    return (unsigned >> 1) ^ -(unsigned & 1);
  }

  void alignToByte() {
    if (_bit != 0) {
      _bit = 0;
      _byte++;
    }
  }

  /// Число в «UTF-8-подобной» кодировке (номер кадра/сэмпла во FLAC).
  int readUtf8Number() {
    final first = readBits(8);
    if (first < 0x80) return first;
    var length = 0;
    while (length < 8 && (first & (0x80 >> length)) != 0) {
      length++;
    }
    if (length < 2 || length > 7) throw const FormatException('Неверный UTF-8-код номера кадра');
    var value = length == 7 ? 0 : first & (0xFF >> (length + 1));
    for (var i = 1; i < length; i++) {
      final next = readBits(8);
      if ((next & 0xC0) != 0x80) throw const FormatException('Неверный UTF-8-код номера кадра');
      value = (value << 6) | (next & 0x3F);
    }
    return value;
  }

  static final Uint8List _leadingZeros = () {
    final table = Uint8List(256);
    table[0] = 8;
    for (var i = 1; i < 256; i++) {
      var n = 0;
      while ((i & (0x80 >> n)) == 0) {
        n++;
      }
      table[i] = n;
    }
    return table;
  }();
}
