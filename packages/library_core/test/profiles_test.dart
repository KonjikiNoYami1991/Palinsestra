// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

PlaylistSource src(String id) => PlaylistSource(
  id: id,
  name: id.toUpperCase(),
  kind: SourceKind.file,
  location: '/tmp/$id.m3u',
);

void main() {
  late LibraryStore store;
  Set<String> enabled() => {
    for (final s in store.sources())
      if (s.enabled) s.id,
  };
  Set<String> existing() => {for (final s in store.sources()) s.id};

  setUp(() {
    store = LibraryStore.inMemory();
    for (final id in ['a', 'b', 'c']) {
      store.saveSource(src(id));
    }
  });
  tearDown(() => store.close());

  test('creates, applies, recognises the active profile and undoes', () {
    final casa = store.saveProfile('Casa', {'a', 'b'});
    final sport = store.saveProfile(' Sport ', {'c'});
    expect([for (final p in store.profiles()) p.name], ['Casa', 'Sport']);
    expect(activeProfile(store.profiles(), enabled(), existing()), isNull);

    final before = store.applyProfile(sport)!;
    expect(before, {'a', 'b', 'c'});
    expect(enabled(), {'c'});
    expect(activeProfile(store.profiles(), enabled(), existing())?.id, sport);

    store.applyProfile(casa);
    expect(enabled(), {'a', 'b'});
    // A manual change: no profile matches any more.
    store.saveSource(src('c'));
    expect(activeProfile(store.profiles(), enabled(), existing()), isNull);
    // Undo.
    store.setEnabledSources({'a', 'b'});
    expect(activeProfile(store.profiles(), enabled(), existing())?.id, casa);
  });

  test('updates, deletes and removed sources', () {
    final id = store.saveProfile('Casa', {'a', 'b'});
    store.saveProfile('Tutto in casa', {'a', 'b', 'c'}, id: id);
    expect(store.profiles().single.name, 'Tutto in casa');
    expect(store.profiles().single.sources, {'a', 'b', 'c'});

    store.removeSource('c');
    expect(store.profiles().single.sources, {'a', 'b'});

    final solo = store.saveProfile('Solo B', {'b'});
    store.removeSource('b');
    expect(
      store.applyProfile(solo),
      isNull,
      reason: 'it does not switch everything off',
    );
    expect(enabled(), {'a'});

    store.removeProfile(id);
    expect([for (final p in store.profiles()) p.name], ['Solo B']);
    expect(() => store.saveProfile(' ', {'a'}), throwsArgumentError);
    expect(() => store.saveProfile('Vuoto', {}), throwsArgumentError);
    expect(store.applyProfile(999), isNull);
  });

  test('a profile with playlists gone matches on the remaining ones', () {
    const p = SourceProfile(1, 'X', {'a', 'z'});
    expect(p.matches({'a'}, {'a', 'b'}), isTrue);
    expect(p.matches({'a', 'b'}, {'a', 'b'}), isFalse);
    expect(p.matches({}, {'b'}), isFalse);
  });
}
