// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'duplicates.dart' show streamUrlKey;
import 'redact.dart' show redactUrl;

/// Derived playlists ("children"): logical copies created from one or more
/// playlists ("parents"). The originals are never modified: the child is
/// edited, which has its own M3U document and remembers where each entry comes
/// from. Design in `docs/ARCHITECTURE.md`.

/// What to do with a parent's new channels.
enum NewChannels {
  /// They enter the child.
  include(('Include them', 'Includili')),

  /// They do not enter.
  ignore(('Ignore them', 'Ignorali')),

  /// They stay pending approval.
  review(('You choose (to be approved)', 'Scegli tu (da approvare)'));

  const NewChannels(this._label);
  final (String, String) _label;
  String get label => trPair(_label);
}

/// Parent → child link.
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

/// Text of an entry (lines joined by `\n`): the "base" of the comparison.
String entryText(M3uEntry e) => e.lines.map((l) => l.text).join('\n');

/// Entry rebuilt from its text.
M3uEntry entryFromText(String text, {String eol = '\n'}) {
  final lines = text.split('\n');
  return M3uEntry([for (final l in lines) M3uLine(l, eol)], newLineEol: eol);
}

/// Key of an entry in its playlist: title and how many times the same title
/// appeared before (like `VariantKey`).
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

/// Where an entry of the child comes from.
final class EntryOrigin {
  const EntryOrigin({
    required this.parentId,
    required this.key,
    required this.base,
    this.conflicts = const {},
    this.missing = false,
  });

  final String parentId;

  /// Corresponding entry in the parent.
  final EntryKey key;

  /// What the parent's entry was like at the last synchronisation.
  final String base;

  /// Fields changed both by you and in the parent: your value stays.
  final Set<String> conflicts;

  /// The entry is no longer in the parent (it stays here, to be reviewed).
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

/// Entry of a parent pending approval.
final class PendingEntry {
  const PendingEntry(this.parentId, this.key, this.text);

  final String parentId;
  final EntryKey key;
  final String text;

  /// Title, to show it.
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

/// State of a derived playlist.
final class DerivedState {
  DerivedState({
    required this.sourceId,
    required this.follow,
    required this.parents,
    required this.document,
    required List<EntryOrigin?> origins,
    Map<String, Set<String>>? known,
    List<PendingEntry>? pending,
    Map<String, Set<String>>? guides,
    this.version = 0,
  }) : origins = List.of(origins),
       known = known ?? {},
       guides = guides ?? {},
       pending = pending ?? [] {
    if (this.origins.length != document.entries.length) {
      throw ArgumentError('origins and entries out of step');
    }
  }

  /// Empty child, just created: the first synchronisation fills it.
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

  /// "Follows the parents" (true) or "frozen copy" (false).
  bool follow;
  List<ParentLink> parents;
  final M3uDocument document;

  /// Origin of each entry of [document], in the same order (`null` =
  /// independent entry).
  final List<EntryOrigin?> origins;

  /// Entries of each parent already seen (to recognise new ones: an entry
  /// removed from the child must not come back as "new").
  final Map<String, Set<String>> known;

  final List<PendingEntry> pending;

  /// Guide addresses each parent declared at the last synchronisation: one that
  /// it changes or drops (a new password, a new provider) leaves the child too.
  final Map<String, Set<String>> guides;

  /// Grows at every save.
  int version;

  Set<String> get parentIds => {for (final p in parents) p.parentId};

  /// Entries that came from [parentId] (indexes in the document).
  List<int> entriesFrom(String parentId) => [
    for (var i = 0; i < origins.length; i++)
      if (origins[i]?.parentId == parentId) i,
  ];

  /// The same, with their titles.
  List<({int index, String title})> titlesFrom(String parentId) {
    final entries = document.entries;
    return [
      for (final i in entriesFrom(parentId))
        (index: i, title: entries[i].title),
    ];
  }

