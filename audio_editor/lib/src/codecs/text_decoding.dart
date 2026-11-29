/// Декодирование текстовых полей тегов.
library;

import 'dart:convert';

/// Однобайтовый текст: ISO-8859-1 по спецификации, но многие русские файлы
/// записаны в Windows-1251. Если «высоких» байт больше, чем латинских букв,
/// считаем текст кириллицей в cp1251.
String decodeSingleByteText(List<int> bytes) {
  var high = 0, latin = 0;
  for (final b in bytes) {
    if (b >= 0xC0 || b == 0xA8 || b == 0xB8) {
      high++;
    } else if ((b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)) {
      latin++;
    }
  }
  if (high >= 2 && high > latin) return decodeCp1251(bytes);
  return String.fromCharCodes(bytes);
}

String decodeCp1251(List<int> bytes) {
  final codes = <int>[];
  for (final b in bytes) {
    if (b < 0x80) {
      codes.add(b);
    } else if (b >= 0xC0) {
      codes.add(0x0410 + (b - 0xC0));
    } else {
      codes.add(_cp1251High[b - 0x80]);
    }
  }
  return String.fromCharCodes(codes);
}

/// UTF-16 с BOM (или без него — тогда порядок байт задаёт [bigEndian]).
String decodeUtf16(List<int> bytes, {bool bigEndian = false}) {
  var start = 0;
  var be = bigEndian;
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      be = false;
      start = 2;
    } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      be = true;
      start = 2;
    }
  }
  final units = <int>[];
  for (var i = start; i + 1 < bytes.length; i += 2) {
    units.add(be ? (bytes[i] << 8) | bytes[i + 1] : bytes[i] | (bytes[i + 1] << 8));
  }
  return String.fromCharCodes(units);
}

/// UTF-8, а при ошибках декодирования — однобайтовая кодировка.
String decodeUtf8OrSingleByte(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return decodeSingleByteText(bytes);
  }
}

const _cp1251High = [
  0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
  0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
  0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
  0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
  0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
  0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
];
