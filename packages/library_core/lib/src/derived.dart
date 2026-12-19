// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:m3u_core/m3u_core.dart';

import 'duplicates.dart' show streamUrlKey;

/// Playlist derivate ("figlie"): copie logiche create da una o più playlist
/// ("madri"). Gli originali non si modificano mai: si modifica la figlia,
/// che ha il suo documento M3U e ricorda da dove viene ogni voce.
/// Progetto in `docs/ARCHITECTURE.md`.

/// Cosa fare dei canali nuovi di una madre.
enum NewChannels {
  /// Entrano nella figlia.
  include('Includili'),

  /// Non entrano.
  ignore('Ignorali'),

  /// Restano in attesa di approvazione.
  review('Scegli tu (da approvare)');

  const NewChannels(this.label);
  final String label;
}

/// Collegamento madre → figlia.
final class ParentLink {
  const ParentLink(this.parentId, {this.newChannels = NewChannels.include});

  final String parentId;
  final NewChannels newChannels;

  @override
  bool operator ==(Object other) =>
      other is ParentLink &&
      other.parentId == parentId &&
      other.newChannels == newChannels;

  @override
  int get hashCode => Object.hash(parentId, newChannels);

  @override
  String toString() => 'ParentLink($parentId, ${newChannels.name})';
}

/// Testo di una voce (righe unite da `\n`): la "base" del confronto.
String entryText(M3uEntry e) => e.lines.map((l) => l.text).join('\n');

/// Voce ricostruita dal suo testo.
M3uEntry entryFromText(String text, {String eol = '\n'}) {
  final lines = text.split('\n');
  return M3uEntry([for (final l in lines) M3uLine(l, eol)], newLineEol: eol);
}

/// Chiave di una voce nella sua playlist: titolo e quante volte lo stesso
/// titolo è comparso prima (come `VariantKey`).
typedef EntryKey = ({String title, int ordinal});

List<EntryKey> entryKeys(M3uDocument doc) {
  final seen = <String, int>{};
  return [
    for (final e in doc.entries)
      (title: e.title, ordinal: seen[e.title] = (seen[e.title] ?? -1) + 1),
  ];
}

String _k(EntryKey k) => '${k.ordinal}\u0000${k.title}';
EntryKey _unk(String s) {
  final i = s.indexOf('\u0000');
  return (title: s.substring(i + 1), ordinal: int.parse(s.substring(0, i)));
}

/// Da dove viene una voce della figlia.
final class EntryOrigin {
  const EntryOrigin({
    required this.parentId,
    required this.key,
    required this.base,
    this.conflicts = const {},
    this.missing = false,
  });

  final String parentId;

  /// Voce corrispondente nella madre.
  final EntryKey key;

  /// Com'era la voce della madre all'ultima sincronizzazione.
  final String base;

  /// Campi cambiati sia da te sia nella madre: resta il tuo valore.
  final Set<String> conflicts;

  /// La voce non c'è più nella madre (resta qui, da rivedere).
  final bool missing;

  EntryOrigin copyWith({
    EntryKey? key,
    String? base,
    Set<String>? conflicts,
    bool? missing,
  }) => EntryOrigin(
    parentId: parentId,
    key: key ?? this.key,
    base: base ?? this.base,
    conflicts: conflicts ?? this.conflicts,
    missing: missing ?? this.missing,
  );

  Map<String, Object?> toJson() => {
    'p': parentId,
    't': key.title,
    'o': key.ordinal,
    'b': base,
    if (conflicts.isNotEmpty) 'c': conflicts.toList()..sort(),
    if (missing) 'm': true,
  };

  static EntryOrigin fromJson(Map<String, Object?> j) => EntryOrigin(
    parentId: j['p']! as String,
    key: (title: j['t']! as String, ordinal: j['o']! as int),
    base: j['b']! as String,
    conflicts: {...?(j['c'] as List<Object?>?)?.cast<String>()},
    missing: j['m'] == true,
  );
}

/// Voce di una madre in attesa di approvazione.
final class PendingEntry {
  const PendingEntry(this.parentId, this.key, this.text);

  final String parentId;
  final EntryKey key;
  final String text;

  /// Titolo, per mostrarla.
  String get title => key.title;

  Map<String, Object?> toJson() => {
    'p': parentId,
    't': key.title,
    'o': key.ordinal,
    'x': text,
  };

  static PendingEntry fromJson(Map<String, Object?> j) => PendingEntry(
    j['p']! as String,
    (title: j['t']! as String, ordinal: j['o']! as int),
    j['x']! as String,
  );
}

