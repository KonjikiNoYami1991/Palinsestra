// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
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

  test('RetryBackoff doubles up to the maximum', () {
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

  test('the first round loads everything, then only when it expires', () async {
    store.saveSource(url());
    final first = await sched.refresh();
    expect(first.changed, {'u'});
    expect(titles(first), ['Uno']);
    expect(hits, 1);

    final idle = await sched.refresh();
    expect(idle.changed, isEmpty);
    expect(hits, 1); // interval not expired: no request

    now = now.add(const Duration(hours: 1));
    body = two;
    final due = await sched.refresh();
    expect(due.changed, {'u'});
    expect(titles(due), ['Due']);
    expect(hits, 2);
  });

  test(
    'copies shown before the first round, which checks them anyway',
    () async {
      store.saveSource(url());
      expect(sched.showCopies().playlists, isEmpty);
      await sched.refresh();

      final again = RefreshScheduler(
        store: store,
        loader: loader,
        clock: () => now,
      );
      addTearDown(again.dispose);
      final copies = again.showCopies();
      expect(copies.changed, {'u'});
      expect(titles(copies), ['Uno']);
      expect(hits, 1); // no request

      final same = await again.refresh();
      expect(hits, 2);
      expect(same.changed, isEmpty);
      expect(titles(same), ['Uno']);
      await again.refresh();
      expect(hits, 2);

      // The link changed: the old copy is not its content.
      store.saveSource(url().copyWith(location: '${url().location}?x'));
      final other = RefreshScheduler(store: store, loader: loader);
      addTearDown(other.dispose);
      expect(other.showCopies().playlists, isEmpty);
    },
  );

  test('"update now" with nothing new does not rebuild the library', () async {
    store.saveSource(url());
    await sched.refresh();
    final e = await sched.refreshNow(sourceId: 'u');
    expect(hits, 2);
    expect(e.changed, isEmpty);
  });

  test(
    'errors: valid copy in use and new attempts with a growing wait',
    () async {
      store.saveSource(url());
      await sched.refresh();
      status = 503;
      now = now.add(const Duration(hours: 1));

      var e = await sched.refresh();
      expect(e.errors['u'], contains('503'));
      expect(titles(e), ['Uno']); // last valid copy
      expect(e.changed, isEmpty);
      expect(sched.retryAt('u'), now.add(const Duration(minutes: 1)));
      expect(hits, 2);

      now = now.add(const Duration(seconds: 30));
      await sched.refresh();
      expect(hits, 2); // waiting

      now = now.add(const Duration(seconds: 30));
      await sched.refresh();
      expect(hits, 3);
      expect(sched.retryAt('u'), now.add(const Duration(minutes: 2)));

      status = 200;
      body = two;
      await sched.refreshNow(); // the manual one ignores the wait
      expect(hits, 4);
      expect(sched.retryAt('u'), isNull);
      expect(titles(await sched.refresh()), ['Due']);
    },
  );

  test('source without a copy: error, out of the library', () async {
    status = 404;
    store.saveSource(url());
    final e = await sched.refresh();
    expect(e.playlists, isEmpty);
    expect(e.errors['u'], contains('404'));
  });

  test('added, removed, disabled, renamed and reordered', () async {
    store
      ..saveSource(url(id: 'a'))
      ..saveSource(url(id: 'b'));
    await sched.refresh();
    expect(hits, 2);

    // View only: no download, but the library changes.
    store.saveSource(url(id: 'b', priority: -1).copyWith(name: 'Bi'));
    var e = await sched.refresh();
    expect(hits, 2);
    expect(e.changed, {'b'});
    expect(e.playlists.last.source.name, 'Bi');

    store.saveSource(url(id: 'a').copyWith(enabled: false));
    e = await sched.refresh();
    expect(e.changed, {'a'});
    expect([for (final p in e.playlists) p.source.id], ['b']);

    store.saveSource(url(id: 'a')); // enabled again: it is reloaded
    store.removeSource('b');
    e = await sched.refresh();
    expect(e.changed, {'a', 'b'});
    expect([for (final p in e.playlists) p.source.id], ['a']);
    expect(hits, 3);

    // Changed address: it reloads right away.
    store.saveSource(
      url(id: 'a')
          .copyWith(location: 'http://127.0.0.1:${server.port}/nuovo.m3u'),
    );
    await sched.refresh();
    expect(hits, 4);
  });

  group('a server that accepts and never answers', () {
    late ServerSocket mute;
    late RefreshScheduler hasty;
    setUp(() async {
      mute = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((_) {});
      addTearDown(mute.close);
      hasty = RefreshScheduler(
        store: store,
        loader: loader,
        patience: const Duration(milliseconds: 300),
        clock: () => now,
      );
      addTearDown(hasty.dispose);
    });
    PlaylistSource silent() =>
        url(id: 'mute')
            .copyWith(location: 'http://127.0.0.1:${mute.port}/mute.m3u');

    test('the other playlists do not wait for it', () async {
      store
        ..saveSource(silent())
        ..saveSource(url());
      final time = Stopwatch()..start();
      expect(titles(await hasty.start()), ['Uno']);
      // Adding, updating and removing meanwhile.
      store.saveSource(url(id: 'new'));
      expect((await hasty.refresh()).changed, {'new'});
      body = two;
      expect((await hasty.refreshNow(sourceId: 'u')).changed, {'u'});
      store.removeSource('u');
      expect((await hasty.refresh()).changed, {'u'});
      expect(time.elapsed, lessThan(const Duration(seconds: 4)));
      // Its error arrives by itself.
      final end = await hasty.events.firstWhere((e) => e.errors.isNotEmpty);
      expect(end.errors.keys, ['mute']);
      expect(hasty.retryAt('mute'), isNotNull);
    });

    test('closing does not wait for it, nor calls it an error', () async {
      store.saveSource(silent());
      await hasty.start();
      final time = Stopwatch()..start();
      await hasty.dispose();
      expect(time.elapsed, lessThan(const Duration(seconds: 2)));
      expect(store.sourceStatus('mute')?.error, isNull);
    });
  });

  test('address changed or playlist removed during its download', () async {
    final gate = Completer<void>();
    final asked = Completer<void>();
    final slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => slow.close(force: true));
    slow.listen((req) async {
      if (!asked.isCompleted) asked.complete();
      await gate.future;
      req.response.write(two);
      await req.response.close();
    });
    PlaylistSource old(String id) =>
        url(id: id).copyWith(location: 'http://127.0.0.1:${slow.port}/$id');
    store
      ..saveSource(old('a'))
      ..saveSource(old('b'));
    final first = sched.refresh();
    await asked.future;
    store
      ..saveSource(url(id: 'a'))
      ..removeSource('b');
    final second = sched.refresh();
    gate.complete();
    await first;
    expect(titles(await second), ['Uno']);
    expect(sched.playlists.map((p) => p.source.id), ['a']);
    expect(Directory('${tmp.path}/cache').listSync().map((f) => f.path), [
      endsWith('/a.m3u'),
    ]);
  });

  test('file changed on disk', () async {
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

  test('start, events and rounds that do not overlap', () async {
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
    expect(hits, 2); // in sequence, none lost

    await sched.start();
    expect(sched.isRunning, isTrue);
    await pumpEventQueue();
    expect(events, hasLength(1));
    sched.stop();
    expect(sched.isRunning, isFalse);

    final lib = const LibraryBuilder().build(sched.playlists);
    expect(lib.allChannels.single.name, 'Uno');
  });
}
