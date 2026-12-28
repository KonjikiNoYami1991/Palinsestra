// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';

/// Che cosa cambia da una versione a un'altra.
enum VersionChangeKind { added, removed, changed, moved }

final class VersionChange {
  const VersionChange(this.kind, this.title, [this.detail]);

  final VersionChangeKind kind;
  final String title;

  /// Per esempio `gruppo: «Sport» → «Calcio»`. Mai indirizzi interi: possono
  /// contenere utente e password.
  final String? detail;
}

/// Confronto tra due versioni.
final class VersionDiff {
  const VersionDiff({
    this.added = 0,
    this.removed = 0,
    this.changed = 0,
    this.moved = 0,
    this.changes = const [],
  });

  final int added;
  final int removed;
  final int changed;
  final int moved;

  /// Al più [maxChanges] righe.
  final List<VersionChange> changes;

  static const maxChanges = 500;

  int get total => added + removed + changed + moved;
  bool get isEmpty => total == 0;

  factory VersionDiff.of(Iterable<VersionChange> all) {
    final n = List.filled(VersionChangeKind.values.length, 0);
    final kept = <VersionChange>[];
    for (final c in all) {
      n[c.kind.index]++;
      if (kept.length < maxChanges) kept.add(c);
    }
    return VersionDiff(
      added: n[0],
      removed: n[1],
      changed: n[2],
      moved: n[3],
      changes: kept,
    );
  }

  /// Da [before] ad [after]. Le voci si riconoscono dal nome e, se è cambiato,
  /// dall'indirizzo.
  factory VersionDiff.documents(M3uDocument before, M3uDocument after) {
    final a = before.entries, b = after.entries;
    final ka = entryKeys(before), kb = entryKeys(after);
    final byKey = {for (final (i, k) in ka.indexed) k: i};
    final from = List<int?>.filled(b.length, null);
    final taken = <int>{};
    // Prima le voci identiche, poi quelle con lo stesso nome, poi lo stesso
    // indirizzo: così togliere un omonimo non fa sembrare cambiati gli altri.
    final same = <String, List<int>>{};
    for (var i = a.length - 1; i >= 0; i--) {
      (same[entryText(a[i])] ??= []).add(i);
    }
    for (var j = 0; j < b.length; j++) {
      final l = same[entryText(b[j])];
      if (l != null && l.isNotEmpty) taken.add(from[j] = l.removeLast());
    }
    for (var j = 0; j < b.length; j++) {
      if (from[j] != null) continue;
      final i = byKey[kb[j]];
      if (i != null && taken.add(i)) from[j] = i;
    }
    final byUrl = <String, List<int>>{};
    for (var i = a.length - 1; i >= 0; i--) {
      if (!taken.contains(i)) (byUrl[a[i].url] ??= []).add(i);
    }
    for (var j = 0; j < b.length; j++) {
      final l = from[j] == null ? byUrl[b[j].url] : null;
      if (l != null && l.isNotEmpty) taken.add(from[j] = l.removeLast());
    }

    final still = _inOrder([for (final i in from) ?i]);
    Iterable<VersionChange> all() sync* {
      for (var j = 0; j < b.length; j++) {
        final e = b[j], i = from[j];
        if (i == null) {
          yield VersionChange(VersionChangeKind.added, e.title, e.group);
          continue;
        }
        if (entryText(a[i]) != entryText(e)) {
          yield VersionChange(
            VersionChangeKind.changed,
            e.title,
            _fields(a[i], e),
          );
        }
        if (!still.contains(i)) {
          yield VersionChange(
            VersionChangeKind.moved,
            e.title,
            'posto ${i + 1} → ${j + 1}',
          );
        }
      }
      for (var i = 0; i < a.length; i++) {
        if (!taken.contains(i)) {
          yield VersionChange(
            VersionChangeKind.removed,
            a[i].title,
            a[i].group,
          );
        }
      }
    }

    return VersionDiff.of(all());
  }

  static String _fields(M3uEntry a, M3uEntry b) {
    final names = {
      'title',
      'url',
      'group',
      for (final e in [a, b])
        for (final k in e.attributes.keys)
          if (k.toLowerCase() != 'group-title') 'attr:$k',
    };
    final out = <String>[];
    for (final f in names) {
      final x = entryField(a, f), y = entryField(b, f);
      if (x == y) continue;
      final label = fieldLabel(f);
      // Solo valori che non possono contenere credenziali.
      final plain =
          !'$x$y'.contains('://') &&
          const {'title', 'group', 'attr:tvg-id', 'attr:tvg-chno'}.contains(f);
      out.add(plain ? '$label: ${_say(x)} → ${_say(y)}' : '$label cambiato');
    }
    return out.isEmpty ? 'altre proprietà' : out.join(' · ');
  }

  static String _say(String? v) => v == null || v.isEmpty ? 'niente' : '«$v»';

  /// I numeri di [list] che sono rimasti nello stesso ordine tra loro (la
  /// sequenza crescente più lunga): gli altri sono quelli spostati.
  static Set<int> _inOrder(List<int> list) {
    final tails = <int>[]; // posizioni in list
    final before = List<int?>.filled(list.length, null);
    for (var i = 0; i < list.length; i++) {
      var lo = 0, hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (list[tails[mid]] < list[i]) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo > 0) before[i] = tails[lo - 1];
      if (lo == tails.length) {
        tails.add(i);
      } else {
        tails[lo] = i;
      }
    }
    final out = <int>{};
    for (int? i = tails.lastOrNull; i != null; i = before[i]) {
      out.add(list[i]);
    }
    return out;
  }

  /// Da un elenco di [before] a uno di [after], per nome.
  static Iterable<VersionChange> sets(
    Iterable<String> before,
    Iterable<String> after,
    String what,
  ) sync* {
    final a = {...before}, b = {...after};
    for (final x in b.difference(a)) {
      yield VersionChange(VersionChangeKind.added, x, what);
    }
    for (final x in a.difference(b)) {
      yield VersionChange(VersionChangeKind.removed, x, what);
    }
  }
}