/// Stato di una playlist derivata.
/// Una versione salvata di una figlia.
final class DerivedVersion {
  const DerivedVersion({
    required this.id,
    required this.at,
    required this.label,
    required this.entries,
  });

  final int id;
  final DateTime at;
  final String label;
  final int entries;
}

final class DerivedState {
  DerivedState({
    required this.sourceId,
    required this.follow,
    required this.parents,
    required this.document,
    required List<EntryOrigin?> origins,
    Map<String, Set<String>>? known,
    List<PendingEntry>? pending,
    this.version = 0,
  }) : origins = List.of(origins),
       known = known ?? {},
       pending = pending ?? [] {
    if (this.origins.length != document.entries.length) {
      throw ArgumentError('origini e voci non allineate');
    }
  }

  /// Figlia vuota, appena creata: la prima sincronizzazione la riempie.
  factory DerivedState.empty(
    String sourceId,
    List<ParentLink> parents, {
    bool follow = true,
  }) => DerivedState(
    sourceId: sourceId,
    follow: follow,
    parents: parents,
    document: M3uDocument.parseString('#EXTM3U\n'),
    origins: const [],
  );

  final String sourceId;

  /// "Segue le madri" (vero) o "copia ferma" (falso).
  bool follow;
  List<ParentLink> parents;
  final M3uDocument document;

  /// Provenienza di ogni voce di [document], nello stesso ordine (`null` =
  /// voce autonoma).
  final List<EntryOrigin?> origins;

  /// Voci di ogni madre già viste (per riconoscere quelle nuove: una voce
  /// tolta dalla figlia non deve tornare come "nuova").
  final Map<String, Set<String>> known;

  final List<PendingEntry> pending;

  /// Cresce a ogni salvataggio.
  int version;

  Set<String> get parentIds => {for (final p in parents) p.parentId};

  /// Voci venute da [parentId] (indici nel documento).
  List<int> entriesFrom(String parentId) => [
    for (var i = 0; i < origins.length; i++)
      if (origins[i]?.parentId == parentId) i,
  ];

  /// Toglie il collegamento con [parentId]: le voci con indice in [remove]
  /// escono, le altre restano come copie autonome (stessi dati, niente più
  /// aggiornamenti da lì).
  void detachParent(String parentId, {Set<int> remove = const {}}) {
    final entries = document.entries;
    for (var i = entries.length - 1; i >= 0; i--) {
      if (origins[i]?.parentId != parentId) continue;
      if (remove.contains(i)) {
        document.removeEntry(entries[i]);
        origins.removeAt(i);
      } else {
        origins[i] = null;
      }
    }
    parents = [
      for (final p in parents)
        if (p.parentId != parentId) p,
    ];
    known.remove(parentId);
    pending.removeWhere((p) => p.parentId == parentId);
  }

  /// Approva (aggiunge subito dopo le altre voci della stessa madre) o
  /// scarta una voce in attesa.
  void resolvePending(PendingEntry p, {required bool approve}) {
    if (!pending.remove(p)) return;
    if (!approve) return;
    final last = entriesFrom(p.parentId).lastOrNull;
    _append(p.parentId, p.key, p.text, at: last == null ? null : last + 1);
  }

  /// Approva o scarta insieme le voci in attesa con indice in [indexes]
  /// (per esempio un gruppo intero), nell'ordine dell'elenco.
  void resolvePendingAt(Set<int> indexes, {required bool approve}) {
    final chosen = [
      for (final (i, p) in pending.indexed)
        if (indexes.contains(i)) p,
    ];
    for (final p in chosen) {
      resolvePending(p, approve: approve);
    }
  }

  /// Conflitti della voce [index] risolti a favore della madre: i campi
  /// contesi prendono il valore attuale della madre (gli altri tuoi
  /// cambiamenti restano).
  void takeParentValues(int index) {
    final o = origins[index];
    if (o == null || o.conflicts.isEmpty) return;
    final entry = document.entries[index];
    final parent = entryFromText(o.base);
    for (final f in o.conflicts) {
      setEntryField(entry, f, entryField(parent, f));
    }
    origins[index] = o.copyWith(conflicts: const {});
  }

  void _append(String parentId, EntryKey key, String text, {int? at}) {
    final entry = entryFromText(text, eol: document.eol);
    final index = at ?? origins.length;
    document.addEntry(entry, index: index);
    origins.insert(
      index,
      EntryOrigin(parentId: parentId, key: key, base: text),
    );
  }

