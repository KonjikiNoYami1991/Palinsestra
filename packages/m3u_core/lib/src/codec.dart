// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:typed_data';

import 'line.dart';

/// Text encoding detected in an M3U file.
enum M3uEncoding {
  /// Valid UTF-8 (the normal case).
  utf8,

  /// Fallback for bytes that are not valid UTF-8: Latin-1 maps every byte to a
  /// character and back, so the round trip stays exact.
  latin1,

  /// UTF-16 little endian, recognised only by the `FF FE` BOM.
  utf16le,

  /// UTF-16 big endian, recognised only by the `FE FF` BOM.
  utf16be,
}

const _bom = [0xEF, 0xBB, 0xBF];
const _bomLe = [0xFF, 0xFE];
const _bomBe = [0xFE, 0xFF];

/// Result of decoding the raw bytes.
class DecodedText {
  const DecodedText(this.text, {required this.hasBom, required this.encoding});

  final String text;
  final bool hasBom;
  final M3uEncoding encoding;
}

/// Decodes the bytes without losing information.
///
/// With a UTF-16 BOM (`FF FE` or `FE FF`) and an even number of bytes it reads
/// UTF-16: each pair of bytes becomes a code unit of the string, so even
/// unpaired surrogates come back identical. Otherwise it tries UTF-8 and checks
/// that re-encoding gives the same bytes; if not it falls back on Latin-1, which
/// is always reversible.
DecodedText decodeBytes(List<int> bytes) {
  final utf16 = _decodeUtf16(bytes);
  if (utf16 != null) return utf16;
  final hasBom = bytes.length >= 3 &&
      bytes[0] == _bom[0] &&
      bytes[1] == _bom[1] &&
      bytes[2] == _bom[2];
  final body = hasBom ? bytes.sublist(3) : bytes;

  try {
    final text = const Utf8Decoder(allowMalformed: false).convert(body);
    if (_sameBytes(utf8.encode(text), body)) {
      return DecodedText(text, hasBom: hasBom, encoding: M3uEncoding.utf8);
    }
  } on FormatException {
    // It is not valid UTF-8: move on to the fallback.
  }
  return DecodedText(
    latin1.decode(body),
    hasBom: hasBom,
    encoding: M3uEncoding.latin1,
  );
}

/// Encodes the text in the given encoding, with BOM if requested.
///
/// For UTF-16 the BOM is that of the encoding (`FF FE` or `FE FF`). Throws
/// [ArgumentError] if the text cannot be represented in Latin-1.
List<int> encodeText(String text,
    {required bool hasBom, required M3uEncoding encoding}) {
  final (body, bom) = switch (encoding) {
    M3uEncoding.utf8 => (utf8.encode(text), _bom),
    M3uEncoding.latin1 => (latin1.encode(text), _bom),
    M3uEncoding.utf16le => (_encodeUtf16(text, littleEndian: true), _bomLe),
    M3uEncoding.utf16be => (_encodeUtf16(text, littleEndian: false), _bomBe),
  };
  return hasBom ? [...bom, ...body] : body;
}

DecodedText? _decodeUtf16(List<int> bytes) {
  if (bytes.length < 2 || bytes.length.isOdd) return null;
  final bool little;
  if (bytes[0] == _bomLe[0] && bytes[1] == _bomLe[1]) {
    little = true;
  } else if (bytes[0] == _bomBe[0] && bytes[1] == _bomBe[1]) {
    little = false;
  } else {
    return null;
  }
  final units = List<int>.filled((bytes.length - 2) ~/ 2, 0);
  for (var i = 0; i < units.length; i++) {
    final a = bytes[2 + i * 2];
    final b = bytes[3 + i * 2];
    units[i] = little ? a | (b << 8) : (a << 8) | b;
  }
  return DecodedText(
    String.fromCharCodes(units),
    hasBom: true,
    encoding: little ? M3uEncoding.utf16le : M3uEncoding.utf16be,
  );
}

List<int> _encodeUtf16(String text, {required bool littleEndian}) {
  final units = text.codeUnits;
  final out = Uint8List(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    out[i * 2] = littleEndian ? u & 0xFF : u >> 8;
    out[i * 2 + 1] = littleEndian ? u >> 8 : u & 0xFF;
  }
  return out;
}

/// `true` if the text can be encoded in Latin-1.
bool isLatin1Encodable(String text) {
  for (final unit in text.codeUnits) {
    if (unit > 0xFF) return false;
  }
  return true;
}

/// Splits the text into lines keeping each one's terminator (`\n`, `\r\n`, `\r`
/// or none for the last line).
List<M3uLine> splitLines(String text) {
  final lines = <M3uLine>[];
  var start = 0;
  var i = 0;
  while (i < text.length) {
    final c = text.codeUnitAt(i);
    if (c == 0x0A) {
      lines.add(M3uLine(text.substring(start, i), '\n'));
      i++;
      start = i;
    } else if (c == 0x0D) {
      if (i + 1 < text.length && text.codeUnitAt(i + 1) == 0x0A) {
        lines.add(M3uLine(text.substring(start, i), '\r\n'));
        i += 2;
      } else {
        lines.add(M3uLine(text.substring(start, i), '\r'));
        i++;
      }
      start = i;
    } else {
      i++;
    }
  }
  if (start < text.length) {
    lines.add(M3uLine(text.substring(start), ''));
  }
  return lines;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
