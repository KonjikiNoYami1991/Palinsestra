// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

void main() {
  SyncState fav(List<String>? l) => SyncState(favorites: {'Preferiti': ?l});
  List<String>? merged(List<String>? b, List<String>? l, List<String>? r) =>
      SyncState.merge(fav(b), fav(l), fav(r)).favorites['Preferiti'];

  test('favourites: additions and removals from both sides', () {
    expect(merged(null, ['a', 'b'], ['c']), ['c', 'a', 'b']);
    expect(merged(['a', 'b'], ['a', 'b', 'x'], ['b', 'y']), ['b', 'y', 'x']);
    expect(merged(['a', 'b'], ['b'], ['a', 'b']), ['b']);
  });

  test('favourites: the order of whoever changed it applies', () {
    expect(merged(['a', 'b', 'c'], ['a', 'b', 'c'], ['c', 'a', 'b']), [
      'c',
      'a',
      'b',
    ]);
    expect(merged(['a', 'b', 'c'], ['b', 'a', 'c'], ['a', 'b', 'c', 'd']), [
      'b',
      'a',
      'c',
      'd',
    ]);
  });

  test('favourites: a deleted list returns only if changed elsewhere', () {
    expect(merged(['a'], null, ['a']), isNull);
    expect(merged(['a'], ['a'], null), isNull);
    expect(merged(['a'], null, ['a', 'b']), ['a', 'b']);
    expect(merged(null, const [], null), isEmpty);
  });

  test('reminders and damaged data', () {
    const x = {'title': 'X'}, y = {'title': 'Y'};
    final m = SyncState.merge(
      const SyncState(reminders: {'x': x}),
      const SyncState(reminders: {'x': x, 'y': y}),
      const SyncState(),
    );
    expect(m.reminders.keys, ['y']);
    expect(
      SyncState.fromJson({
        'favorites': {
          'A': ['1', 2, '1'],
          'B': 'no',
        },
        'series': [],
      }).toJson(),
      {
        'favorites': {
          'A': ['1'],
        },
        'reminders': <String, Object?>{},
        'series': <String, Object?>{},
      },
    );
  });
}
