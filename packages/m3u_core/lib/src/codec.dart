// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:typed_data';

import 'line.dart';

/// Codifica di testo rilevata in un file M3U.
enum M3uEncoding {
  /// UTF-8 valido (il caso normale).
  utf8,

  /// Fallback per byte non UTF-8 validi: Latin-1 mappa ogni byte su un
  /// carattere e viceversa, quindi il round-trip resta esatto.
  latin1,

  /// UTF-16 little endian, riconosciuto solo dal BOM `FF FE`.
  utf16le,

  /// UTF-16 big endian, riconosciuto solo dal BOM `FE FF`.
  utf16be,
}

const _bom = [0xEF, 0xBB, 0xBF];
const _bomLe = [0xFF, 0xFE];
const _bomBe = [0xFE, 0xFF];

/// Risultato della decodifica dei byte grezzi.
class DecodedText {
  const DecodedText(this.text, {required this.hasBom, required this.encoding});

  final String text;
  final bool hasBom;
  final M3uEncoding encoding;
}

/// Decodifica i byte senza perdere informazioni.
///
/// Con un BOM UTF-16 (`FF FE` o `FE FF`) e un numero pari di byte legge
/// UTF-16: ogni coppia di byte diventa un'unità di codice della stringa, quindi
/// anche i surrogati spaiati tornano identici. Altrimenti prova UTF-8 e verifica
/// che la ricodifica dia gli stessi byte; se no ricade su Latin-1, che è sempre
/// reversibile.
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
    // Non è UTF-8 valido: si passa al fallback.
  }
  return DecodedText(
    latin1.decode(body),
    hasBom: hasBom,
    encoding: M3uEncoding.latin1,
  );
}

/// Codifica il testo nella codifica indicata, con BOM se richiesto.
///
/// Per UTF-16 il BOM è quello della codifica (`FF FE` o `FE FF`).
/// Lancia [ArgumentError] se il testo non è rappresentabile in Latin-1.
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

/// `true` se il testo è codificabile in Latin-1.
bool isLatin1Encodable(String text) {
  for (final unit in text.codeUnits) {
    if (unit > 0xFF) return false;
  }
  return true;
}

/// Divide il testo in righe conservando il terminatore di ciascuna
/// (`\n`, `\r\n`, `\r` o nessuno per l'ultima riga).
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
