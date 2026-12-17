// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/services.dart';

import 'helpers.dart';

void main() {
  group('LibraryController', () {
    test(
      'aggiunta di un file, albero, ricerca, guida EPG dichiarata',
      () async {
        final t = testServices();
        addTearDown(() async {
          await t.services.close();
          t.dir.deleteSync(recursive: true);
        });
        final c = LibraryController(t.services);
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
        await Future<void>.delayed(Duration.zero);
        final feed = t.services.epg.feeds().single;
        expect(feed.location, contains('password={{password}}'));
        expect(feed.location, isNot(contains('pw')));
        final creds = await t.services.credentials.read(
          AppServices.epgCredentialKey(feed.name),
        );
        expect(creds?.password, 'pw');

        await c.removeSource(c.sources.single.id);
        expect(c.sources, isEmpty);
        expect(t.services.epg.feeds(), isEmpty);
      },
    );

    test('link con credenziali: nell\'archivio solo segnaposto', () async {
      final t = testServices();
      addTearDown(() async {
        await t.services.close();
        t.dir.deleteSync(recursive: true);
      });
      final c = LibraryController(t.services);
      addTearDown(c.dispose);
      // Porta 9 (discard): la richiesta fallisce, conta solo cosa si salva.
      final id = await c.addSource(
        name: 'Mia',
        location: 'http://127.0.0.1:9/get.php?username=io&password=segreta',
      );
      final s = c.sources.single;
      expect(s.location, isNot(contains('segreta')));
      expect((await t.services.credentials.read(id))?.password, 'segreta');
      expect(c.errors[id] ?? c.statusOf(id)?.error, isNotNull);
      expect(c.errors[id] ?? '', isNot(contains('segreta')));
    });
  });

  group('PlaybackController', () {
    late LibraryController lib;
    late PlaybackController p;
    late FakeEngine engine;

    setUp(() async {
      final t = testServices();
      addTearDown(() async {
        await t.services.close();
        t.dir.deleteSync(recursive: true);
      });
      lib = LibraryController(t.services);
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