  /// Riepilogo per l'interfaccia.
  DerivedSummary summary() => DerivedSummary(
    sourceId: sourceId,
    follow: follow,
    parents: List.unmodifiable(parents),
    entries: origins.length,
    fromParent: {
      for (final p in parents)
        p.parentId: origins.where((o) => o?.parentId == p.parentId).length,
    },
    autonomous: origins.where((o) => o == null).length,
    pending: [
      for (final p in pending)
        (
          parentId: p.parentId,
          title: p.title,
          group: entryFromText(p.text).group,
        ),
    ],
    missing: [
      for (var i = 0; i < origins.length; i++)
        if (origins[i]?.missing ?? false) document.entries[i].title,
    ],
    conflicts: [
      for (var i = 0; i < origins.length; i++)
        if (origins[i] case final o? when o.conflicts.isNotEmpty)
          (
            index: i,
            title: document.entries[i].title,
            fields: [for (final f in o.conflicts) fieldLabel(f)],
          ),
    ],
  );

  // ------------------------------------------------------------ archivio

  String encodeMeta() => jsonEncode({
    'origins': [for (final o in origins) o?.toJson()],
    'known': {
      for (final MapEntry(:key, :value) in known.entries)
        key: value.toList()..sort(),
    },
    'pending': [for (final p in pending) p.toJson()],
  });

  static DerivedState decode({
    required String sourceId,
    required bool follow,
    required List<ParentLink> parents,
    required List<int> bytes,
    required String meta,
    required int version,
  }) {
    final j = jsonDecode(meta) as Map<String, Object?>;
    return DerivedState(
      sourceId: sourceId,
      follow: follow,
      parents: parents,
      document: M3uDocument.parse(bytes),
      origins: [
        for (final o in j['origins']! as List<Object?>)
          o == null ? null : EntryOrigin.fromJson(o as Map<String, Object?>),
      ],
      known: {
        for (final MapEntry(:key, :value)
            in (j['known']! as Map<String, Object?>).entries)
          key: {...(value! as List<Object?>).cast<String>()},
      },
      pending: [
        for (final p in j['pending']! as List<Object?>)
          PendingEntry.fromJson(p! as Map<String, Object?>),
      ],
      version: version,
    );
  }
}

/// Riepilogo di una playlist derivata (dati semplici, per l'interfaccia).
final class DerivedSummary {
  const DerivedSummary({
    required this.sourceId,
    required this.follow,
    required this.parents,
    required this.entries,
    required this.fromParent,
    required this.autonomous,
    required this.pending,
    required this.missing,
    required this.conflicts,
  });

  final String sourceId;
  final bool follow;
  final List<ParentLink> parents;
  final int entries;

  /// Voci venute da ogni madre.
  final Map<String, int> fromParent;

  /// Voci che non seguono più nessuna madre.
  final int autonomous;

  /// Voci in attesa di approvazione, nell'ordine.
  final List<({String parentId, String title, String? group})> pending;

  /// Titoli delle voci sparite dalla madre.
  final List<String> missing;

  /// Voci con campi cambiati sia da te sia dalla madre.
  final List<({int index, String title, List<String> fields})> conflicts;

  Set<String> get parentIds => {for (final p in parents) p.parentId};
}

/// Esito di una sincronizzazione.
final class SyncReport {
  int updated = 0;
  int added = 0;
  int pendingAdded = 0;
  int conflicts = 0;
  int missing = 0;

  bool get changed => updated + added + pendingAdded + missing > 0;

  @override
  String toString() =>
      'SyncReport(aggiornate $updated, aggiunte $added, in attesa '
      '$pendingAdded, conflitti $conflicts, sparite $missing)';
}

/// Sincronizza [state] con i documenti attuali delle madri ([parents]; una
/// madre assente, per esempio non ancora caricata, si salta: le sue voci
/// non vengono considerate sparite).
///
/// Con `follow` falso (copia ferma) non fa nulla, a meno di [pull] (il
/// pulsante "Aggiorna dalle madri ora").
SyncReport syncDerived(
  DerivedState state,
  Map<String, M3uDocument> parents, {
  bool pull = false,
}) {
  final report = SyncReport();
  if (!state.follow && !pull) return report;
  for (final link in state.parents) {
    final doc = parents[link.parentId];
    if (doc == null) continue;
    _syncParent(state, link, doc, report);
  }
  _mergeHeader(state, parents.values);
  return report;
}