  /// Removes the link with [parentId]: the entries whose index is in [remove]
  /// leave, the others stay as independent copies (same data, no more updates
  /// from there).
  void detachParent(String parentId, {Set<int> remove = const {}}) {
    removeEntriesAt({
      for (final i in remove)
        if (i >= 0 && i < origins.length && origins[i]?.parentId == parentId) i,
    });
    for (var i = 0; i < origins.length; i++) {
      if (origins[i]?.parentId == parentId) origins[i] = null;
    }
    parents = [
      for (final p in parents)
        if (p.parentId != parentId) p,
    ];
    known.remove(parentId);
    guides.remove(parentId);
    pending.removeWhere((p) => p.parentId == parentId);
  }

  /// Removes together the entries whose index is in [indexes].
  void removeEntriesAt(Set<int> indexes) {
    final entries = document.entries;
    final gone = {
      for (final i in indexes)
        if (i >= 0 && i < entries.length) i,
    };
    if (gone.isEmpty) return;
    document.removeEntries([for (final i in gone) entries[i]]);
    var to = 0;
    for (var i = 0; i < entries.length; i++) {
      if (!gone.contains(i)) origins[to++] = origins[i];
    }
    origins.length = to;
  }

  /// Approves (adds right after the other entries of the same parent) or
  /// discards a pending entry.
  void resolvePending(PendingEntry p, {required bool approve}) {
    if (pending.contains(p)) _resolve([p], approve: approve);
  }

  /// Approves or discards together the pending entries whose index is in
  /// [indexes] (for example a whole group), in list order.
  void resolvePendingAt(Set<int> indexes, {required bool approve}) {
    _resolve([
      for (final (i, p) in pending.indexed)
        if (indexes.contains(i)) p,
    ], approve: approve);
  }

  void _resolve(List<PendingEntry> chosen, {required bool approve}) {
    final gone = Set<PendingEntry>.identity()..addAll(chosen);
    pending.removeWhere(gone.contains);
    if (!approve) return;
    final byParent = <String, List<PendingEntry>>{};
    for (final p in chosen) {
      byParent.putIfAbsent(p.parentId, () => []).add(p);
    }
    for (final MapEntry(key: id, value: own) in byParent.entries) {
      _addFrom(id, own);
    }
  }

  /// Adds entries of [parentId] right after the others that came from it (at the
  /// end if there are none), all together: one by one, a list of 100,000
  /// channels would keep the databases busy for minutes.
  void _addFrom(String parentId, List<PendingEntry> added) {
    if (added.isEmpty) return;
    final last = origins.lastIndexWhere((o) => o?.parentId == parentId);
    final at = last < 0 ? origins.length : last + 1;
    document.addEntries([
      for (final p in added) entryFromText(p.text, eol: document.eol),
    ], index: at);
    origins.insertAll(at, [
      for (final p in added)
        EntryOrigin(parentId: parentId, key: p.key, base: p.text),
    ]);
  }

  /// Conflicts of entry [index] resolved in the parent's favour: the disputed
  /// fields take the parent's current value (your other changes stay).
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

  /// Summary for the interface.
  DerivedSummary summary() {
    final entries = document.entries;
    return DerivedSummary(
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
          if (origins[i]?.missing ?? false) entries[i].title,
      ],
      conflicts: [
        for (var i = 0; i < origins.length; i++)
          if (origins[i] case final o? when o.conflicts.isNotEmpty)
            (
              index: i,
              title: entries[i].title,
              fields: [for (final f in o.conflicts) fieldLabel(f)],
            ),
      ],
    );
  }

  // ------------------------------------------------------------- storage

  String encodeMeta() => jsonEncode({
    'origins': [for (final o in origins) o?.toJson()],
    'known': {
      for (final MapEntry(:key, :value) in known.entries)
        key: value.toList()..sort(),
    },
    'pending': [for (final p in pending) p.toJson()],
    if (guides.isNotEmpty)
      'guides': {
        for (final MapEntry(:key, :value) in guides.entries)
          key: value.toList(),
      },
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
      guides: {
        for (final MapEntry(:key, :value)
            in (j['guides'] as Map<String, Object?>? ?? const {}).entries)
          key: {...(value! as List<Object?>).cast<String>()},
      },
      version: version,
    );
  }
}

/// Summary of a derived playlist (simple data, for the interface).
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

