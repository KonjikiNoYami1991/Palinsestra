// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

/// Nomi che Windows riserva ai dispositivi, vietati anche con un'estensione.
final _reserved = RegExp(
  r'^(con|prn|aux|nul|conin\$|conout\$|(com|lpt)[0-9¹²³])[ ]*(\.|$)',
  caseSensitive: false,
);

/// Vero se Windows non accetta [name] perché è il nome di un dispositivo.
bool isReservedFileName(String name) => _reserved.hasMatch(name);

/// [text] trasformato in un nome di file (o in una sua parte) valido su ogni
/// sistema, Windows e condivisioni di rete compresi, qualunque sia quello su
/// cui gira il programma.
///
/// Non fallisce mai: i caratteri vietati si sostituiscono o si tolgono, i nomi
/// riservati prendono un `_` davanti, il resto si accorcia a [maxBytes] byte
/// UTF-8 e se non rimane niente si usa [fallback].
String safeFileName(
  String text, {
  String fallback = 'senza nome',
  int maxBytes = 120,
}) {
  String trim(String s) => s.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final clean = trim(
    text
        .replaceAll(RegExp(r'[\s\x00-\x1f\x7f-\x9f]+'), ' ')
        // Segni invisibili che cambiano la direzione o si nascondono.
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
  return short.isEmpty ? fallback : short;
}

/// Crea in [directory] un file vuoto `<base>.<extension>` che non esisteva
/// ancora, con ` (2)`, ` (3)`… in fondo se serve. Due nomi che differiscono
/// solo per le maiuscole contano come uguali, come su Windows e macOS.
///
/// [base] dev'essere già passato da [safeFileName].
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
      // Creato da altri in questo momento: si passa al prossimo numero.
      if (!file.existsSync()) rethrow;
    }
  }
}
