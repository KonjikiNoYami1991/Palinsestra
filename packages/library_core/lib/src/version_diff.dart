// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'derived.dart';

/// What changes from one version to another.
enum VersionChangeKind { added, removed, changed, moved }

final class VersionChange {
  const VersionChange(this.kind, this.title, [this.detail]);

  final VersionChangeKind kind;
  final String title;

  /// For example `group: "Sport" → "Football"`. Never full addresses: they can
  /// contain user and password.
  final String? detail;
}

/// Comparison between two versions.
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

  /// At most [maxChanges] rows.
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

  /// From [before] to [after]. Entries are recognised by name and, if it
  /// changed, by address.
  factory VersionDiff.documents(M3uDocument before, M3uDocument after) {
    final a = before.entries, b = after.entries;
    final ka = entryKeys(before), kb = entryKeys(after);
    final byKey = {for (final (i, k) in ka.indexed) k: i};
    final from = List<int?>.filled(b.length, null);
    final taken = <int>{};
    // First the identical entries, then those with the same name, then the same
    // address: this way removing a namesake does not make the others look
    // changed.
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
            tr('place ${i + 1} → ${j + 1}', 'posto ${i + 1} → ${j + 1}'),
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
      // Only values that cannot contain credentials.
      final plain =
          !'$x$y'.contains('://') &&
          const {'title', 'group', 'attr:tvg-id', 'attr:tvg-chno'}.contains(f);
      out.add(
        plain
            ? '$label: ${_say(x)} → ${_say(y)}'
            : tr('$label changed', '$label cambiato'),
      );
    }
    return out.isEmpty
        ? tr('other properties', 'altre proprietà')
        : out.join(' · ');
  }

  static String _say(String? v) => v == null || v.isEmpty ? 'niente' : '«$v»';

  /// The numbers of [list] that stayed in the same order among themselves (the
  /// longest increasing sequence): the others are the moved ones.
  static Set<int> _inOrder(List<int> list) {
    final tails = <int>[]; // positions in list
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

  /// From a list of [before] to one of [after], by name.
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
