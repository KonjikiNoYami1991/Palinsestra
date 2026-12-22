// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'document.dart';
import 'entry.dart';
import 'line.dart';

/// Come riconoscere due canali uguali durante l'unione.
enum M3uMergeDedup {
  /// Nessuna deduplica: si tengono tutti i canali.
  none,

  /// Stesso indirizzo dello stream (header `|…` esclusi, host senza
  /// maiuscole). È il criterio sicuro: lo stesso stream è lo stesso canale.
  url,

  /// Stesso `tvg-id` (senza maiuscole). Attenzione: le varianti HD/SD dello
  /// stesso canale spesso condividono il `tvg-id` e ne resterebbe una sola.
  tvgId,

  /// Stesso indirizzo oppure stesso `tvg-id`.
  urlOrTvgId,
}

/// Esito di [mergeDocuments].
class M3uMergeResult {
  M3uMergeResult(this.document, this.skipped);

  /// Il documento unito (nuovo: le playlist di partenza non cambiano).
  final M3uDocument document;

  /// Canali scartati come doppioni, con l'indice della playlist di origine.
  final List<({int source, M3uEntry entry})> skipped;
}

/// Unisce più playlist in una nuova, nell'ordine dato.
///
/// Ogni canale viene copiato riga per riga, quindi attributi e direttive
/// sconosciuti restano intatti; vince sempre il primo canale incontrato. Gli
/// indirizzi delle guide (`url-tvg`/`x-tvg-url`) vengono riuniti senza
/// doppioni nell'intestazione; gli altri attributi dell'intestazione
/// arrivano dalla prima playlist che li dichiara. Le righe fuori dai canali
/// (commenti, righe vuote, direttive globali) non vengono copiate.
M3uMergeResult mergeDocuments(
  List<M3uDocument> docs, {
  M3uMergeDedup dedup = M3uMergeDedup.url,
  String eol = '\n',
}) {
  final out = M3uDocument.empty(eol: eol); // contiene già #EXTM3U

  final epg = <String>[];
  final seenEpg = <String>{};
  for (final d in docs) {
    for (final MapEntry(:key, :value) in d.headerAttributes.entries) {
      final k = key.toLowerCase();
      if (k == 'url-tvg' || k == 'x-tvg-url') continue;
      if (out.headerAttributes.keys.any((h) => h.toLowerCase() == k)) {
        continue;
      }
      out.setHeaderAttribute(key, value);
    }
    for (final u in d.epgUrls) {
      if (seenEpg.add(u)) epg.add(u);
    }
  }
  if (epg.isNotEmpty) out.setHeaderAttribute('x-tvg-url', epg.join(','));

  final urls = <String>{};
  final ids = <String>{};
  final skipped = <({int source, M3uEntry entry})>[];
  final byUrl = dedup == M3uMergeDedup.url || dedup == M3uMergeDedup.urlOrTvgId;
  final byId =
      dedup == M3uMergeDedup.tvgId || dedup == M3uMergeDedup.urlOrTvgId;
  for (var i = 0; i < docs.length; i++) {
    for (final e in docs[i].entries) {
      final u = _urlKey(e.streamUrl);
      final id = e.tvgId?.trim().toLowerCase();
      final dup = (byUrl && urls.contains(u)) ||
          (byId && id != null && ids.contains(id));
      if (dup) {
        skipped.add((source: i, entry: e));
        continue;
      }
      urls.add(u);
      if (id != null) ids.add(id);
      out.addEntry(M3uEntry([for (final l in e.lines) M3uLine(l.text, eol)]));
    }
  }
  return M3uMergeResult(out, skipped);
}

/// Chiave dell'indirizzo: schema e host senza maiuscole, il resto com'è
/// (utente e password compresi).
String _urlKey(String url) {
  final u = url.trim();
  final start = u.indexOf('://');
  if (start <= 0) return u;
  var end = u.indexOf(RegExp(r'[/?#]'), start + 3);
  if (end < 0) end = u.length;
  final authority = u.substring(start + 3, end);
  final at = authority.lastIndexOf('@');
  return '${u.substring(0, start).toLowerCase()}://'
      '${authority.substring(0, at + 1)}'
      '${authority.substring(at + 1).toLowerCase()}'
      '${u.substring(end)}';
}