void _syncParent(
  DerivedState state,
  ParentLink link,
  M3uDocument parent,
  SyncReport report,
) {
  final pid = link.parentId;
  final pEntries = parent.entries;
  final pKeys = entryKeys(parent);
  final byKey = {for (var i = 0; i < pKeys.length; i++) _k(pKeys[i]): i};
  final byUrl = <String, List<int>>{};
  for (var i = 0; i < pEntries.length; i++) {
    if (streamUrlKey(pEntries[i].url) case final u?) {
      byUrl.putIfAbsent(u, () => []).add(i);
    }
  }
  final used = <int>{};
  final cEntries = state.document.entries;

  // 1. Voci già nella figlia: si ritrova la voce della madre (stessa
  //    chiave, altrimenti stesso indirizzo se è uno solo) e si aggiorna.
  for (var i = 0; i < cEntries.length; i++) {
    final o = state.origins[i];
    if (o == null || o.parentId != pid) continue;
    var j = byKey[_k(o.key)];
    if (j == null || used.contains(j)) {
      final u = streamUrlKey(entryFromText(o.base).url);
      final cands = [
        for (final c in byUrl[u] ?? const <int>[])
          if (!used.contains(c)) c,
      ];
      j = cands.length == 1 ? cands.single : null;
    }
    if (j == null) {
      if (!o.missing) {
        state.origins[i] = o.copyWith(missing: true);
        report.missing++;
      }
      continue;
    }
    used.add(j);
    final pText = entryText(pEntries[j]);
    final conflicts = {...o.conflicts};
    if (pText != o.base) {
      if (_merge(cEntries[i], entryFromText(o.base), pEntries[j], conflicts)) {
        report.updated++;
      }
    }
    // Un conflitto si chiude quando figlia e madre tornano uguali.
    conflicts.removeWhere(
      (f) => entryField(cEntries[i], f) == entryField(pEntries[j!], f),
    );
    report.conflicts += conflicts.length;
    state.origins[i] = o.copyWith(
      key: pKeys[j],
      base: pText,
      conflicts: conflicts,
      missing: false,
    );
  }

  // 2. Voci nuove della madre (mai viste, non già nella figlia).
  final known = state.known[pid] ?? <String>{};
  final pendingKeys = {
    for (final p in state.pending)
      if (p.parentId == pid) _k(p.key),
  };
  var insertAt = state.entriesFrom(pid).lastOrNull;
  for (var j = 0; j < pEntries.length; j++) {
    final k = _k(pKeys[j]);
    if (used.contains(j) || known.contains(k) || pendingKeys.contains(k)) {
      continue;
    }
    switch (link.newChannels) {
      case NewChannels.include:
        final at = insertAt == null ? null : insertAt + 1;
        state._append(pid, pKeys[j], entryText(pEntries[j]), at: at);
        if (at != null) insertAt = at;
        report.added++;
      case NewChannels.review:
        state.pending.add(PendingEntry(pid, pKeys[j], entryText(pEntries[j])));
        report.pendingAdded++;
      case NewChannels.ignore:
        break;
    }
  }
  state.known[pid] = {for (final k in pKeys) _k(k)};
}

/// Guide della figlia: quelle di tutte le madri, senza ripetizioni.
void _mergeHeader(DerivedState state, Iterable<M3uDocument> parents) {
  final urls = <String>{...state.document.epgUrls};
  final before = urls.length;
  for (final p in parents) {
    urls.addAll(p.epgUrls);
  }
  if (urls.length == before) return;
  final key = state.document.headerAttributes.keys.firstWhere(
    (k) => k.toLowerCase() == 'url-tvg' || k.toLowerCase() == 'x-tvg-url',
    orElse: () => 'url-tvg',
  );
  state.document.setHeaderAttribute(key, urls.join(','));
}

// --------------------------------------------------------------- campi

const _attrPrefix = 'attr:';
const _kodiPrefix = 'kodi:';
const _vlcPrefix = 'vlc:';

/// Campi confrontati: titolo, indirizzo, gruppo, ogni attributo, ogni
/// `#KODIPROP` e ogni `#EXTVLCOPT`.
Set<String> _fields(M3uEntry e) => {
  'title',
  'url',
  'group',
  for (final k in e.attributes.keys)
    if (k.toLowerCase() != 'group-title') '$_attrPrefix$k',
  for (final k in e.kodiProps.keys) '$_kodiPrefix$k',
  for (final k in e.vlcOptions.keys) '$_vlcPrefix$k',
};

