// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'line.dart';

/// Codifica di testo rilevata in un file M3U.
enum M3uEncoding {
  /// UTF-8 valido (il caso normale).
  utf8,

  /// Fallback per byte non UTF-8 validi: Latin-1 mappa ogni byte su un
  /// carattere e viceversa, quindi il round-trip resta esatto.
  latin1,
}

const _bom = [0xEF, 0xBB, 0xBF];

/// Risultato della decodifica dei byte grezzi.
class DecodedText {
  const DecodedText(this.text, {required this.hasBom, required this.encoding});

  final String text;
  final bool hasBom;
  final M3uEncoding encoding;
}

/// Decodifica i byte senza perdere informazioni.
///
/// Prova UTF-8 e verifica che la ricodifica dia gli stessi byte; altrimenti
/// ricade su Latin-1, che è sempre reversibile.
DecodedText decodeBytes(List<int> bytes) {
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
/// Lancia [ArgumentError] se il testo non è rappresentabile in Latin-1.
List<int> encodeText(String text,
    {required bool hasBom, required M3uEncoding encoding}) {
  final body = switch (encoding) {
    M3uEncoding.utf8 => utf8.encode(text),
    M3uEncoding.latin1 => latin1.encode(text),
  };
  return hasBom ? [..._bom, ...body] : body;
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
