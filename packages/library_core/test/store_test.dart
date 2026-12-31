// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

const src = PlaylistSource(
  id: 'a',
  name: 'Casa',
  kind: SourceKind.url,
  location: 'http://example.invalid/a.m3u',
  priority: 2,
  refreshInterval: Duration(hours: 6),
);

LoadedPlaylist playlist(String body, [PlaylistSource s = src]) =>
    LoadedPlaylist(s, M3uDocument.parseString('#EXTM3U\n$body'));

String ch(String title, {String group = 'G', String? id}) =>
    '#EXTINF:-1${id == null ? '' : ' tvg-id="$id"'} group-title="$group",'
    '$title\nhttp://x/${title.hashCode}\n';

List<String> titles(ChannelLibrary lib) => [
  for (final c in lib.allChannels) c.name,
];

void main() {
  late LibraryStore store;
  setUp(() => store = LibraryStore.inMemory());
  tearDown(() => store.close());

  group('sources', () {
    test('saving, updating, order and deletion', () {
      store.saveSource(src);
      store.saveSource(
        const PlaylistSource(
          id: 'b',
          name: 'File',
          kind: SourceKind.file,
          location: '/srv/b.m3u',
          enabled: false,
        ),
      );
      var all = store.sources();
      expect([for (final s in all) s.id], ['a', 'b']);
      expect(all.first.refreshInterval, const Duration(hours: 6));
      expect(all.first.priority, 2);
      expect(all.last.kind, SourceKind.file);
      expect(all.last.enabled, isFalse);
      expect(all.last.refreshInterval, isNull);

      store.saveSource(
        const PlaylistSource(
          id: 'a',
          name: 'Casa 2',
          kind: SourceKind.url,
          location: 'http://example.invalid/a2.m3u',
        ),
      );
      store.setSourceOrder(['b']);
      all = store.sources();
      expect([for (final s in all) s.id], ['b', 'a']);
      expect(all.last.name, 'Casa 2');

      store.removeSource('b');
      expect([for (final s in store.sources()) s.id], ['a']);
    });
  });

  group('rules', () {
    test('all the rules come back identical', () {
      const v1 = VariantKey('a', 'Rai 1');
      const v2 = VariantKey('a', 'Rai 1 HD');
      const v3 = VariantKey('a', 'Rai 1 FHD', 1);
      final ck = ChannelKey.name('rai 1', 'a');
      store
        ..groupSeparators = ['|']
        ..setPreferredVariant(ck, v2)
        ..setSplit(v3, true)
        ..setExcludedFromFailover(v1, true)
        ..confirmSameChannel({v1, v2})
        ..setCustomOrder('g', [ck, ChannelKey.tvgId('x')]);
      final r = store.loadRules();
      expect(r.groupSeparators, ['|']);
      expect(r.preferredVariants, {ck: v2});
      expect(r.splitVariants, {v3});
      expect(r.excludedFromFailover, {v1});
      expect(r.confirmedLinks, [
        {v1, v2},
      ]);
      expect(r.customOrders, {
        'g': [ck, ChannelKey.tvgId('x')],
      });

      store
        ..setPreferredVariant(ck, null)
        ..setSplit(v3, false)
        ..setExcludedFromFailover(v1, false)
        ..setCustomOrder('g', []);
      final empty = store.loadRules();
      expect(empty.preferredVariants, isEmpty);
      expect(empty.splitVariants, isEmpty);
      expect(empty.excludedFromFailover, isEmpty);
      expect(empty.customOrders, isEmpty);
    });

    test('default separators if never set', () {
      expect(store.groupSeparators, const LibraryRules().groupSeparators);
    });

    test('overlapping confirmations are merged; unlinking dissolves them', () {
      const a = VariantKey('a', 'A');
      const b = VariantKey('a', 'B');
      const c = VariantKey('a', 'C');
      const d = VariantKey('a', 'D');
      store
        ..confirmSameChannel({a, b})
        ..confirmSameChannel({c, d})
        ..confirmSameChannel({b, c});
      expect(store.loadRules().confirmedLinks, [
        {a, b, c, d},
      ]);
      store
        ..unlinkVariant(a)
        ..unlinkVariant(b)
        ..unlinkVariant(c);
      expect(
        store.loadRules().confirmedLinks,
        isEmpty,
      ); // d would be left alone
    });

    test('deleting a source removes its rules', () {
      const a1 = VariantKey('a', 'X');
      const b1 = VariantKey('b', 'X');
      const b2 = VariantKey('b', 'Y');
      store
        ..saveSource(src)
        ..setSplit(a1, true)
        ..setExcludedFromFailover(b1, true)
        ..confirmSameChannel({a1, b1, b2})
        ..removeSource('a');
      final r = store.loadRules();
      expect(r.splitVariants, isEmpty);
      expect(r.excludedFromFailover, {b1});
      expect(r.confirmedLinks, [
        {b1, b2},
      ]);
    });
  });

  group('favourites', () {
    test('lists, order and membership', () {
      final sport = store.createFavoriteList('Sport');
      final news = store.createFavoriteList('Notizie');
      final k1 = ChannelKey.tvgId('a');
      final k2 = ChannelKey.tvgId('b');
      final k3 = ChannelKey.tvgId('c');
      store
        ..addFavorite(sport, k1)
        ..addFavorite(sport, k2)
        ..addFavorite(sport, k3)
        ..addFavorite(sport, k1) // already there: no effect
        ..addFavorite(news, k2);
      expect(store.favorites(sport), [k1, k2, k3]);
      store.setFavoriteOrder(sport, [k3, k1]);
      expect(store.favorites(sport), [k3, k1, k2]);
      expect(store.listsContaining(k2), [sport, news]);

      store
        ..setFavoriteListOrder([news])
        ..renameFavoriteList(news, 'TG');
      expect([for (final l in store.favoriteLists()) l.name], ['TG', 'Sport']);
      expect(store.listsContaining(k2), [news, sport]);

      store
        ..removeFavorite(sport, k2)
        ..deleteFavoriteList(news);
      expect(store.favorites(sport), [k3, k1]);
      expect(store.favorites(news), isEmpty); // deleted in cascade
      expect(store.listsContaining(k2), isEmpty);
    });

    test('a favourite survives the update of the playlist', () {
      final list = store.createFavoriteList('Tutti');
      var lib = const LibraryBuilder().build([
        playlist(ch('Rai 1', id: 'Rai1.it')),
      ]);
      store.addFavorite(list, lib.allChannels.single.key);
      // New version: different title, URL and position, same tvg-id.
      lib = const LibraryBuilder().build([
        playlist(ch('Canale 5') + ch('RAI 1 FHD', id: 'rai1.it')),
      ]);
      expect(
        lib.findAll(store.favorites(list).single).single.name,
        'RAI 1 FHD',
      );
    });
  });

  group('custom order', () {
    test('saved, reapplied and stable with new channels', () {
      final v1 = playlist(ch('A') + ch('B') + ch('C'));
      var lib = LibraryBuilder(store.loadRules()).build([v1]);
      final g = lib.group(['G'])!;
      store.setCustomOrder(g.pathKey, [
        for (final c in g.channels.reversed) c.key,
      ]);
      lib = LibraryBuilder(store.loadRules()).build([v1]);
      expect(titles(lib), ['C', 'B', 'A']);

      // Update: N1 at the top, N2 after B, N3 right after N2, C gone.
      final v2 = playlist(ch('N1') + ch('A') + ch('B') + ch('N2') + ch('N3'));
      lib = LibraryBuilder(store.loadRules()).build([v2]);
      expect(titles(lib), ['N1', 'B', 'N2', 'N3', 'A']);

      // C reappears: back to its saved place.
      lib = LibraryBuilder(store.loadRules()).build([v1]);
      expect(titles(lib), ['C', 'B', 'A']);
    });

    test('the group key does not depend on case and separators', () {
      final a = const LibraryBuilder().build([
        playlist(ch('X', group: 'Italia | Sport')),
      ]);
      final b = const LibraryBuilder().build([
        playlist(ch('X', group: 'ITALIA/sport')),
      ]);
      expect(
        a.group(['Italia', 'Sport'])!.pathKey,
        b.group(['italia', 'sport'])!.pathKey,
      );
      expect(a.root.pathKey, '');
    });
  });

  test('the database on file survives reopening', () {
    final dir = Directory.systemTemp.createTempSync('library_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/lib.db';
    final s1 = LibraryStore.open(path)..saveSource(src);
    // Non-existent list: the foreign key refuses the favourite.
    expect(
      () => s1.addFavorite(999, ChannelKey.tvgId('x')),
      throwsA(isA<Exception>()),
    );
    final id = s1.createFavoriteList('L');
    s1
      ..addFavorite(id, ChannelKey.tvgId('x'))
      ..close();
    final s2 = LibraryStore.open(path);
    addTearDown(s2.close);
    expect(s2.sources().single.name, 'Casa');
    expect(s2.favorites(id), [ChannelKey.tvgId('x')]);
  });

  test('data folder (bind mount) and hot backup', () {
    final dir = Directory.systemTemp.createTempSync('libdata');
    addTearDown(() => dir.deleteSync(recursive: true));
    final data = DataDir.resolve(
      environment: {
        'PALINSESTRA_DATA_DIR': '${dir.path}/data',
        'PALINSESTRA_DB_DIR': '${dir.path}/fast',
      },
    );
    final s = LibraryStore.openIn(data)..saveSource(src);
    expect(File('${dir.path}/fast/library.db').existsSync(), isTrue);
    s
      ..backup('${dir.path}/backup/library.db')
      ..close();
    final copy = LibraryStore.open('${dir.path}/backup/library.db');
    addTearDown(copy.close);
    expect(copy.sources().single.id, 'a');
  });
}
