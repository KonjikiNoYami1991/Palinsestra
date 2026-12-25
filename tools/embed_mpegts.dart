// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Rigenera server/lib/src/mpegts_js.dart da third_party/mpegts/mpegts.js: il
// server è un eseguibile solo, senza file accanto. Dalla radice del repository:
//   dart tools/embed_mpegts.dart
import 'dart:convert';
import 'dart:io';

void main() {
  final js = File('third_party/mpegts/mpegts.js').readAsBytesSync();
  final text = base64.encode(GZipCodec(level: 9).encode(js));
  final out = StringBuffer('''
// SPDX-License-Identifier: Apache-2.0
// Generato da tools/embed_mpegts.dart: non modificare a mano.
// mpegts.js, licenza in third_party/mpegts/LICENSE.

/// mpegts.js compresso con gzip, in base64.
const mpegtsJsGz =
''');
  for (var i = 0; i < text.length; i += 100) {
    final end = i + 100 < text.length ? i + 100 : text.length;
    out.writeln("    '${text.substring(i, end)}'${end == text.length ? ';' : ''}");
  }
  File('server/lib/src/mpegts_js.dart').writeAsStringSync('$out');
}
