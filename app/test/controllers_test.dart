// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/remote_lists.dart';

import 'helpers.dart';

/// Keychain waiting for the user to answer its question.
class _WaitingVault implements CredentialVault {
  final answer = Completer<SourceCredentials?>();

  @override
  Future<SourceCredentials?> read(String sourceId) => answer.future;
  @override
  Future<void> write(String sourceId, SourceCredentials c) async {}
  @override
  Future<void> delete(String sourceId) async {}
}

/// Keychain that no longer answers when a login must be deleted.
class _StuckVault implements CredentialVault {
  final saved = <String, SourceCredentials>{};
  String? stuck;

  @override
  Future<SourceCredentials?> read(String sourceId) async => saved[sourceId];
  @override
  Future<void> write(String sourceId, SourceCredentials c) async =>
      saved[sourceId] = c;
  @override
  Future<void> delete(String sourceId) => sourceId == stuck
      ? Completer<void>().future
      : Future.sync(() => saved.remove(sourceId));
}

List<PlaylistSource> Function(AppServices) _savedSources() =>
    (services) => services.library.sources();

void main() {
  test('declared guides: attribute names ignoring case', () {
    expect(declaredEpgUrls({'URL-TVG': 'http://a'}), 'http://a');
    expect(declaredEpgUrls({'X-Tvg-Url': 'http://b'}), 'http://b');
    expect(
      declaredEpgUrls({'x-tvg-url': 'http://b', 'Url-Tvg': 'http://a'}),
      'http://a',
    );
    expect(
      declaredEpgUrls({'url-tvg': ' ', 'x-tvg-url': 'http://b'}),
      'http://b',
    );
    expect(declaredEpgUrls({'catchup': 'x'}), isNull);
  });

  group('LibraryController', () {
    test('adding a file, tree, search, declared EPG guide', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);

      await c.addSource(name: '', location: t.playlistFile.path);
      expect(c.sources.single.name, 'lista.m3u');
      expect(c.sources.single.kind, SourceKind.file);
      expect(c.visibleChannels.map((n) => n.name), [
        'Uno HD',
        'Due',
        'Radio Tre',
        'Plugin',
      ]);
      expect(c.topGroups.map((g) => g.name), ['Italia', 'Musica']);

      c.selectGroup(['Musica']);
      expect(c.visibleChannels, hasLength(2));
      c.selectGroup(const []);
      c.search('due');
      expect(c.visibleChannels.single.name, 'Due');
      c.search('DUE');
      expect(c.visibleChannels.single.name, 'Due');

      // With huge lists searching and sorting take time: what does not change
      // the channels (the guide arriving while scrolling) does not repeat it.
      c
        ..search('')
        ..setChannelSort(ChannelSort.name);
      final shown = c.visibleChannels;
      expect(identical(c.visibleChannels, shown), isTrue);
      await c.loadFamily();
      expect(identical(c.visibleChannels, shown), isTrue);
      c.setNumbers({shown.last.key.value: 1});
      expect(identical(c.visibleChannels, shown), isFalse);
      c.setChannelSort(ChannelSort.number);
      expect(c.visibleChannels.first.key, shown.last.key);
      c
        ..setChannelSort(ChannelSort.playlist)
        ..setNumbers(const {})
        ..search('due');

      // The playlist's url-tvg → EPG source with placeholders, credentials apart.
      final feed = await feedsSoon(t.backend);
      expect(feed.location, contains('password={{password}}'));
      expect(feed.location, isNot(contains('pw')));
      final creds = await t.backend.credentials.read(
        AppServices.epgCredentialKey(feed.name),
      );
      expect(creds?.password, 'pw');

      await c.removeSource(c.sources.single.id);
      expect(c.sources, isEmpty);
      expect(await t.backend.run((s) => s.epg.feeds()), isEmpty);
      expect(
        await t.backend.credentials.read(
          AppServices.epgCredentialKey(feed.name),
        ),
        isNull,
      );
    });

    test('saved playlists visible while the keychain still waits', () async {
      final vault = _WaitingVault();
      final t = await testBackend(credentials: vault);
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      // Port 9 (discard): the download fails, and only after the keychain.
      await t.backend.saveSource(
        const PlaylistSource(
          id: 'u',
          name: 'Mia',
          kind: SourceKind.url,
          location: 'http://127.0.0.1:9/a.m3u',
        ),
      );
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      final seen = Completer<void>();
      c.addListener(() {
        if (c.sources.isNotEmpty && !seen.isCompleted) seen.complete();
      });
      final started = c.start();
      expect(c.starting, isTrue);
      await seen.future.timeout(const Duration(seconds: 10));
      expect(c.loading, isTrue);
      expect(c.starting, isFalse);

      vault.answer.complete(null);
      await started;
      expect(c.sources.single.name, 'Mia');
      expect(c.errors['u'], isNotNull);
    });

    test('saved playlists visible while the VPN is not ready', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      var hits = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) {
        hits++;
        r.response
          ..write('#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/1\n')
          ..close();
      });
      await t.backend.saveSource(
        PlaylistSource(
          id: 'u',
          name: 'Mia',
          kind: SourceKind.url,
          location: 'http://127.0.0.1:${server.port}/a.m3u',
        ),
      );
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      final seen = Completer<void>();
      c.addListener(() {
        if (c.sources.isNotEmpty && !seen.isCompleted) seen.complete();
      });
      final vpn = Completer<void>();
      final started = c.start(network: vpn.future);
      await seen.future.timeout(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect((c.loading, hits), (true, 0));
      vpn.complete();
      await started;
      expect(hits, 1);
      expect(c.library!.allChannels.single.name, 'Uno');
    });

    test('link with credentials: only placeholders in the database', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      // Port 9 (discard): the request fails, only what is saved matters.
      final id = await c.addSource(
        name: 'Mia',
        location: 'http://127.0.0.1:9/get.php?username=io&password=segreta',
      );
      final s = c.sources.single;
      expect(s.location, isNot(contains('segreta')));
      expect((await t.backend.credentials.read(id))?.password, 'segreta');
      expect(c.errors[id] ?? c.statusOf(id)?.error, isNotNull);
      expect(c.errors[id] ?? '', isNot(contains('segreta')));
    });
  });

  group('Partial import and duplicates', () {
    test(
      'choice before importing, duplicates hidden, original intact',
      () async {
        final t = await testBackend();
        addTearDown(() async {
          await t.backend.close();
          t.dir.deleteSync(recursive: true);
        });
        final original = t.playlistFile.readAsBytesSync();
        final c = LibraryController(t.backend);
        addTearDown(c.dispose);

        final id = await c.addSource(
          name: 'A',
          location: t.playlistFile.path,
          choose: true,
        );
        expect(c.visibleChannels, isEmpty, reason: 'waiting for the choice');
        final preview = (await c.importPreview(id))!;
        expect(preview.allItems, hasLength(5));
        expect(preview.count(ImportStatus.fresh), 5);
        await c.applyImportChoice(
          id,
          preview.filter(excludedGroups: {'musica'}),
        );
        expect(c.visibleChannels.map((n) => n.name), ['Uno HD', 'Due']);

        // The same playlist a second time: everything "already present".
        final id2 = await c.addSource(
          name: 'B',
          location: t.playlistFile.path,
          choose: true,
        );
        final p2 = (await c.importPreview(id2))!;
        expect(p2.count(ImportStatus.present), 3);
        await c.applyImportChoice(id2, p2.filter());

        final dups = await c.duplicates();
        expect(dups, isNotEmpty);
        await c.setHidden({for (final d in dups) ...d.extras}, true);
        expect(await c.duplicates(), isEmpty);
        expect(await c.hiddenVariants(), isNotEmpty);
        expect(t.playlistFile.readAsBytesSync(), original);
      },
    );
  });

  group('Playlist manager', () {
    test(
      'separate by default, union, priority, sisters, new version',
      () async {
        final t = await testBackend();
        addTearDown(() async {
          await t.backend.close();
          t.dir.deleteSync(recursive: true);
        });
        final c = LibraryController(t.backend);
        addTearDown(c.dispose);
        var a = await c.addSource(name: 'A', location: t.playlistFile.path);
        final b = await c.addSource(name: 'B', location: t.playlistFile.path);
        expect(c.topGroups.map((g) => g.name), ['A', 'B']);

        final sisters = await c.sisters(b);
        expect(sisters.single.b.id, a);
        expect(sisters.single.overlap, 1);
        expect((await c.compareSources(a, b))!.onlyB, isEmpty);

        // Child mixing A and B: the originals stay.
        PlaylistSource src(String id) =>
            c.sources.firstWhere((s) => s.id == id);
        final m = await c.createDerived(
          name: 'Mix',
          parents: [ParentLink(a), ParentLink(b)],
        );
        expect(c.topGroups.map((g) => g.name), ['A', 'B', 'Mix']);
        final n = c.statusOf(a)!.entries!;
        expect(c.statusOf(m)!.entries, 2 * n);
        expect(c.family[m]!.parentIds, {a, b});
        // Only the mix is on: the parents are loaded anyway.
        await c.editSource(src(a).copyWith(enabled: false));
        await c.editSource(src(b).copyWith(enabled: false));
        expect(c.topGroups.map((g) => g.name), ['Italia', 'Musica']);
        expect(c.statusOf(m)!.entries, 2 * n);
        // Deleting a parent: the chosen channels leave the child.
        final from = await c.entriesFromParent(a);
        expect(from[m]!.length, n);
        await c.removeSource(
          a,
          removeFromChildren: {
            m: {for (final e in from[m]!) e.index},
          },
        );
        expect(c.family[m]!.parentIds, {b});
        await c.refreshNow(sourceId: m);
        expect(c.statusOf(m)!.entries, n);
        await c.removeSource(m);
        expect(c.family, isEmpty);
        final a2 = await c.addSource(name: 'A', location: t.playlistFile.path);
        await c.editSource(src(b).copyWith(enabled: true));
        await c.moveSource(a2, -1);
        expect(c.topGroups.map((g) => g.name), ['A', 'B']);
        a = a2;

        await c.moveSource(b, -1);
        expect(c.sources.map((s) => s.id), [b, a]);
        expect(c.topGroups.map((g) => g.name), ['B', 'A']);

        await c.editSource(c.sources.last.copyWith(name: 'Alfa'));
        expect(c.topGroups.map((g) => g.name), ['B', 'Alfa']);
        await c.editSource(c.sources.first.copyWith(enabled: false));
        expect(c.topGroups.map((g) => g.name), ['Italia', 'Musica']);

        await c.replaceSource(a, b);
        expect(c.sources.map((s) => s.id), [a]);
        expect(c.sources.single.name, 'Alfa');
      },
    );

    test('"new version": stopped half way, the new link is not lost', () async {
      final vault = _StuckVault();
      final t = await testBackend(credentials: vault);
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      final a = await c.addSource(name: 'A', location: t.playlistFile.path);
      final link = t.playlistFile.copySync('${t.dir.path}/nuova.m3u').path;
      final b = await c.addSource(name: 'B', location: link);
      // The app is closed while the new playlist is going away.
      vault.stuck = b;
      unawaited(c.replaceSource(a, b).catchError((Object _) {}));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final saved = await t.backend.run(_savedSources());
      expect(saved.firstWhere((s) => s.id == a).location, link);
    });

    test(
      '"new version" that cannot be saved: the old login comes back',
      () async {
        final vault = _StuckVault();
        final t = await testBackend(credentials: vault);
        addTearDown(() => t.dir.deleteSync(recursive: true));
        final c = LibraryController(t.backend);
        addTearDown(c.dispose);
        final a = await c.addSource(name: 'A', location: t.playlistFile.path);
        final b = await c.addSource(name: 'B', location: t.playlistFile.path);
        vault.saved[a] = const SourceCredentials(username: 'old');
        vault.saved[b] = const SourceCredentials(username: 'new');
        await t.backend.close();
        await expectLater(c.replaceSource(a, b), throwsStateError);
        expect(vault.saved[a]?.username, 'old');
        expect(vault.saved[b]?.username, 'new');
      },
    );

    test('source profiles: save, apply, undo', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      final a = await c.addSource(name: 'A', location: t.playlistFile.path);
      final b = await c.addSource(name: 'B', location: t.playlistFile.path);
      int variantsOf(String id) => [
        for (final ch in c.library!.allChannels)
          for (final v in ch.variants)
            if (v.source.id == id) v,
      ].length;
      expect(variantsOf(b), greaterThan(0));

      final tutte = await c.saveProfile('Tutte');
      final soloA = await c.saveProfile('Solo A', sources: {a});
      expect(c.activeSourceProfile?.id, tutte);

      final before = await c.applyProfile(soloA);
      expect(before, {a, b});
      expect(c.enabledSources, {a});
      expect(c.activeSourceProfile?.name, 'Solo A');
      expect(variantsOf(b), 0, reason: 'B leaves the library right away');

      await c.setEnabledSources(before!); // Undo
      expect(c.activeSourceProfile?.id, tutte);
      expect(variantsOf(b), greaterThan(0), reason: 'B comes back right away');

      // Turned off by hand: no profile matches.
      await c.editSource(c.sources.last.copyWith(enabled: false));
      expect(c.activeSourceProfile?.id, soloA);
      await c.removeProfile(soloA);
      expect(c.activeSourceProfile, isNull);
      expect(c.profiles.map((p) => p.name), ['Tutte']);
    });

    test('stream health: by hand, results saved, one at a time', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(
        t.backend,
        probe: (v) async => ProbeResult(
          v.title == 'Due' ? HealthStatus.notFound : HealthStatus.ok,
          httpCode: v.title == 'Due' ? 404 : 200,
        ),
      );
      addTearDown(c.dispose);
      final a = await c.addSource(name: 'A', location: t.playlistFile.path);
      final variants = c.variantsOf(a);
      expect(variants.map((v) => v.title).first, 'Uno HD');

      Future<void> check() async {
        final run = c.startHealthCheck(a, variants, pause: Duration.zero)!;
        expect(
          c.startHealthCheck(a, variants),
          isNull,
          reason: 'one at a time',
        );
        while (run.running) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(run.done, variants.length);
      }

      await check();
      await check();
      final h = await c.health(a);
      final due = h.entries.firstWhere((e) => e.key.title == 'Due').value;
      expect((due.result.status, due.fails), (HealthStatus.notFound, 2));
      expect(h.entries.firstWhere((e) => e.key.title == 'Uno').value.fails, 0);
    });

    test('automatic rules, history, export and import', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      final a = await c.addSource(name: 'A', location: t.playlistFile.path);
      expect(c.topGroups.map((g) => g.name), ['Italia', 'Musica']);

      await c.setSourceRules(a, const [
        SourceRule(action: RuleAction.hideGroup, pattern: 'musica'),
      ]);
      expect(c.topGroups.map((g) => g.name), ['Italia']);
      expect(await c.sourceGroups(a), contains('Musica'));
      final exported = await c.exportChoices(a);

      // Restoring the previous version: the rules disappear.
      final h = await c.versions(HistoryScope.playlist, a);
      expect(h.first.title, 'Regole automatiche');
      expect(
        await c.restoreVersion(HistoryScope.playlist, a, h.last.id),
        isNull,
      );
      expect(c.topGroups.map((g) => g.name), ['Italia', 'Musica']);

      await c.importChoices(a, exported);
      expect(c.topGroups.map((g) => g.name), ['Italia']);
      await expectLater(c.importChoices(a, 'boh'), throwsFormatException);

      // Update with one more channel: it ends up in the history.
      t.playlistFile.writeAsStringSync(
        '$playlist#EXTINF:-1 group-title="Italia",Quattro\n'
        'http://flussi.example/quattro\n',
      );
      await c.refreshNow(sourceId: a);
      final changes = await c.changeHistory(a);
      expect(changes.single.changes.added, 1);
      expect(changes.single.changes.details.single.title, 'Quattro');
    });
  });

  group('Favourites and order', () {
    late LibraryController c;
    late ({Backend backend, Directory dir, File playlistFile}) t;

    setUp(() async {
      t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      c = LibraryController(t.backend);
      addTearDown(c.dispose);
      await c.addSource(name: 'L', location: t.playlistFile.path);
    });

    ChannelNode channel(String name) =>
        c.library!.allChannels.firstWhere((n) => n.name == name);
    List<String> names() => [for (final n in c.visibleChannels) n.name];

    test(
      'Ctrl+D without lists: creates "Favourites", adds and removes',
      () async {
        await c.toggleFavorite(channel('Due'));
        expect(c.favoriteLists.single.name, 'Preferiti');
        final id = c.favoriteLists.single.id;
        expect(c.isFavorite(channel('Due').key), isTrue);

        await c.toggleFavorite(channel('Radio Tre'));
        c.selectFavorites(id);
        expect(names(), ['Due', 'Radio Tre']);
        c.search('radio');
        expect(names(), ['Radio Tre']);
        c.search('');

        await c.toggleFavorite(channel('Due'));
        expect(names(), ['Radio Tre']);
        expect(c.isFavorite(channel('Due').key), isFalse);
      },
    );

    test('several lists, reordering, renaming, deletion', () async {
      final sport = await c.createFavoriteList('Sport');
      final news = await c.createFavoriteList('  ');
      expect(c.favoriteLists.map((l) => l.name), ['Sport', 'Preferiti']);

      for (final n in ['Uno HD', 'Due', 'Radio Tre']) {
        await c.addFavorite(sport, channel(n));
      }
      await c.addFavorite(news, channel('Due'));
      expect(c.listsContaining(channel('Due').key), [sport, news]);

      c.selectFavorites(sport);
      expect(c.canReorder, isTrue);
      expect(c.canResetOrder, isFalse);
      c.setReordering(true);
      expect(c.reordering, isTrue);
      await c.reorder(2, 0);
      expect(names(), ['Radio Tre', 'Uno HD', 'Due']);

      await c.renameFavoriteList(sport, 'Calcio');
      expect(c.favoriteLists.first.name, 'Calcio');

      await c.deleteFavoriteList(sport);
      expect(
        c.favoriteListId,
        isNull,
        reason: 'deleted list: back to the groups',
      );
      expect(c.favoriteLists.single.id, news);
      expect(c.visibleChannels, hasLength(4));
    });

    test('without a list on view a favourite is removed from every list, never '
        'added to another', () async {
      final sport = await c.createFavoriteList('Sport');
      final kids = await c.createFavoriteList('Kids');
      final due = channel('Due');
      await c.addFavorite(kids, due);
      expect(c.isFavoriteHere(due.key), isTrue, reason: 'the menus: "Remove"');
      await c.toggleFavorite(due);
      expect(c.listsContaining(due.key), isEmpty);

      // With a list on view only that one counts.
      await c.addFavorite(kids, due);
      c.selectFavorites(sport);
      expect(c.isFavoriteHere(due.key), isFalse);
      await c.toggleFavorite(due);
      expect(c.listsContaining(due.key), [sport, kids]);
      await c.toggleFavorite(due);
      expect(c.listsContaining(due.key), [kids]);
    });

    test('two stars in a row without lists create only one', () async {
      await Future.wait([
        c.toggleFavorite(channel('Due')),
        c.toggleFavorite(channel('Radio Tre')),
      ]);
      c.selectFavorites(c.favoriteLists.single.id);
      expect(names(), ['Due', 'Radio Tre']);
    });

    test('moves made quickly: the answer to an earlier one does not bring its '
        'order back', () async {
      final all = [for (var i = 0; i < 8; i++) 'C$i'];
      t.playlistFile.writeAsStringSync(
        '#EXTM3U\n${[for (final n in all) '#EXTINF:-1 group-title="G",$n\nhttp://x/$n\n'].join()}',
      );
      await c.refreshNow();
      final list = await c.createFavoriteList('Sport');
      await c.setFavoriteKeys(list, [for (final n in all) channel(n).key]);

      for (final show in [
        () => c.selectGroup(['G']),
        () => c.selectFavorites(list),
      ]) {
        show();
        final seen = <List<String>>[];
        void look() => seen.add(names());
        c.addListener(look);
        // C7 to the top, one place at a time.
        await Future.wait([for (var i = 7; i > 0; i--) c.reorder(i, i - 1)]);
        c.removeListener(look);
        final places = [for (final l in seen) l.indexOf('C7')];
        expect(places, [...places]..sort((a, b) => b.compareTo(a)));
        expect(names(), ['C7', ...all.take(7)]);
      }
      // Saved too.
      final again = LibraryController(t.backend);
      addTearDown(again.dispose);
      await again.start();
      expect([for (final n in again.favoritesOf(list)) n.name].first, 'C7');
      again.selectGroup(['G']);
      expect(again.visibleChannels.first.name, 'C7');
    });

    test('playlist order asked while a move is being saved: it wins', () async {
      c.selectGroup(['Italia', 'Generalisti']);
      await Future.wait([c.reorder(1, 0), c.resetOrder()]);
      expect(names(), ['Uno HD', 'Due']);
    });

    test('custom order of a group, then playlist order', () async {
      c.selectGroup(['Italia', 'Generalisti']);
      expect(names(), ['Uno HD', 'Due']);
      expect(c.canReorder, isTrue);
      expect(c.canResetOrder, isTrue);
      await c.reorder(1, 0);
      expect(names(), ['Due', 'Uno HD']);

      // It survives an update of the playlist.
      await c.refreshNow();
      expect(names(), ['Due', 'Uno HD']);

      await c.resetOrder();
      expect(names(), ['Uno HD', 'Due']);
    });

    test('"All" of every playlist: by number, then in LCN order', () async {
      final dir = Directory.systemTemp.createTempSync('tutti');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/b.m3u')
        ..writeAsStringSync(
          '#EXTM3U\n'
          '#EXTINF:-1 tvg-chno="9" group-title="Tutti",Solo web\nhttp://b/1\n'
          '#EXTINF:-1 group-title="Tutti",Canale 5\nhttp://b/2\n'
          '#EXTINF:-1 tvg-chno="3" group-title="Rai",Rai 1\nhttp://b/3\n',
        );
      // A single playlist: "All channels" is its "All".
      c.selectGroup(const []);
      expect(c.everythingOrder, AllOrder.list);

      final id = await c.addSource(name: 'B', location: file.path);
      final b = c.topGroups.last;
      expect(b.unit, id);
      expect(
        c.everythingOrder,
        isNull,
        reason: 'channels of several playlists',
      );
      c.selectEverything(b);
      expect(names(), ['Rai 1', 'Solo web', 'Canale 5']);
      expect(c.everythingOrder, AllOrder.number);
      expect(c.canReorder, isFalse);

      final remote = RemoteLists(library: c);
      addTearDown(remote.dispose);
      await remote.view.sort(id, 'lcn:it');
      expect(names(), ['Rai 1', 'Canale 5', 'Solo web']);
      expect(c.everythingOrder, AllOrder.lcn);
      // The group called "Tutti" is something else.
      final group = c.subgroups(c.topGroups.last).first;
      c.selectGroup(group.path);
      expect(names(), ['Canale 5', 'Solo web']);
      expect(c.isEverythingOf(c.topGroups.last), isFalse);
    });

    test(
      'no reordering on "All channels", groups with subgroups and search',
      () {
        expect(c.canReorder, isFalse);
        c.selectGroup(['Italia']);
        expect(c.canReorder, isFalse);
        c.selectGroup(['Musica']);
        expect(c.canReorder, isTrue);
        c.search('radio');
        expect(c.canReorder, isFalse);
      },
    );
  });

  group('Backend (the databases\' isolate)', () {
    test('now/next guide: requested in bulk and kept in the cache', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final now = DateTime.now().toUtc();
      final xml = xmltv([
        ('uno.it', now.subtract(const Duration(minutes: 10)), 'Notiziario'),
        ('uno.it', now.add(const Duration(minutes: 20)), 'Film'),
        ('uno.it', now.add(const Duration(minutes: 120)), 'Fine'),
      ]);
      await t.backend.run(importXmltv(xml));
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      await c.addSource(name: 'L', location: t.playlistFile.path);
      final uno = c.visibleChannels.first.primary;

      expect(c.nowNext(uno), isNull, reason: 'first request: still on its way');
      await untilNotified(c);
      expect(c.nowNext(uno)?.now?.titles.first.value, 'Notiziario');
      expect(c.nowNext(uno)?.next?.titles.first.value, 'Film');
      expect(
        c.nowNext(c.visibleChannels[2].primary),
        isNull,
        reason: 'without tvg-id',
      );
    });

    test('the isolate\'s errors reach the caller', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      await expectLater(
        t.backend.run<void>((_) => throw const FormatException('rotto')),
        throwsA(isA<FormatException>()),
      );
      // The isolate stays alive.
      expect(await t.backend.run((s) => s.library.sources()), isEmpty);
    });

    test('services not created: error at start', () async {
      await expectLater(
        Backend.spawn(
          (_) => throw StateError('archivio illeggibile'),
          credentials: MemoryCredentialVault(),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('after closing the calls fail', () async {
      final t = await testBackend();
      addTearDown(() => t.dir.deleteSync(recursive: true));
      await t.backend.close();
      await t.backend.close(); // twice: no problem
      expect(t.backend.run((s) => 1), throwsStateError);
    });
  });

  group('PlaybackController', () {
    late LibraryController lib;
    late PlaybackController p;
    late FakeEngine engine;

    setUp(() async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      lib = LibraryController(t.backend);
      engine = FakeEngine();
      p = PlaybackController(engine);
      addTearDown(() {
        p.dispose();
        lib.dispose();
      });
      await lib.addSource(name: 'L', location: t.playlistFile.path);
    });

    ChannelNode channel(String name) =>
        lib.visibleChannels.firstWhere((c) => c.name == name);

    test('failover only between variants of the same channel', () async {
      await p.play(channel('Uno HD'));
      expect(engine.opened.last, 'http://flussi.example/uno-hd');
      expect(p.state, PlaybackState.opening);
      engine.ready();
      expect(p.state, PlaybackState.playing);

      engine.fail();
      await Future<void>.delayed(Duration.zero);
      expect(engine.opened.last, 'http://flussi.example/uno');
      expect(p.message, contains('Variante non disponibile'));

      // No other variant: error, never a different channel.
      engine.fail();
      await Future<void>.delayed(Duration.zero);
      expect(engine.opened, hasLength(2));
      expect(p.state, PlaybackState.failed);
    });

    test('plugin:// addresses do not go to the player', () async {
      await p.play(channel('Plugin'));
      expect(engine.opened, isEmpty);
      expect(p.state, PlaybackState.failed);
      expect(p.message, contains('WorldLiveTV'));
    });

    test('volume', () async {
      await p.setVolume(140);
      expect(p.volume, 100);
      expect(engine.volume, 100);
    });
  });
}

/// First EPG source (the playlists' guides are registered in the background).
Future<EpgFeed> feedsSoon(Backend b) async {
  for (var i = 0; i < 100; i++) {
    final feeds = await b.run((s) => s.epg.feeds());
    if (feeds.isNotEmpty) return feeds.single;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Nessuna sorgente EPG');
}
