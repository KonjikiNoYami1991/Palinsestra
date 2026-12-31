// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:storage_core/language.dart';

/// Names Windows reserves for devices, forbidden even with an extension.
final _reserved = RegExp(
  r'^(con|prn|aux|nul|conin\$|conout\$|(com|lpt)[0-9¹²³])[ ]*(\.|$)',
  caseSensitive: false,
);

/// True if Windows does not accept [name] because it is a device name.
bool isReservedFileName(String name) => _reserved.hasMatch(name);

/// [text] turned into a file name (or part of one) valid on every system,
/// Windows and network shares included, whichever one the program runs on.
///
/// It never fails: forbidden characters are replaced or removed, reserved names
/// get a `_` in front, the rest is shortened to [maxBytes] UTF-8 bytes and if
/// nothing is left [fallback] is used.
String safeFileName(String text, {String? fallback, int maxBytes = 120}) {
  String trim(String s) => s.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final clean = trim(
    text
        .replaceAll(RegExp(r'[\s\x00-\x1f\x7f-\x9f]+'), ' ')
        // Invisible signs that change direction or hide.
        .replaceAll(RegExp('[\u200b-\u200f\u202a-\u202e\u2066-\u2069]'), '')
        .replaceAll(RegExp(r' ?[:/\\|] ?'), ' ')
        .replaceAll('"', "'")
        .replaceAll(RegExp('[<>?*]'), '')
        .replaceAll(RegExp(' +'), ' '),
  );
  final whole = isReservedFileName(clean) ? '_$clean' : clean;
  final out = StringBuffer();
  var bytes = 0;
  for (final rune in whole.runes) {
    final c = String.fromCharCode(rune);
    bytes += utf8.encode(c).length;
    if (bytes > maxBytes) break;
    out.write(c);
  }
  final short = trim('$out');
  return short.isEmpty ? fallback ?? tr('unnamed', 'senza nome') : short;
}

/// Creates in [directory] an empty file `<base>.<extension>` that did not exist
/// yet, with ` (2)`, ` (3)`… at the end if needed. Two names that differ only
/// in case count as equal, as on Windows and macOS.
///
/// [base] must have already gone through [safeFileName].
File createFreeFile(String directory, String base, String extension) {
  final dir = Directory(directory)..createSync(recursive: true);
  final used = {
    for (final f in dir.listSync(followLinks: false))
      f.path
          .substring(dir.path.length)
          .toLowerCase()
          .replaceAll(RegExp(r'^[/\\]+'), ''),
  };
  for (var i = 1; ; i++) {
    final name = '$base${i == 1 ? '' : ' ($i)'}.$extension';
    if (used.contains(name.toLowerCase())) continue;
    final file = File('$directory${Platform.pathSeparator}$name');
    try {
      return file..createSync(exclusive: true);
    } on FileSystemException {
      // Created by others at this very moment: move on to the next number.
      if (!file.existsSync()) rethrow;
    }
  }
}
