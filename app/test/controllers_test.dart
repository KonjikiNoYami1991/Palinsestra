// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';

import 'package:epg_core/epg_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/backend.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/services.dart';

import 'helpers.dart';

void main() {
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

/// Importazione da eseguire nell'isolate (closure creata qui, così non
/// cattura il contesto del test).
Future<EpgImportStats> Function(AppServices) importXmltv(String xml) =>
    (s) => s.epg.import(
      'prova',
      const XmltvReader().read(Stream.value(utf8.encode(xml))),
    );

/// Attende la prossima notifica del controller.
Future<void> untilNotified(LibraryController c) {
  final done = Completer<void>();
  void listener() {
    if (!done.isCompleted) done.complete();
  }

  c.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 5))
      .whenComplete(() => c.removeListener(listener));
}

/// XMLTV minimo: (canale, inizio, titolo); ogni programma finisce dove
/// inizia il successivo.
String xmltv(List<(String, DateTime, String)> items) {
  String t(DateTime d) {
    final u = d.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}'
        '${two(u.hour)}${two(u.minute)}${two(u.second)} +0000';
  }

  final b = StringBuffer('<tv>');
  for (var i = 0; i < items.length; i++) {
    final (ch, start, title) = items[i];
    final stop = i + 1 < items.length
        ? items[i + 1].$2
        : start.add(const Duration(hours: 1));
    b.write(
      '<programme channel="$ch" start="${t(start)}" stop="${t(stop)}">'
      '<title>$title</title></programme>',
    );
  }
  return (b..write('</tv>')).toString();
}
