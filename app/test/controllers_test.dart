// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/remote_lists.dart';

import 'helpers.dart';

void main() {
  test('guide dichiarate: nomi degli attributi senza maiuscole', () {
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
    test(
      'aggiunta di un file, albero, ricerca, guida EPG dichiarata',
      () async {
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

        // url-tvg della playlist → sorgente EPG con segnaposto, credenziali a parte.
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
      },
    );

    test('link con credenziali: nell\'archivio solo segnaposto', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.backend);
      addTearDown(c.dispose);
      // Porta 9 (discard): la richiesta fallisce, conta solo cosa si salva.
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

  group('Importazione parziale e doppioni', () {
    test(
      'scelta prima di importare, doppioni nascosti, originale intatto',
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
        expect(c.visibleChannels, isEmpty, reason: 'in attesa della scelta');
        final preview = (await c.importPreview(id))!;
        expect(preview.allItems, hasLength(5));
        expect(preview.count(ImportStatus.fresh), 5);
        await c.applyImportChoice(
          id,
          preview.filter(excludedGroups: {'musica'}),
        );
        expect(c.visibleChannels.map((n) => n.name), ['Uno HD', 'Due']);

        // La stessa playlist una seconda volta: tutto "già presente".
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

  group('Gestore delle playlist', () {
    test(
      'separate di default, unione, priorità, sorelle, nuova versione',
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

        // Figlia che mischia A e B: gli originali restano.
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
        // Solo il mischione acceso: le madri si caricano comunque.
        await c.editSource(src(a).copyWith(enabled: false));
        await c.editSource(src(b).copyWith(enabled: false));
        expect(c.topGroups.map((g) => g.name), ['Italia', 'Musica']);
        expect(c.statusOf(m)!.entries, 2 * n);
        // Eliminare una madre: i canali scelti escono dalla figlia.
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

    test('profili di sorgenti: salva, applica, annulla', () async {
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
      expect(variantsOf(b), 0, reason: 'B esce subito dalla libreria');

      await c.setEnabledSources(before!); // Annulla
      expect(c.activeSourceProfile?.id, tutte);
      expect(variantsOf(b), greaterThan(0), reason: 'B torna subito');

      // Spenta a mano: nessun profilo corrisponde.
      await c.editSource(c.sources.last.copyWith(enabled: false));
      expect(c.activeSourceProfile?.id, soloA);
      await c.removeProfile(soloA);
      expect(c.activeSourceProfile, isNull);
      expect(c.profiles.map((p) => p.name), ['Tutte']);
    });

    test(
      'salute degli stream: a mano, esiti salvati, uno alla volta',
      () async {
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
            reason: 'uno alla volta',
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
        expect(
          h.entries.firstWhere((e) => e.key.title == 'Uno').value.fails,
          0,
        );
      },
    );

    test('regole automatiche, cronologia, esporta e importa', () async {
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

      // Ripristino della versione precedente: le regole spariscono.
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

      // Aggiornamento con un canale in più: finisce in cronologia.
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

  group('Preferiti e ordine', () {
    late LibraryController c;

    setUp(() async {
      final t = await testBackend();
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

    test('Ctrl+D senza liste: crea "Preferiti", mette e toglie', () async {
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
    });

    test('più liste, riordino, rinomina, eliminazione', () async {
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
        reason: 'lista eliminata: si torna ai gruppi',
      );
      expect(c.favoriteLists.single.id, news);
      expect(c.visibleChannels, hasLength(4));
    });

    test(
      'ordine personalizzato di un gruppo, poi ordine della playlist',
      () async {
        c.selectGroup(['Italia', 'Generalisti']);
        expect(names(), ['Uno HD', 'Due']);
        expect(c.canReorder, isTrue);
        expect(c.canResetOrder, isTrue);
        await c.reorder(1, 0);
        expect(names(), ['Due', 'Uno HD']);

        // Sopravvive a un aggiornamento della playlist.
        await c.refreshNow();
        expect(names(), ['Due', 'Uno HD']);

        await c.resetOrder();
        expect(names(), ['Uno HD', 'Due']);
      },
    );

    test('«Tutti» di ogni playlist: per numero, poi in ordine LCN', () async {
      final dir = Directory.systemTemp.createTempSync('tutti');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/b.m3u')
        ..writeAsStringSync(
          '#EXTM3U\n'
          '#EXTINF:-1 tvg-chno="9" group-title="Tutti",Solo web\nhttp://b/1\n'
          '#EXTINF:-1 group-title="Tutti",Canale 5\nhttp://b/2\n'
          '#EXTINF:-1 tvg-chno="3" group-title="Rai",Rai 1\nhttp://b/3\n',
        );
      // Una playlist sola: «Tutti i canali» è il suo «Tutti».
      c.selectGroup(const []);
      expect(c.everythingOrder, AllOrder.list);

      final id = await c.addSource(name: 'B', location: file.path);
      final b = c.topGroups.last;
      expect(b.unit, id);
      expect(c.everythingOrder, isNull, reason: 'canali di più playlist');
      c.selectEverything(b);
      expect(names(), ['Rai 1', 'Solo web', 'Canale 5']);
      expect(c.everythingOrder, AllOrder.number);
      expect(c.canReorder, isFalse);

      final remote = RemoteLists(library: c);
      addTearDown(remote.dispose);
      await remote.view.sort(id, 'lcn:it');
      expect(names(), ['Rai 1', 'Canale 5', 'Solo web']);
      expect(c.everythingOrder, AllOrder.lcn);
      // Il gruppo che si chiama «Tutti» è un'altra cosa.
      final group = c.subgroups(c.topGroups.last).first;
      c.selectGroup(group.path);
      expect(names(), ['Canale 5', 'Solo web']);
      expect(c.isEverythingOf(c.topGroups.last), isFalse);
    });

    test(
      'niente riordino su "Tutti i canali", gruppi con sottogruppi e ricerca',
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

  group('Backend (isolate degli archivi)', () {
    test(
      'guida in onda/successivo: chiesta in blocco e tenuta in cache',
      () async {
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

        expect(
          c.nowNext(uno),
          isNull,
          reason: 'prima richiesta: ancora in arrivo',
        );
        await untilNotified(c);
        expect(c.nowNext(uno)?.now?.titles.first.value, 'Notiziario');
        expect(c.nowNext(uno)?.next?.titles.first.value, 'Film');
        expect(
          c.nowNext(c.visibleChannels[2].primary),
          isNull,
          reason: 'senza tvg-id',
        );
      },
    );

    test('gli errori dell\'isolate arrivano al chiamante', () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      await expectLater(
        t.backend.run<void>((_) => throw const FormatException('rotto')),
        throwsA(isA<FormatException>()),
      );
      // L'isolate resta vivo.
      expect(await t.backend.run((s) => s.library.sources()), isEmpty);
    });

    test('servizi non creati: errore all\'avvio', () async {
      await expectLater(
        Backend.spawn(
          (_) => throw StateError('archivio illeggibile'),
          credentials: MemoryCredentialVault(),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('dopo la chiusura le chiamate falliscono', () async {
      final t = await testBackend();
      addTearDown(() => t.dir.deleteSync(recursive: true));
      await t.backend.close();
      await t.backend.close(); // due volte: nessun problema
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

    test('failover solo tra varianti dello stesso canale', () async {
      await p.play(channel('Uno HD'));
      expect(engine.opened.last, 'http://flussi.example/uno-hd');
      expect(p.state, PlaybackState.opening);
      engine.ready();
      expect(p.state, PlaybackState.playing);

      engine.fail();
      await Future<void>.delayed(Duration.zero);
      expect(engine.opened.last, 'http://flussi.example/uno');
      expect(p.message, contains('Variante non disponibile'));

      // Nessun'altra variante: errore, mai un canale diverso.
      engine.fail();
      await Future<void>.delayed(Duration.zero);
      expect(engine.opened, hasLength(2));
      expect(p.state, PlaybackState.failed);
    });

    test('indirizzi plugin:// non vanno al player', () async {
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

/// Prima sorgente EPG (le guide delle playlist si registrano in background).
Future<EpgFeed> feedsSoon(Backend b) async {
  for (var i = 0; i < 100; i++) {
    final feeds = await b.run((s) => s.epg.feeds());
    if (feeds.isNotEmpty) return feeds.single;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Nessuna sorgente EPG');
}
