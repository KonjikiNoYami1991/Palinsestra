// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Il server è un eseguibile solo, senza file accanto: l'interfaccia per le TV
// (tv/ui/) e mpegts.js (third_party/mpegts/) ci entrano come costanti. Da
// lanciare dopo ogni modifica, dalla radice del repository. Allo stesso modo la
// pagina per gestire le playlist da fuori (tv/remote/) entra nell'app e nel server.
//   dart tools/embed_tv.dart
import 'dart:convert';
import 'dart:io';

void main() {
  final page = StringBuffer('''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in tv/ui/.

/// Interfaccia per le TV, servita su `/tv`.
library;
''');
  for (final (name, file) in [
    ('tvHtml', 'index.html'),
    ('tvCss', 'tv.css'),
    ('tvJs', 'tv.js'),
    ('tvExtraJs', 'extra.js'),
    ('tvGuideJs', 'guide.js'),
    ('tvProbeJs', 'probe.js'),
    ('tvQrJs', 'qr.js'),
    ('tvInfoJs', 'info.js'),
  ]) {
    final text = File('tv/ui/$file').readAsStringSync();
    if (text.contains("'''")) throw StateError("$file contiene '''");
    page.write("\nconst $name = r'''\n$text''';\n");
  }
  File('server/lib/src/tv_page.dart').writeAsStringSync('$page');

  final remote = StringBuffer('''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in tv/remote/.

/// Pagina per gestire le playlist da un altro dispositivo.
library;
''');
  for (final (name, file) in [
    ('remoteHtml', 'index.html'),
    ('remoteCss', 'remote.css'),
    ('remoteJs', 'remote.js'),
  ]) {
    final text = File('tv/remote/$file').readAsStringSync();
    if (text.contains("'''")) throw StateError("$file contiene '''");
    remote.write("\nconst $name = r'''\n$text''';\n");
  }
  File('packages/backend_core/lib/src/remote_page.dart').writeAsStringSync('$remote');

  final lcn = StringBuffer('''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in data/lcn/.

/// Numeri dei canali del digitale terrestre, in JSON: paese → tabella.
library;

const lcnData = {
''');
  final index =
      jsonDecode(File('data/lcn/index.json').readAsStringSync()) as Map;
  for (final country in index['countries'] as List) {
    final code = (country as Map)['code'] as String;
    // Compatta: non si legge da qui.
    final text = jsonEncode(
      jsonDecode(File('data/lcn/$code.json').readAsStringSync()),
    );
    if (text.contains("'''")) throw StateError("$code contiene '''");
    lcn.write("  '$code': r'''$text''',\n");
  }
  lcn.write('};\n');
  // I paesi senza numerazione: si dice perché, invece di tacerli.
  final none = jsonEncode(index['unnumbered'] ?? const []);
  if (none.contains("'''")) throw StateError("unnumbered contiene '''");
  lcn.write("\nconst lcnUnnumbered =\n    r'''$none''';\n");
  File('packages/backend_core/lib/src/lcn_data.dart').writeAsStringSync('$lcn');

  final js = File('third_party/mpegts/mpegts.js').readAsBytesSync();
  final text = base64.encode(GZipCodec(level: 9).encode(js));
  final out = StringBuffer('''
// SPDX-License-Identifier: Apache-2.0
// Generato da tools/embed_tv.dart: non modificare a mano.
// mpegts.js, licenza in third_party/mpegts/LICENSE.

/// mpegts.js compresso con gzip, in base64.
const mpegtsJsGz =
''');
  for (var i = 0; i < text.length; i += 100) {
    final end = i + 100 < text.length ? i + 100 : text.length;
    out.writeln(
      "    '${text.substring(i, end)}'${end == text.length ? ';' : ''}",
    );
  }
  File('server/lib/src/mpegts_js.dart').writeAsStringSync('$out');
}
