// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

/// Ciò che i dispositivi collegati a uno stesso server hanno in comune:
/// preferiti e promemoria. I canali si indicano con l'identificativo che dà
/// loro il server, mai con l'indirizzo.
final class SyncState {
  const SyncState({
    this.favorites = const {},
    this.reminders = const {},
    this.series = const {},
  });

  /// Dati arrivati da fuori: ciò che non torna si salta.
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

  /// Nome della lista → canali, nel loro ordine.
  final Map<String, List<String>> favorites;

  /// Identità → dati, per i singoli promemoria e per quelli ricorrenti.
  final Map<String, Map<String, Object?>> reminders;
  final Map<String, Map<String, Object?>> series;

  Map<String, Object?> toJson() => {
    'favorites': favorites,
    'reminders': reminders,
    'series': series,
  };

  bool sameAs(SyncState other) =>
      jsonEncode(_sorted(toJson())) == jsonEncode(_sorted(other.toJson()));

  /// Le mappe non hanno un ordine che conti; gli elenchi sì.
  static Object? _sorted(Object? v) => switch (v) {
    final Map<String, Object?> m => {
      for (final k in m.keys.toList()..sort()) k: _sorted(m[k]),
    },
    _ => v,
  };

  /// Unisce le modifiche fatte qui ([local]) e altrove ([remote]) partendo da
  /// [base], l'ultimo stato in comune. Ciò che uno dei due ha aggiunto resta,
  /// ciò che uno dei due ha tolto sparisce; una lista intera sparisce solo se
  /// intanto dall'altra parte non è cambiata.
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
    // Vale l'ordine di chi l'ha cambiato; se l'hanno cambiato entrambi, qui.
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
