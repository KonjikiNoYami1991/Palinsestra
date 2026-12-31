// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The server is a single executable, without files next to it: the TV interface
// (tv/ui/) and mpegts.js (third_party/mpegts/) go into it as constants. To be run
// after every change, from the root of the repository. In the same way the page for
// managing the playlists from outside (tv/remote/) goes into the app and the
// server.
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

  final web = StringBuffer('''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in server/web/.

/// Le pagine del server: per guardare dal browser (`/`) e per amministrare
/// (`/admin`).
library;
''');
  for (final (name, file) in [
    ('webHtml', 'index.html'),
    ('webCss', 'app.css'),
    ('webAppJs', 'app.js'),
    ('webPlayerJs', 'player.js'),
    ('webLibraryJs', 'library.js'),
    ('adminHtml', 'admin.html'),
    ('adminCss', 'admin.css'),
    ('adminJs', 'admin.js'),
  ]) {
    final text = File('server/web/$file').readAsStringSync();
    if (text.contains("'''")) throw StateError("$file contiene '''");
    web.write("\nconst $name = r'''\n$text''';\n");
  }
  File('server/lib/src/web_page.dart').writeAsStringSync('$web');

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
    // Compact: it is not read from here.
    final text = jsonEncode(
      jsonDecode(File('data/lcn/$code.json').readAsStringSync()),
    );
    if (text.contains("'''")) throw StateError("$code contiene '''");
    lcn.write("  '$code': r'''$text''',\n");
  }
  lcn.write('};\n');
  // The countries without numbering: the reason is stated, instead of leaving
  // them out silently.
  final none = jsonEncode(index['unnumbered'] ?? const []);
  if (none.contains("'''")) throw StateError("unnumbered contiene '''");
  lcn.write("\nconst lcnUnnumbered =\n    r'''$none''';\n");
  File('packages/backend_core/lib/src/lcn_data.dart').writeAsStringSync('$lcn');

  _library('mpegts', 'mpegts.js', 'mpegts/mpegts.js', 'mpegts/LICENSE');
  _library('hls', 'hls.js', 'hls/hls.min.js', 'hls/LICENSE');
}

/// A JavaScript library by others, compressed: `<name>JsGz`.
void _library(String name, String title, String file, String license) {
  final js = File('third_party/$file').readAsBytesSync();
  final text = base64.encode(GZipCodec(level: 9).encode(js));
  final out = StringBuffer('''
// SPDX-License-Identifier: Apache-2.0
// Generato da tools/embed_tv.dart: non modificare a mano.
// $title, licenza in third_party/$license.

/// $title compresso con gzip, in base64.
const ${name}JsGz =
''');
  for (var i = 0; i < text.length; i += 100) {
    final end = i + 100 < text.length ? i + 100 : text.length;
    out.writeln(
      "    '${text.substring(i, end)}'${end == text.length ? ';' : ''}",
    );
  }
  File('server/lib/src/${name}_js.dart').writeAsStringSync('$out');
}
