// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

/// How a channel of a child is recognised again. Its place in the list is not
/// enough: an update of the parents puts other channels in between, also while
/// a menu or a window is open. The number counts the entries that are alike.
typedef EntryId = (String? parent, String title, String url, int nth);

List<EntryId> _ids(Iterable<(String?, String, String)> entries) {
  final seen = <(String?, String, String), int>{};
  return [
    for (final e in entries)
      (e.$1, e.$2, e.$3, seen.update(e, (n) => n + 1, ifAbsent: () => 0)),
  ];
}

List<EntryId> rowIds(List<EditorRow> rows) =>
    _ids(rows.map((r) => (r.parentId, r.title, r.url)));

/// Where the rows of [old] are in [now] (`null`: gone). A row whose name or
/// address has changed is still followed, as long as there is no doubt.
int? Function(int index) followRows(List<EditorRow> old, List<EditorRow> now) {
  if (identical(old, now)) return (i) => i;
  final oldIds = rowIds(old), nowIds = rowIds(now);
  final at = {for (final (i, id) in nowIds.indexed) id: i};
  final before = oldIds.toSet();
  final changed = <(String?, String), Set<int>>{};
  for (final r in now) {
    if (before.contains(nowIds[r.index])) continue;
    (changed[(r.parentId, r.title)] ??= {}).add(r.index);
    (changed[(r.parentId, r.url)] ??= {}).add(r.index);
  }
  return (i) {
    if (at[oldIds[i]] case final same?) return same;
    for (final part in [old[i].title, old[i].url]) {
      final found = changed[(old[i].parentId, part)] ?? const <int>{};
      if (old.length == now.length && found.contains(i)) return i;
      if (found.length == 1) return found.single;
    }
    return null;
  };
}

/// Runs [op] on the entries [ids], wherever they are when its turn comes. It is
/// built here because it goes to the background process.
void Function(DerivedState) onEntries(
  List<EntryId> ids,
  void Function(DerivedState state, Map<EntryId, int> at) op,
) => (s) {
  final wanted = ids.toSet();
  final at = {
    for (final (i, id) in _ids([
      for (final (i, e) in s.document.entries.indexed)
        (s.origins[i]?.parentId, e.title, e.url),
    ]).indexed)
      if (wanted.contains(id)) id: i,
  };
  if (at.isEmpty) {
    throw ArgumentError(
      tr(
        'Nothing changed: the playlist has just been updated and these '
            'channels are no longer there as they were',
        'Non è cambiato niente: la playlist si è appena aggiornata e questi '
            'canali non ci sono più com\'erano',
      ),
    );
  }
  op(s, at);
};
