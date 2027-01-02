// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:test/test.dart';

String guide(String title, {String day = '20261217'}) =>
    '''<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="c1"><display-name>Uno</display-name></channel>
  <programme start="${day}200000 +0000" stop="${day}210000 +0000" channel="c1">
    <title>$title</title>
  </programme>
</tv>
''';

void main() {
  late HttpServer server;
  late Directory tmp;
  late EpgStore store;
  late EpgUpdater updater;
  late EpgScheduler scheduler;
  final requests = <HttpRequest>[];
  var body = guide('Primo');
  var status = 200;
  var etag = '"v1"';
  var now = DateTime.utc(2026, 12, 17, 12);

  String titleAt(DateTime t) => store.nowNext('c1', t).now?.title ?? '-';

  setUp(() async {
    requests.clear();
    body = guide('Primo');
    status = 200;
    etag = '"v1"';
    now = DateTime.utc(2026, 12, 17, 12);
    tmp = Directory.systemTemp.createTempSync('epgsched');
    store = EpgStore.inMemory()..clock = () => now;
    updater = EpgUpdater(store, idleTimeout: const Duration(seconds: 5));
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((req) async {
        requests.add(req);
        final res = req.response;
        if (status == 200 && req.headers.value('if-none-match') == etag) {
          res.statusCode = 304;
        } else {
          res.statusCode = status;
          res.headers.set('etag', etag);
          res.write(body);
        }
        await res.close();
      });
    scheduler = EpgScheduler(
      store: store,
      updater: updater,
      keepPast: null,
      clock: () => now,
    );
  });

  tearDown(() async {
    await scheduler.dispose();
    updater.close();
    await server.close(force: true);
    store.close();
    tmp.deleteSync(recursive: true);
  });

  String xmltvTime(DateTime t) =>
      '${t.toIso8601String().substring(0, 19).replaceAll(RegExp('[-:T]'), '')}'
      ' +0000';
  String base() => 'http://127.0.0.1:${server.port}';
  final evening = DateTime.utc(2026, 12, 17, 20, 30);

  test('if a server does not answer it is the turn of the others', () async {
    final dead = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var asked = 0;
    dead.listen((req) {
      asked++;
      req.response.statusCode = 404;
      req.response.close().ignore();
    });
    addTearDown(() => dead.close(force: true));
    final feed = EpgFeed(
      name: 'web',
      kind: EpgFeedKind.url,
      location: 'http://127.0.0.1:${dead.port}/g',
      mirrors: ['${base()}/g'],
    );
    store.saveFeed(feed);
    expect(store.feeds().single, feed);
    expect((await scheduler.refresh()).updated, {'web'});
    expect(titleAt(evening), 'Primo');
    expect(store.sourceInfo('web')!.error, isNull);
    // Not due yet; then the mirror's copy is still the good one.
    await scheduler.refresh();
    expect((asked, requests.length), (1, 1));
    now = now.add(const Duration(hours: 13));
    expect((await scheduler.refresh()).errors, isEmpty);
    expect(requests.last.headers.value('if-none-match'), '"v1"');
    // None answers: the reason is the first one's.
    status = 500;
    now = now.add(const Duration(hours: 13));
    expect((await scheduler.refresh()).errors['web'], 'HTTP 404');
  });

  test('a server that accepts and never answers: the next guide', () async {
    final mute = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((_) {});
    addTearDown(mute.close);
    final quick = EpgUpdater(
      store,
      idleTimeout: const Duration(milliseconds: 300),
    );
    final hasty = EpgScheduler(
      store: store,
      updater: quick,
      keepPast: null,
      clock: () => now,
    );
    addTearDown(hasty.dispose);
    for (final (name, port) in [('mute', mute.port), ('web', server.port)]) {
      store.saveFeed(
        EpgFeed(
          name: name,
          kind: EpgFeedKind.url,
          location: 'http://127.0.0.1:$port/g',
        ),
      );
    }
    final end = await hasty.refresh().timeout(const Duration(seconds: 5));
    expect(end.updated, {'web'});
    expect(end.errors.keys, ['mute']);
  });

  test('an answer without programmes does not empty the guide', () async {
    store.saveFeed(
      EpgFeed(name: 'web', kind: EpgFeedKind.url, location: '${base()}/g'),
    );
    await scheduler.refresh();
    etag = '"v2"';
    for (final answer in [
      '<tv></tv>',
      '<html><body><p>Account expired</p></body></html>',
      '<error>busy</error>',
    ]) {
      body = answer;
      final end = await scheduler.refreshNow();
      expect(end.errors.keys, ['web'], reason: answer);
      expect(titleAt(evening), 'Primo', reason: answer);
    }
    body = guide('Secondo');
    expect((await scheduler.refreshNow()).errors, isEmpty);
    expect(titleAt(evening), 'Secondo');
  });

  test('guides removed during a round do not come back', () async {
    final gate = Completer<void>(), arrived = Completer<void>();
    final slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    slow.listen((req) async {
      arrived.complete();
      await gate.future;
      req.response.write(guide('Tardi'));
      await req.response.close();
    });
    addTearDown(() => slow.close(force: true));
    for (final (name, url) in [
      ('a', 'http://127.0.0.1:${slow.port}/g'),
      ('b', '${base()}/g'),
    ]) {
      store.saveFeed(EpgFeed(name: name, kind: EpgFeedKind.url, location: url));
    }
    final round = scheduler.refresh();
    await arrived.future;
    store
      ..removeSource('a')
      ..removeSource('b');
    gate.complete();
    expect((await round).updated, isEmpty);
    expect(store.sourceInfos(), isEmpty);
    expect(titleAt(evening), '-');
    expect(requests, isEmpty);
  });

  test('closing during an import: at once, the data of before stays', () async {
    final file = File('${tmp.path}/g.xml')..writeAsStringSync(guide('Primo'));
    store.saveFeed(
      EpgFeed(name: 'a', kind: EpgFeedKind.file, location: file.path),
    );
    await scheduler.refresh();
    // Large enough for the closing to arrive halfway.
    final at = DateTime.utc(2026, 12, 17, 20);
    String when(int i) => xmltvTime(at.add(Duration(minutes: i)));
    file.writeAsStringSync(
      '<tv>${[for (var i = 0; i < 200000; i++) '<programme start="${when(i)}" '
            'channel="c1"><title>Secondo</title></programme>'].join()}</tv>',
    );
    final round = scheduler.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await scheduler.dispose();
    expect((await round).updated, isEmpty);
    expect(titleAt(at), 'Primo');
    expect(store.sourceInfo('a')!.error, isNull);
  });

  test('configuration saved and migrated', () {
    const f = EpgFeed(
      name: 'a',
      kind: EpgFeedKind.url,
      location: 'http://h/x.xml',
      refreshInterval: null,
    );
    store.saveFeed(f);
    store.saveFeed(
      const EpgFeed(name: 'b', kind: EpgFeedKind.file, location: '/g.xml'),
    );
    expect(store.feeds().first, f);
    expect(store.feeds().last.refreshInterval, const Duration(hours: 12));
    store.setPriorities(['b']);
    expect([for (final f in store.feeds()) f.name], ['b', 'a']);
  });

  test('URL: interval, 304, errors with a growing wait', () async {
    store.saveFeed(
      EpgFeed(
        name: 'web',
        kind: EpgFeedKind.url,
        location: '${base()}/guida.xml',
        refreshInterval: const Duration(hours: 6),
      ),
    );
    var e = await scheduler.refresh();
    expect(e.updated, {'web'});
    expect(titleAt(evening), 'Primo');

    // Interval not expired: no request.
    now = now.add(const Duration(hours: 1));
    e = await scheduler.refresh();
    expect(e.guideChanged, isFalse);
    expect(requests, hasLength(1));

    // Expired: conditional request, 304.
    now = now.add(const Duration(hours: 6));
    e = await scheduler.refresh();
    expect(requests, hasLength(2));
    expect(e.updated, isEmpty);

    // Error: the data stays, growing wait (base 5 min).
    now = now.add(const Duration(hours: 6));
    status = 500;
    e = await scheduler.refresh();
    expect(e.errors['web'], 'HTTP 500');
    expect(store.sourceInfo('web')!.error, 'HTTP 500');
    expect(titleAt(evening), 'Primo');
    expect(scheduler.retryAt('web'), now.add(const Duration(minutes: 5)));
    await scheduler.refresh();
    expect(requests, hasLength(3), reason: 'waiting: no attempt');

    // Wait over: new content, error cleared.
    now = now.add(const Duration(minutes: 5));
    status = 200;
    etag = '"v2"';
    body = guide('Secondo');
    e = await scheduler.refresh();
    expect(e.updated, {'web'});
    expect(titleAt(evening), 'Secondo');
    expect(store.sourceInfo('web')!.error, isNull);
    expect(scheduler.retryAt('web'), isNull);

    // "Update now": not conditional, even if the interval has not expired.
    await scheduler.refreshNow(name: 'web');
    expect(requests.last.headers.value('if-none-match'), isNull);
  });

  test(
    'credentials: only in the request, never saved or in messages',
    () async {
      store.saveFeed(
        EpgFeed(
          name: 'x',
          kind: EpgFeedKind.url,
          location:
              '${base()}/xmltv.php?username={{username}}&password={{password}}',
        ),
      );
      await scheduler.dispose();
      scheduler = EpgScheduler(
        store: store,
        updater: updater,
        keepPast: null,
        clock: () => now,
        resolve: (f) => EpgRequest(
          Uri.parse(
            f.location
                .replaceAll('{{username}}', 'io')
                .replaceAll('{{password}}', 'pw-segreta'),
          ),
          headers: {'x-token': 'tok-segreto'},
          secrets: ['io', 'pw-segreta', 'tok-segreto'],
        ),
      );
      await scheduler.refresh();
      expect(requests.last.uri.queryParameters['password'], 'pw-segreta');
      expect(requests.last.headers.value('x-token'), 'tok-segreto');
      expect(store.sourceInfo('x')!.url, isNot(contains('pw-segreta')));

      status = 403;
      final e = await scheduler.refreshNow();
      expect(e.errors['x'], 'HTTP 403');
    },
  );

  test('file: reimport when it changes, error if it disappears', () async {
    final f = File('${tmp.path}/guida.xml')..writeAsStringSync(guide('Primo'));
    store.saveFeed(
      EpgFeed(name: 'f', kind: EpgFeedKind.file, location: f.path),
    );
    expect((await scheduler.refresh()).updated, {'f'});
    expect((await scheduler.refresh()).updated, isEmpty);

    f
      ..writeAsStringSync(guide('Cambiato!'))
      ..setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
    expect((await scheduler.refresh()).updated, {'f'});
    expect(titleAt(evening), 'Cambiato!');

    f.deleteSync();
    final e = await scheduler.refresh();
    expect(e.errors['f'], startsWith('File:'));
    expect(titleAt(evening), 'Cambiato!', reason: 'the data stay');
  });

  test('truncated XMLTV: error, the previous version stays', () async {
    store.saveFeed(
      EpgFeed(name: 'web', kind: EpgFeedKind.url, location: '${base()}/g'),
    );
    await scheduler.refresh();
    body = guide('Nuovo').substring(0, 120);
    etag = '"rotto"';
    final e = await scheduler.refreshNow();
    expect(e.errors['web'], startsWith('XMLTV non valido'));
    expect(titleAt(evening), 'Primo');
  });

  test('cleanup of old programmes', () async {
    await scheduler.dispose();
    scheduler = EpgScheduler(store: store, updater: updater, clock: () => now);
    body = guide('Vecchio', day: '20261201');
    store.saveFeed(
      EpgFeed(name: 'web', kind: EpgFeedKind.url, location: '${base()}/g'),
    );
    final e = await scheduler.refresh();
    expect(e.updated, {'web'});
    expect(e.pruned, 1);
  });
}
