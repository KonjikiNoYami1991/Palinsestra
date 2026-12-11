// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Una riga del file, con il suo terminatore originale.
///
/// [text] non contiene mai `\r` o `\n`; [eol] è `\n`, `\r\n`, `\r` oppure
/// stringa vuota (ultima riga senza a capo).
class M3uLine {
  M3uLine(this.text, [this.eol = '\n']);

  String text;
  String eol;

  /// Tipo di riga, ricavato dal testo.
  M3uLineKind get kind {
    final t = text.trimLeft();
    if (t.isEmpty) return M3uLineKind.blank;
    if (t.startsWith('#')) {
      return t.length >= 4 && t.substring(1, 4).toUpperCase() == 'EXT'
          ? M3uLineKind.directive
          : M3uLineKind.comment;
    }
    return M3uLineKind.uri;
  }

  /// Nome della direttiva in maiuscolo (es. `EXTINF`, `KODIPROP`), oppure
  /// `null` se la riga non inizia con `#`.
  String? get directiveName {
    final t = text.trimLeft();
    if (!t.startsWith('#')) return null;
    var end = 1;
    while (end < t.length) {
      final c = t[end];
      if (c == ':' || c == ' ' || c == '\t') break;
      end++;
    }
    return t.substring(1, end).toUpperCase();
  }

  /// Testo dopo il primo `:` della direttiva (es. il valore di `#EXTGRP:`).
  String? get directiveValue {
    if (directiveName == null) return null;
    final idx = text.indexOf(':');
    return idx < 0 ? null : text.substring(idx + 1);
  }

  String get raw => '$text$eol';

  @override
  String toString() => text;
}

enum M3uLineKind { blank, comment, directive, uri }