  /// Entries that came from each parent.
  final Map<String, int> fromParent;

  /// Entries that no longer follow any parent.
  final int autonomous;

  /// Entries pending approval, in order.
  final List<({String parentId, String title, String? group})> pending;

  /// Titles of the entries that disappeared from the parent.
  final List<String> missing;

  /// Entries with fields changed both by you and by the parent.
  final List<({int index, String title, List<String> fields})> conflicts;

  Set<String> get parentIds => {for (final p in parents) p.parentId};
}

/// Outcome of a synchronisation.
final class SyncReport {
  int updated = 0;
  int added = 0;
  int pendingAdded = 0;
  int conflicts = 0;
  int missing = 0;

  bool get changed => updated + added + pendingAdded + missing > 0;

  @override
  String toString() =>
      'SyncReport(updated $updated, added $added, pending $pendingAdded, '
      'conflicts $conflicts, missing $missing)';
}

/// Synchronises [state] with the parents' current documents ([parents]; an
/// absent parent, for example not loaded yet, is skipped: its entries are not
/// considered gone).
///
/// With `follow` false (frozen copy) it does nothing, unless [pull] (the
/// "Update from the parents now" button).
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
  _mergeHeader(state, parents);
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

  // 1. Entries already in the child: the parent's entry is found again (same
  //    key, otherwise same address if there is only one) and updated.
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
    // A conflict closes when child and parent become equal again.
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

  // 2. New entries of the parent (never seen, not already in the child).
  final known = state.known[pid] ?? <String>{};
  final pendingKeys = {
    for (final p in state.pending)
      if (p.parentId == pid) _k(p.key),
  };
  final added = <PendingEntry>[];
  for (var j = 0; j < pEntries.length; j++) {
    final k = _k(pKeys[j]);
    if (used.contains(j) || known.contains(k) || pendingKeys.contains(k)) {
      continue;
    }
    switch (link.newChannels) {
      case NewChannels.include:
        added.add(PendingEntry(pid, pKeys[j], entryText(pEntries[j])));
        report.added++;
      case NewChannels.review:
        state.pending.add(PendingEntry(pid, pKeys[j], entryText(pEntries[j])));
        report.pendingAdded++;
      case NewChannels.ignore:
        break;
    }
  }
  state._addFrom(pid, added);
  state.known[pid] = {for (final k in pKeys) _k(k)};
}

/// The child's guides: those of all the parents, without repetitions. What a
/// parent no longer declares leaves, and so does the same address with an old
/// login; the addresses of a parent not loaded yet stay.
void _mergeHeader(DerivedState state, Map<String, M3uDocument> parents) {
  final before = {
    for (final MapEntry(:key, :value) in state.guides.entries)
      if (parents.containsKey(key)) ...value,
  };
  for (final id in state.parentIds) {
    if (parents[id] case final doc?) state.guides[id] = {...doc.epgUrls};
  }
  final declared = {for (final urls in state.guides.values) ...urls};
  final covered = {for (final u in declared) redactUrl(u)};
  bool stays(String u) =>
      declared.contains(u) ||
      !before.contains(u) && !covered.contains(redactUrl(u));

  final doc = state.document;
  final keys = [
    for (final k in doc.headerAttributes.keys)
      if (k.toLowerCase() == 'url-tvg' || k.toLowerCase() == 'x-tvg-url') k,
  ];
  final present = doc.epgUrls;
  if (!present.every(stays)) {
    for (final k in keys) {
      final left = [
        for (final u in doc.headerAttributes[k]!.split(','))
          if (u.trim().isNotEmpty && stays(u.trim())) u.trim(),
      ];
      if (left.isEmpty && k != keys.first) {
        doc.removeHeaderAttribute(k);
      } else {
        doc.setHeaderAttribute(k, left.join(','));
      }
    }
  }
  final now = {...doc.epgUrls};
  final added = declared.difference(now);
  if (added.isNotEmpty) {
    final key = keys.firstOrNull ?? 'url-tvg';
    final own = doc.headerAttributes[key]?.trim() ?? '';
    doc.setHeaderAttribute(key, [if (own.isNotEmpty) own, ...added].join(','));
  }
}

