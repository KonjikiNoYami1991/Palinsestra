// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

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

  String base() => 'http://127.0.0.1:${server.port}';
  final evening = DateTime.utc(2026, 12, 17, 20, 30);

  test('configurazione salvata e migrata', () {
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

  test('URL: intervallo, 304, errori con attesa crescente', () async {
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

    // Intervallo non scaduto: nessuna richiesta.
    now = now.add(const Duration(hours: 1));
    e = await scheduler.refresh();
    expect(e.guideChanged, isFalse);
    expect(requests, hasLength(1));

    // Scaduto: richiesta condizionale, 304.
    now = now.add(const Duration(hours: 6));
    e = await scheduler.refresh();
    expect(requests, hasLength(2));
    expect(e.updated, isEmpty);

    // Errore: restano i dati, attesa crescente (base 5 min).
    now = now.add(const Duration(hours: 6));
    status = 500;
    e = await scheduler.refresh();
    expect(e.errors['web'], 'HTTP 500');
    expect(store.sourceInfo('web')!.error, 'HTTP 500');
    expect(titleAt(evening), 'Primo');
    expect(scheduler.retryAt('web'), now.add(const Duration(minutes: 5)));
    await scheduler.refresh();
    expect(requests, hasLength(3), reason: 'in attesa: nessun tentativo');

    // Passata l'attesa: contenuto nuovo, errore azzerato.
    now = now.add(const Duration(minutes: 5));
    status = 200;
    etag = '"v2"';
    body = guide('Secondo');
    e = await scheduler.refresh();
    expect(e.updated, {'web'});
    expect(titleAt(evening), 'Secondo');
    expect(store.sourceInfo('web')!.error, isNull);
    expect(scheduler.retryAt('web'), isNull);

    // "Aggiorna ora": non condizionale, anche se l'intervallo non è scaduto.
    await scheduler.refreshNow(name: 'web');
    expect(requests.last.headers.value('if-none-match'), isNull);
  });

  test(
    'credenziali: solo nella richiesta, mai salvate o nei messaggi',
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

  test('file: reimportazione quando cambia, errore se sparisce', () async {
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
    expect(titleAt(evening), 'Cambiato!', reason: 'restano i dati');
  });

  test('XMLTV troncato: errore, resta la versione precedente', () async {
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

  test('pulizia dei programmi vecchi', () async {
    await scheduler.dispose();
    scheduler = EpgScheduler(store: store, updater: updater, clock: () => now);
    body = guide('Vecchio', day: '20261210');
    store.saveFeed(
      EpgFeed(name: 'web', kind: EpgFeedKind.url, location: '${base()}/g'),
    );
    final e = await scheduler.refresh();
    expect(e.updated, {'web'});
    expect(e.pruned, 1);
  });
}
