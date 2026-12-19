// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';
import 'duplicates.dart' show streamUrlKey;

/// Vista grezza ed esportazione delle figlie.

extension DerivedRaw on DerivedState {
  /// Testo della figlia, così come verrebbe salvato.
  String get rawText => document.toText();

  /// Sostituisce il documento con [text] scritto a mano. Le voci rimaste
  /// identiche, o con lo stesso stream (una sola volta), tengono la loro
  /// madre: le tue modifiche diventano modifiche della figlia e continuano a
  /// seguire la madre negli altri campi. Le altre voci diventano autonome.
  /// Restituisce quante voci venute dalle madri non si ritrovano più
  /// (tolte, o con lo stream cambiato).
  int applyRawText(String text) {
    final doc = M3uDocument.parseString(text);
    final old = document.entries;
    final byText = <String, List<int>>{};
    final byUrl = <String, List<int>>{};
    for (final (i, e) in old.indexed) {
      if (origins[i] == null) continue;
      (byText[entryText(e)] ??= []).add(i);
      if (streamUrlKey(e.url) case final k?) (byUrl[k] ??= []).add(i);
    }
    final used = <int>{};
    int? take(List<int>? list) {
      for (final i in list ?? const <int>[]) {
        if (used.add(i)) return i;
      }
      return null;
    }

    final entries = doc.entries;
    final next = List<EntryOrigin?>.filled(entries.length, null);
    // Prima le voci identiche, poi quelle con lo stesso stream.
    for (final (j, e) in entries.indexed) {
      if (take(byText[entryText(e)]) case final i?) next[j] = origins[i];
    }
    for (final (j, e) in entries.indexed) {
      if (next[j] != null) continue;
      final k = streamUrlKey(e.url);
      final list = k == null ? null : byUrl[k];
      // Solo se lo stream non è ambiguo: mai attaccare la voce sbagliata.
      if (list != null && list.length == 1) {
        if (take(list) case final i?) next[j] = origins[i];
      }
    }
    final lost =
        origins.where((o) => o != null).length -
        next.where((o) => o != null).length;
    document.nodes
      ..clear()
      ..addAll(doc.nodes);
    origins
      ..clear()
      ..addAll(next);
    return lost < 0 ? 0 : lost;
  }
}

const _secretParams = {
  'username', 'user', 'password', 'pass', 'pwd', 'passwd', 'token', //
  'key', 'apikey', 'api_key', 'auth', 'secret', 'sig', 'signature',
  'authorization', 'cookie',
};

final _xtreamLong = RegExp(
  r'^/(live|movie|series|timeshift)/([^/]+)/([^/]+)/(.+)$',
  caseSensitive: false,
);
final _xtreamShort = RegExp(r'^/([^/]+)/([^/]+)/(\d+(?:\.\w+)?)$');
final _queryParam = RegExp(r'([?&|])([^=&?|]+)=([^&|]*)');

/// Toglie le credenziali da un indirizzo: utente e password prima di `@`,
/// parametri come `username=`/`password=`/`token=`, i percorsi in stile
/// Xtream (`/live/utente/password/…`) e gli header `|Authorization=`.
/// Al loro posto resta `xxx`, così si vede dove vanno rimesse.
String stripCredentials(String url) {
  var out = url;
  final scheme = out.indexOf('://');
  if (scheme > 0) {
    final start = scheme + 3;
    final end = out.indexOf(RegExp(r'[/?|#]'), start);
    final authority = out.substring(start, end < 0 ? out.length : end);
    final at = authority.lastIndexOf('@');
    if (at >= 0) {
      out = out.replaceRange(start, start + at + 1, '');
    }
    final pathStart = out.indexOf(RegExp(r'[/?|#]'), start);
    if (pathStart >= 0 && out[pathStart] == '/') {
      final pathEnd = out.indexOf(RegExp(r'[?|#]'), pathStart);
      final path = out.substring(pathStart, pathEnd < 0 ? out.length : pathEnd);
      final fixed = path.replaceFirstMapped(
        _xtreamLong,
        (m) => '/${m[1]}/xxx/xxx/${m[4]}',
      );
      final clean = fixed == path
          ? path.replaceFirstMapped(_xtreamShort, (m) => '/xxx/xxx/${m[3]}')
          : fixed;
      out = out.replaceRange(
        pathStart,
        pathEnd < 0 ? out.length : pathEnd,
        clean,
      );
    }
  }
  return out.replaceAllMapped(_queryParam, (m) {
    final name = Uri.decodeQueryComponent(m[2]!).toLowerCase();
    return _secretParams.contains(name) ? '${m[1]}${m[2]}=xxx' : m[0]!;
  });
}

/// Testo da esportare: senza credenziali, salvo [withCredentials]. Il file
/// originale resta com'è (si lavora su una copia).
String exportText(M3uDocument doc, {bool withCredentials = false}) {
  if (withCredentials) return doc.toText();
  final copy = M3uDocument.parse(doc.toBytes());
  for (final e in copy.entries) {
    final clean = stripCredentials(e.url);
    if (clean != e.url) e.url = clean;
  }
  for (final MapEntry(:key, :value) in copy.headerAttributes.entries) {
    final clean = stripCredentials(value);
    if (clean != value) copy.setHeaderAttribute(key, clean);
  }
  return copy.toText();
}
