// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'device_service.dart';
import 'tv_installer.dart';

import 'package:storage_core/language.dart';

/// The page a phone, a tablet or a Fire TV's Downloader app downloads
/// Palinsestra from, on the home network. The app uses it (as long as the QR
/// code is shown), and so does the server.
abstract final class DownloadPage {
  /// Answers for the page (empty [path]) or for a file. False if it does not
  /// exist.
  static Future<bool> serve(
    HttpRequest req,
    List<String> path,
    List<InstallPackage> packages,
  ) async {
    if (req.method != 'GET' && req.method != 'HEAD') return false;
    final res = req.response;
    final android = [
      for (final p in packages)
        if (p.kind == 'android') p,
    ];
    if (path.isEmpty) {
      final page = utf8.encode(
        _page(req.headers.value(HttpHeaders.userAgentHeader) ?? '', android),
      );
      res.headers
        ..contentType = ContentType.html
        ..contentLength = page.length
        ..set('cache-control', 'no-store')
        ..set('x-content-type-options', 'nosniff')
        ..set(
          'content-security-policy',
          "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'",
        );
      if (req.method == 'GET') res.add(page);
      await res.close();
      return true;
    }
    final p = android.where((p) => path.length == 1 && p.name == path.single);
    if (p.isEmpty) return false;
    final file = File(p.first.path);
    if (!file.existsSync()) return false;
    res.headers
      ..contentType = ContentType('application', 'vnd.android.package-archive')
      ..contentLength = file.lengthSync()
      ..set('content-disposition', 'attachment; filename="${p.first.name}"');
    try {
      if (req.method == 'GET') await res.addStream(file.openRead());
      await res.close();
    } on IOException {
      // Whoever was downloading cancelled.
    }
    return true;
  }

  /// The file suited to whoever opens the page, from the Android version the
  /// browser declares; `null` if it cannot be told.
  static InstallPackage? fit(String agent, List<InstallPackage> android) {
    final version = int.tryParse(
      RegExp(r'Android (\d+)').firstMatch(agent)?.group(1) ?? '',
    );
    if (version == null) return null;
    // Android 8 = API 26, 9 = 28, 10 = 29: here it is enough to know whether it
    // reaches 10.
    final api = version >= 10 ? 29 : (version == 9 ? 28 : 26);
    final fits = [
      for (final p in android)
        if (version >= 8 && p.minSdk <= api) p,
    ]..sort((a, b) => b.minSdk.compareTo(a.minSdk));
    return fits.firstOrNull;
  }

  static String _page(String agent, List<InstallPackage> android) {
    final best = fit(agent, android);
    String link(InstallPackage p, {bool main = false}) => tr(
      '<a ${main ? 'class="main" ' : ''}href="${p.name}">${main ? 'Download Palinsestra' : p.label}</a>',
      '<a ${main ? 'class="main" ' : ''}href="${p.name}">'
          '${main ? 'Scarica Palinsestra' : p.label}</a>',
    );
    final old = RegExp(r'Android [1-7]\b').hasMatch(agent);
    final body = android.isEmpty
        ? tr(
            '<p>There is no file to download here yet: add it from where you '
                'opened this page.</p>',
            '<p>Qui non c\'è ancora nessun file da scaricare: aggiungilo da '
                'dove hai aperto questa pagina.</p>',
          )
        : [
            if (old)
              tr(
                '<p>This device has an Android version that is too old: at least '
                    'Android 8 is needed.</p>',
                '<p>Questo dispositivo ha un Android troppo vecchio: serve '
                    'almeno Android 8.</p>',
              )
            else if (best != null)
              link(best, main: true)
            else
              tr(
                '<p>Open this page on the phone, tablet or TV where you want Palinsestra.</p>',
                '<p>Apri questa pagina sul telefono, sul tablet o sulla TV dove '
                    'vuoi Palinsestra.</p>',
              ),
            tr(
              '<ol><li>Download the file and open it.</li><li>If Android says '
                  'it cannot install from here, tap “Settings” and allow it for '
                  'this browser.</li><li>Go back and tap “Install”.</li><li>When '
                  'you have finished, take that permission away from the browser.</li></ol>',
              '<ol><li>Scarica il file e aprilo.</li>'
                  '<li>Se Android dice che non può installare da qui, tocca '
                  '«Impostazioni» e permettilo a questo browser.</li>'
                  '<li>Torna indietro e tocca «Installa».</li>'
                  '<li>Quando hai finito, togli quel permesso al browser.</li>'
                  '</ol>',
            ),
            tr(
              '<details><summary>Choose the version yourself</summary><ul>',
              '<details><summary>Scegli tu la versione</summary><ul>',
            ),
            for (final p in android) '<li>${link(p)}</li>',
            '</ul></details>',
          ].join();
    return '''
<!DOCTYPE html>
<html lang="$language"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${tr('Install Palinsestra', 'Installa Palinsestra')}</title>
<style>
:root{color-scheme:dark}
body{max-width:34rem;margin:auto;padding:1.5rem;background:#0f1613;color:#f2f6f4;font:1.15rem/1.5 system-ui,sans-serif}
h1{color:#7fdcc0;font-size:1.7rem}a{color:#7fdcc0}li{margin:.5rem 0}
.main{display:block;padding:1rem;border-radius:.7rem;background:#7fdcc0;color:#06261d;font-weight:700;text-align:center;text-decoration:none}
:focus-visible{outline:3px solid #fff;outline-offset:3px}
summary{padding:.7rem 0}
</style></head><body><h1>${tr('Install Palinsestra', 'Installa Palinsestra')}</h1>$body</body></html>
''';
  }

  /// The same page from an app, for as long as needed.
  static Future<DownloadServer> open(
    List<InstallPackage> Function() packages, {
    int port = 8756,
  }) async {
    HttpServer http;
    try {
      http = await HttpServer.bind(InternetAddress.anyIPv4, port);
    } on SocketException {
      http = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    http.listen((req) async {
      try {
        final from = req.connectionInfo?.remoteAddress;
        final path = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
        if (from == null ||
            !isHomeAddress(from) ||
            !await withLanguage(
              acceptedLanguage(
                req.headers.value(HttpHeaders.acceptLanguageHeader),
              ),
              () => serve(req, path, packages()),
            )) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        }
      } on Object {
        // A broken request does not stop the others.
        await req.response.close().then((_) {}, onError: (_) {});
      }
    });
    return DownloadServer._(http);
  }
}

final class DownloadServer {
  DownloadServer._(this._http);

  final HttpServer _http;

  int get port => _http.port;

  Future<void> close() => _http.close(force: true);
}
