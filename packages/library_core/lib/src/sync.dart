// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

/// What the devices linked to the same server have in common:
/// favourites and reminders. Channels are given by the identifier the server
/// assigns them, never by address.
final class SyncState {
  const SyncState({
    this.favorites = const {},
    this.reminders = const {},
    this.series = const {},
  });

  /// Data that came from outside: what does not add up is skipped.
  factory SyncState.fromJson(Object? data) {
    Map<String, Object?> of(String key) => switch (data) {
      final Map<String, Object?> m => switch (m[key]) {
        final Map<String, Object?> v => v,
        _ => const {},
      },
      _ => const {},
    };
    Map<String, Map<String, Object?>> records(String key) => {
      for (final MapEntry(key: id, :value) in of(key).entries)
        if (value case final Map<String, Object?> v) id: v,
    };
    return SyncState(
      favorites: {
        for (final MapEntry(key: name, :value) in of('favorites').entries)
          if (value case final List<Object?> l)
            name: l.whereType<String>().toSet().toList(),
      },
      reminders: records('reminders'),
      series: records('series'),
    );
  }

  /// Name of the list → channels, in their order.
  final Map<String, List<String>> favorites;

  /// Identity → data, for single reminders and for recurring ones.
  final Map<String, Map<String, Object?>> reminders;
  final Map<String, Map<String, Object?>> series;

  Map<String, Object?> toJson() => {
    'favorites': favorites,
    'reminders': reminders,
    'series': series,
  };

  bool sameAs(SyncState other) =>
      jsonEncode(_sorted(toJson())) == jsonEncode(_sorted(other.toJson()));

  /// Maps have no order that counts; lists do.
  static Object? _sorted(Object? v) => switch (v) {
    final Map<String, Object?> m => {
      for (final k in m.keys.toList()..sort()) k: _sorted(m[k]),
    },
    _ => v,
  };

  /// Merges the edits made here ([local]) and elsewhere ([remote]) starting
  /// from [base], the last state in common. What either added stays, what
  /// either removed goes; a whole list disappears only if it has not changed on
  /// the other side in the meantime.
  static SyncState merge(SyncState base, SyncState local, SyncState remote) =>
      SyncState(
        favorites: {
          for (final name in {
            ...remote.favorites.keys,
            ...local.favorites.keys,
          })
            name: ?_list(
              base.favorites[name],
              local.favorites[name],
              remote.favorites[name],
            ),
        },
        reminders: _records(base.reminders, local.reminders, remote.reminders),
        series: _records(base.series, local.series, remote.series),
      );

  static List<String>? _list(
    List<String>? base,
    List<String>? local,
    List<String>? remote,
  ) {
    if (local == null || remote == null) {
      final left = local ?? remote;
      if (left == null || base == null) return left;
      return _same(left, base) ? null : left;
    }
    final b = {...?base}, l = local.toSet(), r = remote.toSet();
    bool stays(String id) =>
        b.contains(id) ? l.contains(id) && r.contains(id) : true;
    // The order of whoever changed it applies; if both changed it, ours.
    final moved = !_same(
      local.where(b.contains).toList(),
      (base ?? const <String>[]).where(l.contains).toList(),
    );
    final (first, then) = moved ? (local, remote) : (remote, local);
    return {...first, ...then}.where(stays).toList();
  }

  static bool _same(List<String> a, List<String> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

  static Map<String, Map<String, Object?>> _records(
    Map<String, Map<String, Object?>> base,
    Map<String, Map<String, Object?>> local,
    Map<String, Map<String, Object?>> remote,
  ) => {
    for (final id in {...remote.keys, ...local.keys})
      if (!base.containsKey(id) ||
          (local.containsKey(id) && remote.containsKey(id)))
        id: remote[id] ?? local[id]!,
  };
}
