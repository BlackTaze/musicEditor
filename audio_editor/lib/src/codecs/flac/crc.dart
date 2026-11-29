import 'dart:typed_data';

/// Контрольные суммы FLAC: CRC-8 (полином 0x07) заголовка кадра
/// и CRC-16 (полином 0x8005) всего кадра.
class FlacCrc {
  static final Uint8List _crc8Table = () {
    final table = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      var c = i;
      for (var j = 0; j < 8; j++) {
        c = (c & 0x80) != 0 ? ((c << 1) ^ 0x07) & 0xFF : (c << 1) & 0xFF;
      }
      table[i] = c;
    }
    return table;
  }();

  static final Uint16List _crc16Table = () {
    final table = Uint16List(256);
    for (var i = 0; i < 256; i++) {
      var c = i << 8;
      for (var j = 0; j < 8; j++) {
        c = (c & 0x8000) != 0 ? ((c << 1) ^ 0x8005) & 0xFFFF : (c << 1) & 0xFFFF;
      }
      table[i] = c;
    }
    return table;
  }();

  static int crc8(Uint8List data, [int start = 0, int? end]) {
    var crc = 0;
    final stop = end ?? data.length;
    for (var i = start; i < stop; i++) {
      crc = _crc8Table[crc ^ data[i]];
    }
    return crc;
  }

  static int crc16(Uint8List data, [int start = 0, int? end]) {
    var crc = 0;
    final stop = end ?? data.length;
    for (var i = start; i < stop; i++) {
      crc = ((crc << 8) & 0xFFFF) ^ _crc16Table[(crc >> 8) ^ data[i]];
    }
    return crc;
  }
}
