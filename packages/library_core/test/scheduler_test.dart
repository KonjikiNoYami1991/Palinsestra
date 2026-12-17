// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

const one = '#EXTM3U\n#EXTINF:-1,Uno\nhttp://x/1\n';
const two = '#EXTM3U\n#EXTINF:-1,Due\nhttp://x/2\n';

void main() {
  late HttpServer server;
  late Directory tmp;
  late LibraryStore store;
  late PlaylistLoader loader;
  late RefreshScheduler sched;
  var body = one;
  var status = 200;
  var hits = 0;
  var now = DateTime.utc(2026, 12, 18, 9);

  setUp(() async {
    body = one;
    status = 200;
    hits = 0;
    now = DateTime.utc(2026, 12, 18, 9);
    tmp = Directory.systemTemp.createTempSync('sched');
    store = LibraryStore.inMemory();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((req) async {
        hits++;
        req.response
          ..statusCode = status
          ..write(body);
        await req.response.close();
      });
    loader = PlaylistLoader(
      store: store,
      cacheDir: '${tmp.path}/cache',
      idleTimeout: const Duration(seconds: 5),
      clock: () => now,
    );
    sched = RefreshScheduler(
      store: store,
      loader: loader,
      backoff: const RetryBackoff(
        base: Duration(minutes: 1),
        max: Duration(minutes: 10),
      ),
      clock: () => now,
    );
  });

  tearDown(() async {
    await sched.dispose();
    loader.close();
    await server.close(force: true);
    store.close();
    tmp.deleteSync(recursive: true);
  });

  PlaylistSource url({String id = 'u', int priority = 0}) => PlaylistSource(
    id: id,
    name: id,
    kind: SourceKind.url,
    location: 'http://127.0.0.1:${server.port}/$id.m3u',
    priority: priority,
    refreshInterval: const Duration(hours: 1),
  );

  List<String> titles(RefreshEvent e) => [
    for (final p in e.playlists)
      for (final x in p.document.entries) x.title,
  ];

  test('RetryBackoff raddoppia fino al massimo', () {
    const b = RetryBackoff(
      base: Duration(seconds: 30),
      max: Duration(minutes: 3),
    );
    expect(
      [for (var i = 1; i <= 5; i++) b.after(i).inSeconds],
      [30, 60, 120, 180, 180],
    );
    expect(b.after(1000), const Duration(minutes: 3));
  });

  test(
    'primo giro carica tutto, poi solo allo scadere dell\'intervallo',
    () async {
      store.saveSource(url());
      final first = await sched.refresh();
      expect(first.changed, {'u'});
      expect(titles(first), ['Uno']);
      expect(hits, 1);

      final idle = await sched.refresh();
      expect(idle.changed, isEmpty);
      expect(hits, 1); // intervallo non scaduto: nessuna richiesta

      now = now.add(const Duration(hours: 1));
      body = two;
      final due = await sched.refresh();
      expect(due.changed, {'u'});
      expect(titles(due), ['Due']);
      expect(hits, 2);
    },
  );

  test('"aggiorna ora" senza novità non ricostruisce la libreria', () async {
    store.saveSource(url());
    await sched.refresh();
    final e = await sched.refreshNow(sourceId: 'u');
    expect(hits, 2);
    expect(e.changed, isEmpty);
  });

  test(
    'errori: copia valida in uso e nuovi tentativi con attesa crescente',
    () async {
      store.saveSource(url());
      await sched.refresh();
      status = 503;
      now = now.add(const Duration(hours: 1));

      var e = await sched.refresh();
      expect(e.errors['u'], contains('503'));
      expect(titles(e), ['Uno']); // ultima copia valida
      expect(e.changed, isEmpty);
      expect(sched.retryAt('u'), now.add(const Duration(minutes: 1)));
      expect(hits, 2);

      now = now.add(const Duration(seconds: 30));
      await sched.refresh();
      expect(hits, 2); // in attesa

      now = now.add(const Duration(seconds: 30));
      await sched.refresh();
      expect(hits, 3);
      expect(sched.retryAt('u'), now.add(const Duration(minutes: 2)));

      status = 200;
      body = two;
      await sched.refreshNow(); // il manuale ignora l'attesa
      expect(hits, 4);
      expect(sched.retryAt('u'), isNull);
      expect(titles(await sched.refresh()), ['Due']);
    },
  );

  test('sorgente senza copia: errore, fuori dalla libreria', () async {
    status = 404;
    store.saveSource(url());
    final e = await sched.refresh();
    expect(e.playlists, isEmpty);
    expect(e.errors['u'], contains('404'));
  });

  test('aggiunte, rimosse, disabilitate, rinominate e riordinate', () async {
    store
      ..saveSource(url(id: 'a'))
      ..saveSource(url(id: 'b'));
    await sched.refresh();
    expect(hits, 2);

    // Solo vista: niente download, ma la libreria cambia.
    store.saveSource(url(id: 'b', priority: -1).copyWith(name: 'Bi'));
    var e = await sched.refresh();
    expect(hits, 2);
    expect(e.changed, {'b'});
    expect(e.playlists.last.source.name, 'Bi');

    store.saveSource(url(id: 'a').copyWith(enabled: false));
    e = await sched.refresh();
    expect(e.changed, {'a'});
    expect([for (final p in e.playlists) p.source.id], ['b']);

    store.saveSource(url(id: 'a')); // riabilitata: si ricarica
    store.removeSource('b');
    e = await sched.refresh();
    expect(e.changed, {'a', 'b'});
    expect([for (final p in e.playlists) p.source.id], ['a']);
    expect(hits, 3);

    // Indirizzo cambiato: ricarica subito.
    store.saveSource(
      url(id: 'a')
          .copyWith(location: 'http://127.0.0.1:${server.port}/nuovo.m3u'),
    );
    await sched.refresh();
    expect(hits, 4);
  });

  test('file cambiato su disco', () async {
    final path = '${tmp.path}/l.m3u';
    File(path).writeAsStringSync(one);
    store.saveSource(
      PlaylistSource(id: 'f', name: 'f', kind: SourceKind.file, location: path),
    );
    expect(titles(await sched.refresh()), ['Uno']);
    expect((await sched.refresh()).changed, isEmpty);
    File(path).writeAsStringSync('$two\n');
    final e = await sched.refresh();
    expect(e.changed, {'f'});
    expect(titles(e), ['Due']);
  });

  test('start, eventi e giri che non si sovrappongono', () async {
    store.saveSource(url());
    final events = <RefreshEvent>[];
    final sub = sched.events.listen(events.add);
    addTearDown(sub.cancel);
    final slow = RefreshScheduler(
      store: store,
      loader: loader,
      clock: () => now,
    );
    addTearDown(slow.dispose);
    final results = await Future.wait([slow.refresh(), slow.refreshNow()]);
    expect(results.first.changed, {'u'});
    expect(hits, 2); // in sequenza, nessuno perso

    await sched.start();
    expect(sched.isRunning, isTrue);
    await pumpEventQueue();
    expect(events, hasLength(1));
    sched.stop();
    expect(sched.isRunning, isFalse);

    final lib = LibraryBuilder().build(sched.playlists);
    expect(lib.allChannels.single.name, 'Uno');
  });
}