/// Valore di un campo di una voce: `title`, `url`, `group`, `attr:<nome>`,
/// `kodi:<nome>` o `vlc:<nome>`.
String? entryField(M3uEntry e, String f) => switch (f) {
  'title' => e.title,
  'url' => e.url,
  'group' => e.group,
  _ when f.startsWith(_attrPrefix) => e.attribute(f.substring(5)),
  _ when f.startsWith(_kodiPrefix) => e.kodiProps[f.substring(5)],
  _ when f.startsWith(_vlcPrefix) => e.vlcOptions[f.substring(4)],
  _ => null,
};

/// Cambia un campo di una voce (`null` = toglilo), in modo chirurgico.
void setEntryField(M3uEntry e, String f, String? v) {
  switch (f) {
    case 'title':
      e.title = v ?? '';
    case 'url':
      if (v != null) e.url = v;
    case 'group':
      e.group = v;
    case _ when f.startsWith(_attrPrefix):
      final k = f.substring(5);
      v == null ? e.removeAttribute(k) : e.setAttribute(k, v);
    case _ when f.startsWith(_kodiPrefix):
      final k = f.substring(5);
      v == null ? e.removeKodiProp(k) : e.setKodiProp(k, v);
    case _ when f.startsWith(_vlcPrefix):
      final k = f.substring(4);
      v == null ? e.removeVlcOption(k) : e.setVlcOption(k, v);
  }
}

/// Fusione a tre vie, campo per campo: se nella figlia il campo è come
/// nella base prende il valore della madre; se l'hai cambiato resta il tuo
/// (e, se anche la madre l'ha cambiato diversamente, è un conflitto).
/// Le modifiche sono chirurgiche: il resto della voce non si tocca.
bool _merge(
  M3uEntry child,
  M3uEntry base,
  M3uEntry parent,
  Set<String> conflicts,
) {
  var changed = false;
  for (final f in {..._fields(child), ..._fields(base), ..._fields(parent)}) {
    final b = entryField(base, f),
        p = entryField(parent, f),
        c = entryField(child, f);
    if (p == b || c == p) continue;
    if (c == b) {
      setEntryField(child, f, p);
      changed = true;
    } else {
      conflicts.add(f);
    }
  }
  return changed;
}

/// Nome leggibile di un campo (per i conflitti).
String fieldLabel(String f) => switch (f) {
  'title' => 'nome',
  'url' => 'indirizzo',
  'group' => 'gruppo',
  _ when f.startsWith(_attrPrefix) => f.substring(5),
  _ when f.startsWith(_kodiPrefix) => 'KODIPROP ${f.substring(5)}',
  _ when f.startsWith(_vlcPrefix) => 'EXTVLCOPT ${f.substring(4)}',
  _ => f,
};

/// Ordine in cui sincronizzare le figlie: ogni madre prima delle sue figlie.
/// [parentsOf] collega ogni figlia alle sue madri.
List<String> derivedOrder(Map<String, Set<String>> parentsOf) {
  final out = <String>[];
  final state = <String, bool>{}; // false = in visita, true = fatto
  void visit(String id) {
    if (state[id] == true) return;
    if (state[id] == false) throw StateError('Ciclo tra playlist: $id');
    state[id] = false;
    for (final p in parentsOf[id] ?? const <String>{}) {
      if (parentsOf.containsKey(p)) visit(p);
    }
    state[id] = true;
    out.add(id);
  }

  for (final id in parentsOf.keys) {
    visit(id);
  }
  return out;
}

/// Tutti gli antenati di [id] (madri, madri delle madri…).
Set<String> ancestorsOf(String id, Map<String, Set<String>> parentsOf) {
  final out = <String>{};
  final todo = [...?parentsOf[id]];
  while (todo.isNotEmpty) {
    final p = todo.removeLast();
    if (out.add(p)) todo.addAll(parentsOf[p] ?? const <String>{});
  }
  return out;
}

/// Vero se collegare [parentId] come madre di [childId] creerebbe un ciclo.
bool wouldCycle(
  String childId,
  String parentId,
  Map<String, Set<String>> parentsOf,
) => parentId == childId || ancestorsOf(parentId, parentsOf).contains(childId);

/// Chiave testuale di una voce in attesa (per l'interfaccia).
String pendingId(PendingEntry p) => '${p.parentId}\u0000${_k(p.key)}';

/// Ricostruisce la chiave da [_k] (uso interno ai test).
EntryKey parseEntryKey(String s) => _unk(s);
