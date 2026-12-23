// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

void main() {
  SyncState fav(List<String>? l) =>
      SyncState(favorites: {if (l != null) 'Preferiti': l});
  List<String>? merged(List<String>? b, List<String>? l, List<String>? r) =>
      SyncState.merge(fav(b), fav(l), fav(r)).favorites['Preferiti'];

  test('preferiti: aggiunte e rimozioni dalle due parti', () {
    expect(merged(null, ['a', 'b'], ['c']), ['c', 'a', 'b']);
    expect(merged(['a', 'b'], ['a', 'b', 'x'], ['b', 'y']), ['b', 'y', 'x']);
    expect(merged(['a', 'b'], ['b'], ['a', 'b']), ['b']);
  });

  test('preferiti: vale l\'ordine di chi l\'ha cambiato', () {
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

  test('preferiti: una lista eliminata torna solo se altrove è cambiata', () {
    expect(merged(['a'], null, ['a']), isNull);
    expect(merged(['a'], ['a'], null), isNull);
    expect(merged(['a'], null, ['a', 'b']), ['a', 'b']);
    expect(merged(null, const [], null), isEmpty);
  });

  test('promemoria e dati rovinati', () {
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