// -------------------------------------------------------------- fields

const _attrPrefix = 'attr:';
const _kodiPrefix = 'kodi:';
const _vlcPrefix = 'vlc:';

/// Fields compared: title, address, group, every attribute, every `#KODIPROP`
/// and every `#EXTVLCOPT`.
Set<String> _fields(M3uEntry e) => {
  'title',
  'url',
  'group',
  for (final k in e.attributes.keys)
    if (k.toLowerCase() != 'group-title') '$_attrPrefix$k',
  for (final k in e.kodiProps.keys) '$_kodiPrefix$k',
  for (final k in e.vlcOptions.keys) '$_vlcPrefix$k',
};

/// Value of a field of an entry: `title`, `url`, `group`, `attr:<name>`,
/// `kodi:<name>` or `vlc:<name>`.
String? entryField(M3uEntry e, String f) => switch (f) {
  'title' => e.title,
  'url' => e.url,
  'group' => e.group,
  _ when f.startsWith(_attrPrefix) => e.attribute(f.substring(5)),
  _ when f.startsWith(_kodiPrefix) => e.kodiProps[f.substring(5)],
  _ when f.startsWith(_vlcPrefix) => e.vlcOptions[f.substring(4)],
  _ => null,
};

/// Changes a field of an entry (`null` = remove it), surgically.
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

/// Three-way merge, field by field: if in the child the field is as in the base
/// it takes the parent's value; if you changed it, yours stays (and, if the
/// parent changed it differently too, it is a conflict). Edits are surgical:
/// the rest of the entry is not touched.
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

/// Readable name of a field (for conflicts).
String fieldLabel(String f) => switch (f) {
  'title' => tr('name', 'nome'),
  'url' => tr('address', 'indirizzo'),
  'group' => tr('group', 'gruppo'),
  _ when f.startsWith(_attrPrefix) => f.substring(5),
  _ when f.startsWith(_kodiPrefix) => 'KODIPROP ${f.substring(5)}',
  _ when f.startsWith(_vlcPrefix) => 'EXTVLCOPT ${f.substring(4)}',
  _ => f,
};

/// Order in which to synchronise the children: every parent before its
/// children. [parentsOf] links each child to its parents.
List<String> derivedOrder(Map<String, Set<String>> parentsOf) {
  final out = <String>[];
  final state = <String, bool>{}; // false = being visited, true = done
  void visit(String id) {
    if (state[id] == true) return;
    if (state[id] == false) throw StateError('Cycle between playlists: $id');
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

/// All the ancestors of [id] (parents, parents of parents…).
Set<String> ancestorsOf(String id, Map<String, Set<String>> parentsOf) {
  final out = <String>{};
  final todo = [...?parentsOf[id]];
  while (todo.isNotEmpty) {
    final p = todo.removeLast();
    if (out.add(p)) todo.addAll(parentsOf[p] ?? const <String>{});
  }
  return out;
}

/// True if linking [parentId] as a parent of [childId] would create a cycle.
bool wouldCycle(
  String childId,
  String parentId,
  Map<String, Set<String>> parentsOf,
) => parentId == childId || ancestorsOf(parentId, parentsOf).contains(childId);

/// Textual key of a pending entry (for the interface).
String pendingId(PendingEntry p) => '${p.parentId}\u0000${_k(p.key)}';

/// Rebuilds the key from [_k] (internal use by the tests).
EntryKey parseEntryKey(String s) => _unk(s);
