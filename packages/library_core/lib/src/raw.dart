// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';
import 'duplicates.dart' show streamUrlKey;
import 'model.dart';
import 'normalize.dart';
import 'rules.dart';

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

/// Nomi di parametri e intestazioni che portano un accesso.
final _secretParam = RegExp(
  r'token|pass|auth|secret|cookie|sign|api_?key|credential|policy|hdn'
  r'|^(?:user|usr|username|login|pwd|key|sig)$',
  caseSensitive: false,
);

/// I percorsi degli Xtream Codes. `live` c'è anche in quelli dei CDN
/// (`/live/ch-c5/c5-clr.isml/index.m3u8`): vale solo se poi viene il numero
/// di un canale, o le liste libere perderebbero canali che funzionano.
final _xtreamLong = RegExp(
  r'^((?:/[^/]+)*?/(?:movie|series|timeshift))/[^/]+/[^/]+(?=/)'
  r'|^((?:/[^/]+)*?/live)/[^/]+/[^/]+(?=/\d+(?:\.\w+)?(?:/|$))',
  caseSensitive: false,
);
final _xtreamShort = RegExp(r'^/[^/]+/[^/]+(?=/\d+(?:\.\w+)?$)');
final _queryParam = RegExp(r'([?&|#;])([^=&?|#;]+)=([^&|#]*)');
final _userInfo = RegExp(r'(://)[^/?#|]+@');
final _address = RegExp(r'^([^?#|]*?://[^/?#|]*)([^?#|]*)');

/// Toglie le credenziali da un indirizzo: utente e password prima di `@`,
/// parametri come `username=`/`password=`/`token=`, i percorsi in stile
/// Xtream (`/live/utente/password/…`) e gli header `|Authorization=`.
/// Al loro posto resta `xxx`, così si vede dove vanno rimesse.
///
/// Con [path] falso il percorso non si tocca (i loghi, spesso
/// `/loghi/rai/12.png`). La TV LG ha la stessa funzione in
/// `tv/webos/service/links.js`: gli esempi di `test/strip_links.json` valgono
/// per tutte e due.
String stripCredentials(String url, {bool path = true}) {
  var out = url;
  if (!out.startsWith('udp://@') && !out.startsWith('rtp://@')) {
    out = out.replaceFirstMapped(_userInfo, (m) => m[1]!);
  }
  if (path) {
    out = out.replaceFirstMapped(_address, (m) {
      final fixed = m[2]!.replaceFirstMapped(
        _xtreamLong,
        (x) => '${x[1] ?? x[2]}/xxx/xxx',
      );
      return '${m[1]}'
          '${fixed == m[2] ? fixed.replaceFirst(_xtreamShort, '/xxx/xxx') : fixed}';
    });
  }
  return out.replaceAllMapped(
    _queryParam,
    (m) => _secretParam.hasMatch(m[2]!) ? '${m[1]}${m[2]}=xxx' : m[0]!,
  );
}

final _secretOption = RegExp(
  r'^(#EXTVLCOPT:\s*http-(?:cookies?|password|pwd|user)\s*=).+$',
  caseSensitive: false,
);

/// Copia di [doc] senza credenziali, e quanti canali ne avevano una nel loro
/// indirizzo o nelle loro opzioni (0 = il file è uguale all'originale).
({M3uDocument document, int secrets}) withoutCredentials(M3uDocument doc) {
  final copy = M3uDocument.parse(doc.toBytes());
  var secrets = 0;
  for (final e in copy.entries) {
    var found = false;
    for (final line in e.lines) {
      if (identical(line, e.extinfLine)) continue;
      final clean = stripCredentials(line.text)
          .replaceFirstMapped(_secretOption, (m) => '${m[1]}xxx');
      if (clean == line.text) continue;
      line.text = clean;
      found = true;
    }
    for (final MapEntry(:key, :value) in e.attributes.entries) {
      if (!value.contains('://')) continue;
      final logo = key.toLowerCase().contains('logo');
      final clean = stripCredentials(value, path: !logo);
      if (clean == value) continue;
      e.setAttribute(key, clean);
      found = true;
    }
    if (found) secrets++;
  }
  for (final MapEntry(:key, :value) in copy.headerAttributes.entries) {
    final clean = stripCredentials(value);
    if (clean == value) continue;
    copy.setHeaderAttribute(key, clean);
    if (secrets == 0) secrets = 1;
  }
  return (document: copy, secrets: secrets);
}

/// Testo da esportare: senza credenziali, salvo [withCredentials]. Il file
/// originale resta com'è (si lavora su una copia).
String exportText(M3uDocument doc, {bool withCredentials = false}) =>
    withCredentials ? doc.toText() : withoutCredentials(doc).document.toText();

/// La playlist [sourceId] come si vede in Palinsestra: solo i canali
/// visibili, nell'ordine scelto, con i gruppi dati dalle regole, i numeri
/// ([numbers], chiave del canale → numero) e gli abbinamenti alla guida. Le
/// varianti restano tutte, una dopo l'altra. Di ogni voce cambia solo ciò che
/// l'utente ha cambiato.
///
/// [groupOrder]: gruppo padre (`pathKey`) → chiavi dei figli da portare in
/// testa.
M3uDocument documentAsSeen(
  ChannelLibrary library,
  String sourceId, {
  Map<String, List<String>> groupOrder = const {},
  Map<String, int> numbers = const {},
}) {
  final out = M3uDocument.empty();
  final norm = library.normalizer;
  final separators = const LibraryRules().groupSeparators;
  var header = const <String, String>{};

  void visit(GroupNode g, List<String> names, List<String> keys) {
    for (final c in g.channels) {
      for (final v in c.variants) {
        if (v.source.id != sourceId) continue;
        header = v.playlistDefaults;
        final e = M3uEntry([
          for (final l in v.entry.lines) M3uLine(l.text, out.eol),
        ], newLineEol: out.eol);
        final own = splitGroupPath(e.group, separators).map(norm.groupKey);
        if (own.join('\n') != keys.join('\n')) {
          e.group = names.isEmpty ? null : names.join(' | ');
        }
        if (numbers[c.key.value] case final n?) {
          e.setAttribute('tvg-chno', '$n');
        }
        if (v.epgLinked) e.setAttribute('tvg-id', v.epgId!);
        out.addEntry(e);
      }
    }
    final left = {for (final c in g.groups) c.key: c};
    for (final c in [
      for (final k in groupOrder[g.pathKey] ?? const <String>[])
        ?left.remove(k),
      ...left.values,
    ]) {
      // La cartella di una playlist tenuta separata non è un gruppo suo.
      visit(
        c,
        c.unit == null ? [...names, c.name] : names,
        c.unit == null ? [...keys, c.key] : keys,
      );
    }
  }

  visit(library.root, const [], const []);
  header.forEach(out.setHeaderAttribute);
  return out;
}
