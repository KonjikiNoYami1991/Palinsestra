// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';

import 'helpers.dart';

void main() {
  test('sorting of the view: only on request, never saved', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'A', location: t.playlistFile.path);
    List<String> names() => [for (final c in lib.visibleChannels) c.name];

    final playlistOrder = names();
    expect(playlistOrder, hasLength(4));
    expect(lib.channelSort, ChannelSort.playlist);

    lib.setChannelSort(ChannelSort.name);
    expect(names(), [...playlistOrder]..sort());

    // With a sorting other than the playlist's there is no manual reordering.
    lib.selectGroup(['Musica']);
    expect(lib.canReorder, isFalse);
    lib.setChannelSort(ChannelSort.playlist);
    expect(lib.canReorder, isTrue);

    // The search respects the chosen sorting.
    lib.selectGroup(const []);
    lib.setChannelSort(ChannelSort.name);
    lib.search('u');
    // "Radio Tre" is there because of the "Musica" group.
    expect(names(), ['Due', 'Plugin', 'Radio Tre', 'Uno HD']);
  });

  test('the filter on a playlist goes away with the playlist', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'A', location: t.playlistFile.path);
    for (final gone in <Future<void> Function(PlaylistSource)>[
      (s) => lib.removeSource(s.id),
      (s) => lib.editSource(s.copyWith(enabled: false)),
    ]) {
      final other = File('${t.dir.path}/other.m3u')
        ..writeAsStringSync('#EXTM3U\n#EXTINF:-1,Other\nhttp://x/other\n');
      final id = await lib.addSource(name: 'B', location: other.path);
      lib.setFilters(source: id);
      expect(lib.visibleChannels, hasLength(1));
      await gone(lib.sources.firstWhere((s) => s.id == id));
      expect(lib.hasFilters, isFalse);
      expect(lib.visibleChannels, hasLength(greaterThan(1)));
    }
  });

  test('filters: source, favourites, guide; no reordering', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'A', location: t.playlistFile.path);
    List<String> names() => [for (final c in lib.visibleChannels) c.name];
    final all = names();

    lib.selectGroup(['Musica']);
    expect(lib.canReorder, isTrue);
    lib.setFilters(favoritesOnly: true);
    expect(names(), isEmpty);
    expect(lib.canReorder, isFalse);
    lib.selectGroup(const []);
    await lib.toggleFavorite(lib.library!.root.allChannels.last);
    expect(names(), [all.last]);

    lib.clearFilters();
    expect(lib.hasFilters, isFalse);
    expect(names(), all);

    final source = lib.sources.single.id;
    lib.setFilters(source: source);
    expect(names(), all);
    lib.setFilters(source: 'nessuna');
    expect(names(), isEmpty);
    lib.setFilters(clearSource: true, withGuide: true);
    expect(
      lib.visibleChannels.every(
        (c) => c.variants.any((v) => epgKeyOf(v) != null),
      ),
      isTrue,
    );
    lib.dispose();
  });

  test(
    'group order: up/down, in the preferences, back to the playlist',
    () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final lib = LibraryController(t.backend);
      final playback = PlaybackController(FakeEngine());
      final file = File('${t.dir.path}/settings.json');
      final settings = AppSettings(file: file);
      final unbind = settings.bind(lib, playback);
      await lib.addSource(name: 'A', location: t.playlistFile.path);
      List<String> top() => [for (final g in lib.topGroups) g.name];

      expect(top(), ['Italia', 'Musica']);
      final musica = lib.topGroups.last;
      expect(
        lib.moveGroup(musica, 1),
        isFalse,
        reason: 'already at the bottom',
      );
      expect(lib.moveGroup(musica, -1), isTrue);
      expect(top(), ['Musica', 'Italia']);
      expect(lib.hasGroupOrder(lib.library!.root), isTrue);
      expect(
        settings.groupOrder,
        isNotEmpty,
        reason: 'saved in the preferences',
      );
      await settings.flush();
      unbind();

      // New session: the order comes back from the preferences.
      final again = await AppSettings.load(file);
      final lib2 = LibraryController(t.backend);
      again.bind(lib2, PlaybackController(FakeEngine()));
      await lib2.start();
      expect([for (final g in lib2.topGroups) g.name], ['Musica', 'Italia']);
      lib2.resetGroupOrder(lib2.library!.root);
      expect([for (final g in lib2.topGroups) g.name], ['Italia', 'Musica']);
      expect(again.groupOrder, isEmpty);
      await again.flush();
    },
  );

  test(
    'order and collapsed groups survive a second playlist, and its removal',
    () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final lib = LibraryController(t.backend);
      final settings = AppSettings();
      final unbind = settings.bind(lib, PlaybackController(FakeEngine()));
      addTearDown(unbind);
      await lib.addSource(name: 'A', location: t.playlistFile.path);
      final musica = lib.topGroups.last;
      lib
        ..moveGroup(musica, -1)
        ..toggleGroup(musica);

      final other = File('${t.dir.path}/b.m3u')
        ..writeAsStringSync(
          '#EXTM3U\n#EXTINF:-1 group-title="Sport",Gara\nhttp://s/gara\n',
        );
      final b = await lib.addSource(name: 'B', location: other.path);
      final a = lib.topGroups.firstWhere((g) => g.name == 'A');
      expect([for (final g in lib.subgroups(a)) g.name], ['Musica', 'Italia']);
      expect(lib.isClosed(lib.subgroups(a).first), isTrue);

      await lib.removeSource(b);
      expect([for (final g in lib.topGroups) g.name], ['Musica', 'Italia']);
      expect(lib.isClosed(lib.topGroups.first), isTrue);
      expect(settings.groupOrder, lib.groupOrder);
    },
  );
}
