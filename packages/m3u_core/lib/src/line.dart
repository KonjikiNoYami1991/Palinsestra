// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// A line of the file, with its original terminator.
///
/// [text] never contains `\r` or `\n`; [eol] is `\n`, `\r\n`, `\r` or the empty
/// string (last line without a line break).
class M3uLine {
  M3uLine(this.text, [this.eol = '\n']);

  String text;
  String eol;

  /// Kind of line, derived from the text.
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

  /// Name of the directive in upper case (e.g. `EXTINF`, `KODIPROP`), or `null`
  /// if the line does not begin with `#`.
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

  /// Text after the directive's first `:` (e.g. the value of `#EXTGRP:`).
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
