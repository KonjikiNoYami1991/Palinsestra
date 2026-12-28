// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const good =
    '#EXTM3U\n#EXTINF:-1,Uno\nhttp://x/1\n#EXTINF:-1,Due\nhttp://x/2\n';
const better = '#EXTM3U\n#EXTINF:-1,Tre\nhttp://x/3\n';

void main() {
  late HttpServer server;
  late Directory tmp;
  late LibraryStore store;
  late PlaylistLoader loader;
  // Comportamento del server, modificabile dai test.
  var body = good;
  var status = 200;
  var etag = '"v1"';
  String? cacheControl;
  final seen = <HttpHeaders>[];
  var now = DateTime.utc(2026, 12, 17, 20);

  setUp(() async {
    body = good;
    status = 200;
    etag = '"v1"';
    cacheControl = null;
    seen.clear();
    tmp = Directory.systemTemp.createTempSync('loader');
    store = LibraryStore.inMemory();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((req) async {
        seen.add(req.headers);
        final res = req.response;
        if (cacheControl case final cc?) res.headers.set('cache-control', cc);
        if (status == 200 &&
            etag.isNotEmpty &&
            req.headers.value('if-none-match') == etag) {
          res.statusCode = 304;
        } else {
          res.statusCode = status;
          if (etag.isNotEmpty) res.headers.set('etag', etag);
          res.write(body);
        }
        await res.close();
      });
    loader = PlaylistLoader(
      store: store,
      cacheDir: '${tmp.path}/cache',
      idleTimeout: const Duration(seconds: 5),
      clock: () => now,
    );
  });

  tearDown(() async {
    loader.close();
    await server.close(force: true);
    store.close();
    tmp.deleteSync(recursive: true);
  });

  PlaylistSource urlSource({String query = 'username=io&password=segreto'}) =>
      PlaylistSource(
        id: 'u',
        name: 'Remota',
        kind: SourceKind.url,
        location: 'http://127.0.0.1:${server.port}/get.php?$query',
        refreshInterval: const Duration(hours: 6),
        userAgent: 'Prova/1.0',
      );

  List<String> titles(SourceLoad l) => [
    for (final e in l.playlist.document.entries) e.title,
  ];

  group('originali intatti', () {
    test('playlist da link: copia in cache e documento byte per byte', () async {
      body =
          '\uFEFF#EXTM3U x-tvg-url="http://e/g.xml"  ignota="1"\r\n'
          '#EXTINF:-1 tvg-id="uno" group-title="Italia | Sport" strano,Uno\r\n'
          '#EXTVLCOPT:http-user-agent=X\r\n'
          'http://x/1\r\n'
          '# commento\n'
          '#EXTINF:-1,Due\nhttp://x/2';
      final served = utf8.encode(body);
      final load = await loader.load(urlSource());
      expect(load.playlist.document.toBytes(), served);
      // Filtri, voci nascoste e libreria non scrivono nell'originale.
      store.setSourceFilter(
        'u',
        SourceFilter(
          excludedGroups: const {'italia'},
          excludedVariants: {const VariantKey('u', 'Due')},
        ),
      );
      LibraryBuilder(store.loadRules()).build([load.playlist]);
      expect(load.playlist.document.toBytes(), served);
      final cached = Directory('${tmp.path}/cache')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => !f.path.endsWith('.tmp'))
          .toList();
      expect(cached, isNotEmpty);
      for (final f in cached) {
        expect(f.readAsBytesSync(), served, reason: f.path);
      }
    });
  });

  group('URL', () {
    test('download, poi 304 condizionale, poi contenuto nuovo', () async {
      final s = urlSource();
      final first = await loader.load(s);
      expect(first.origin, LoadOrigin.downloaded);
      expect(titles(first), ['Uno', 'Due']);
      expect(seen.last.value('user-agent'), 'Prova/1.0');
      expect(seen.last.value('if-none-match'), isNull);
      expect(store.sourceStatus('u')!.entries, 2);

      final second = await loader.load(s);
      expect(second.origin, LoadOrigin.notModified);
      expect(seen.last.value('if-none-match'), '"v1"');
      expect(titles(second), ['Uno', 'Due']);

      body = better;
      etag = '"v2"';
      final third = await loader.load(s);
      expect(third.origin, LoadOrigin.downloaded);
      expect(titles(third), ['Tre']);
      expect(store.sourceStatus('u')!.etag, '"v2"');
    });

    test('force e URL cambiato non sono condizionali', () async {
      await loader.load(urlSource());
      await loader.load(urlSource(), force: true);
      expect(seen.last.value('if-none-match'), isNull);
      await loader.load(urlSource(query: 'altro=1'));
      expect(seen.last.value('if-none-match'), isNull);
    });

    test(
      'errore HTTP: ultima copia valida e errore senza credenziali',
      () async {
        await loader.load(urlSource());
        status = 500;
        final l = await loader.load(urlSource(), force: true);
        expect(l.origin, LoadOrigin.cache);
        expect(titles(l), ['Uno', 'Due']);
        final st = store.sourceStatus('u')!;
        expect(st.error, contains('HTTP 500'));
        expect(st.error, isNot(contains('segreto')));
        expect(st.errorAt, now);
        expect(st.entries, 2);

        status = 200; // torna a funzionare: l'errore sparisce
        await loader.load(urlSource(), force: true);
        expect(store.sourceStatus('u')!.error, isNull);
      },
    );

    test(
      'pagina HTML o playlist vuota non sostituiscono la copia buona',
      () async {
        await loader.load(urlSource());
        body =
            '\n  <!DOCTYPE html><html><body>Abbonamento scaduto</body></html>';
        var l = await loader.load(urlSource(), force: true);
        expect(l.origin, LoadOrigin.cache);
        expect(l.error, contains('HTML'));
        body = '#EXTM3U\n';
        l = await loader.load(urlSource(), force: true);
        expect(l.error, contains('nessun canale'));
        expect(titles(l), ['Uno', 'Due']);
      },
    );

    test('senza cache l\'errore arriva al chiamante', () async {
      status = 404;
      await expectLater(
        loader.load(urlSource()),
        throwsA(
          isA<SourceLoadException>()
              .having((e) => e.cause.toString(), 'causa', contains('404'))
              .having((e) => e.toString(), 'testo', isNot(contains('segreto'))),
        ),
      );
      expect(store.sourceStatus('u')!.error, contains('404'));
    });

    test('server irraggiungibile', () async {
      final s = PlaylistSource(
        id: 'z',
        name: 'Z',
        kind: SourceKind.url,
        location: 'http://127.0.0.1:1/x.m3u',
      );
      await expectLater(loader.load(s), throwsA(isA<SourceLoadException>()));
      expect(store.sourceStatus('z')!.error, startsWith('Rete'));
    });

    test('limite di dimensione', () async {
      final small = PlaylistLoader(
        store: store,
        cacheDir: '${tmp.path}/cache',
        maxBytes: 10,
      );
      addTearDown(small.close);
      await expectLater(
        small.load(urlSource()),
        throwsA(isA<SourceLoadException>()),
      );
    });

    test('intestazioni aggiunte dal decoratore (credenziali)', () async {
      final l = PlaylistLoader(
        store: store,
        cacheDir: '${tmp.path}/cache',
        decorate: (s, r) => r.headers.set('authorization', 'Bearer x'),
      );
      addTearDown(l.close);
      await l.load(urlSource());
      expect(seen.last.value('authorization'), 'Bearer x');
    });

    test('hasChanged rispetta l\'intervallo di aggiornamento', () async {
      final s = urlSource();
      expect(loader.hasChanged(s), isTrue);
      await loader.load(s);
      expect(loader.hasChanged(s), isFalse);
      now = now.add(const Duration(hours: 6));
      expect(loader.hasChanged(s), isTrue);
      expect(
        loader.hasChanged(s.copyWith(location: '${s.location}&x=1')),
        isTrue,
      );
      now = DateTime.utc(2026, 12, 17, 20);
    });
  });

  group('aggiornamento adattivo', () {
    const h = Duration(hours: 1);
    Duration? learned() => store.sourceStatus('u')!.nextInterval;

    test(
      'senza cambiamenti si allunga, con un cambiamento si accorcia',
      () async {
        final s = urlSource(); // ogni 6 h: limiti 1 h 30 min – 24 h
        await loader.load(s);
        expect(learned(), isNull);
        expect(loader.currentInterval(s), h * 6);
        await loader.load(s); // 304
        expect(learned(), h * 9);
        expect(store.sourceStatus('u')!.unchanged, 1);
        for (var i = 0; i < 6; i++) {
          await loader.load(s);
        }
        expect(learned(), h * 24, reason: 'mai oltre base × 4');
        expect(loader.nextCheckAt(s), now.add(h * 24));
        now = now.add(h * 9);
        expect(loader.hasChanged(s), isFalse, reason: 'ora vale 24 h, non 6');

        body = better;
        etag = '"v2"';
        await loader.load(s);
        expect(learned(), h * 12);
        expect(store.sourceStatus('u')!.unchanged, 0);
        for (var i = 0; i < 6; i++) {
          body = '$better#$i\n';
          etag = '"c$i"';
          await loader.load(s);
        }
        expect(
          learned(),
          const Duration(minutes: 90),
          reason: 'mai sotto base / 4',
        );
        now = DateTime.utc(2026, 12, 17, 20);
      },
    );

    test('stessi byte riscaricati non contano come cambiamento', () async {
      etag = ''; // server senza validatori
      final s = urlSource();
      await loader.load(s);
      final updated = store.sourceStatus('u')!.updatedAt;
      now = now.add(h * 7);
      await loader.load(s);
      expect(store.sourceStatus('u')!.updatedAt, updated);
      expect(learned(), h * 9);
      await loader.load(s, force: true); // anche "Aggiorna ora"
      expect(store.sourceStatus('u')!.unchanged, 2);
      now = DateTime.utc(2026, 12, 17, 20);
    });

    test('rispetta max-age del server e la scelta di non adattare', () async {
      cacheControl = 'public, max-age=72000'; // 20 h
      final s = urlSource();
      await loader.load(s);
      await loader.load(s);
      expect(learned(), h * 20);
      expect(store.sourceStatus('u')!.serverFresh, h * 20);

      final fixed = s.copyWith(adaptive: false);
      expect(loader.currentInterval(fixed), h * 6);
      store.saveSource(fixed);
      expect(store.sources().single.adaptive, isFalse);
      // Un errore non fa dimenticare ciò che si è imparato.
      status = 500;
      await loader.load(s);
      expect(learned(), h * 20);
      expect(store.sourceStatus('u')!.error, isNotNull);
    });

    test('regole e intestazioni', () {
      const a = AdaptiveRefresh();
      expect(a.bounds(h * 12), (min: h * 3, max: h * 48));
      expect(a.bounds(h), (min: const Duration(minutes: 30), max: h * 4));
      expect(a.bounds(const Duration(days: 30)).max, const Duration(days: 30));
      expect(a.effective(h * 12, h * 100), h * 48);
      final t = DateTime.utc(2026, 12, 19, 10);
      expect(
        serverFreshness(cacheControl: 'max-age=60', now: t),
        const Duration(minutes: 1),
      );
      expect(
        serverFreshness(cacheControl: 'no-cache, max-age=60', now: t),
        isNull,
      );
      expect(serverFreshness(cacheControl: 'max-age=0', now: t), isNull);
      expect(
        serverFreshness(
          expires: 'Sat, 19 Dec 2026 12:00:00 GMT',
          date: 'Sat, 19 Dec 2026 11:00:00 GMT',
          now: t,
        ),
        h,
      );
      expect(serverFreshness(expires: '0', now: t), isNull);
    });
  });

  group('file', () {
    test('lettura, cambiamenti e copia di riserva se sparisce', () async {
      final path = '${tmp.path}/lista.m3u';
      File(path).writeAsStringSync(good);
      final s = PlaylistSource(
        id: 'f/1', // id con caratteri non sicuri per un nome di file
        name: 'Locale',
        kind: SourceKind.file,
        location: path,
      );
      expect(loader.hasChanged(s), isTrue);
      final l = await loader.load(s);
      expect(l.origin, LoadOrigin.file);
      expect(titles(l), ['Uno', 'Due']);
      expect(loader.hasChanged(s), isFalse);

      File(path).writeAsStringSync(better + better);
      expect(loader.hasChanged(s), isTrue);
      expect(titles(await loader.load(s)), ['Tre', 'Tre']);

      File(path).deleteSync();
      expect(loader.hasChanged(s), isTrue);
      final fb = await loader.load(s);
      expect(fb.origin, LoadOrigin.cache);
      expect(titles(fb), ['Tre', 'Tre']);
      expect(fb.error, startsWith('File'));

      loader.forget('f/1');
      await expectLater(loader.load(s), throwsA(isA<SourceLoadException>()));
    });
  });

  test('loadAll: ordine, sorgenti disabilitate, errori isolati', () async {
    final path = '${tmp.path}/a.m3u';
    File(path).writeAsStringSync(better);
    final res = await loader.loadAll([
      urlSource(),
      PlaylistSource(
        id: 'off',
        name: 'off',
        kind: SourceKind.file,
        location: path,
        enabled: false,
      ),
      PlaylistSource(id: 'f', name: 'f', kind: SourceKind.file, location: path),
      PlaylistSource(
        id: 'no',
        name: 'no',
        kind: SourceKind.file,
        location: '${tmp.path}/manca.m3u',
      ),
    ]);
    expect([for (final r in res) r.source.id], ['u', 'f', 'no']);
    expect(res[0].load!.origin, LoadOrigin.downloaded);
    expect(res[1].load!.origin, LoadOrigin.file);
    expect(res[2].load, isNull);
    expect(res[2].error, isA<SourceLoadException>());

    final lib = LibraryBuilder().build([
      for (final r in res)
        if (r.load case final l?) l.playlist,
    ]);
    expect([for (final c in lib.allChannels) c.name], ['Uno', 'Due', 'Tre']);
  });

  group('URL e credenziali', () {
    test('redactUrl', () {
      expect(
        redactUrl('http://io:pw@h.it/get.php?username=io&password=pw&type=m3u'),
        'http://***@h.it/get.php?username=***&password=***&type=m3u',
      );
      expect(redactUrl('http://h.it/a.m3u'), 'http://h.it/a.m3u');
      expect(redactUrl('/percorso/file.m3u'), '/percorso/file.m3u');
    });
    test('coverLink', () {
      for (final (url, shown) in [
        ('http://h.it/live/io/pw/12.ts', 'http://h.it/live/***/***/12.ts'),
        ('http://h.it/io/pw/12', 'http://h.it/***/***/12'),
        (
          'http://h.it:80/io/pw/12.ts|User-Agent=X&Cookie=a%3Db',
          'http://h.it:80/***/***/12.ts|User-Agent=X&Cookie=***',
        ),
        ('rtsp://io:p w@h.it/a b?q=1', 'rtsp://***@h.it/a b?q=1'),
        (
          'http://h.it/a.m3u8?id=3&hdToken=x&key=y',
          'http://h.it/a.m3u8?id=3&hdToken=***&key=***',
        ),
        ('http://h.it/hls/rai/uno.m3u8', 'http://h.it/hls/rai/uno.m3u8'),
        ('udp://@239.0.0.1:1234', 'udp://@239.0.0.1:1234'),
        (
          'plugin://plugin.video.wltvhelper/?play/rai/Rai 1',
          'plugin://plugin.video.wltvhelper/?play/rai/Rai 1',
        ),
      ]) {
        expect(coverLink(url), shown);
      }
    });
    test('urlHasCredentials', () {
      expect(urlHasCredentials('http://h.it/x?Token=1'), isTrue);
      expect(urlHasCredentials('http://u:p@h.it/x'), isTrue);
      expect(urlHasCredentials('http://h.it/x?type=m3u'), isFalse);
    });
  });

  test('archivio v1 migrato a v2 senza perdere le sorgenti', () {
    final path = '${tmp.path}/v1.db';
    final raw = sqlite3.open(path)
      ..execute('''
        CREATE TABLE setting(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE source(id TEXT PRIMARY KEY, position INTEGER NOT NULL,
          name TEXT NOT NULL, kind TEXT NOT NULL, location TEXT NOT NULL,
          enabled INTEGER NOT NULL, priority INTEGER NOT NULL, refresh_s INTEGER);
        INSERT INTO source VALUES ('a', 0, 'A', 'url', 'http://h', 1, 0, NULL);
        PRAGMA user_version = 1;
      ''');
    raw.close();
    final s = LibraryStore.open(path);
    addTearDown(s.close);
    expect(s.sources().single.userAgent, isNull);
    s.saveSource(s.sources().single.copyWith(userAgent: 'UA'));
    expect(s.sources().single.userAgent, 'UA');
    expect(s.sourceStatus('a'), isNull);
    final st = SourceStatus(entries: 3, checkedAt: DateTime.utc(2026));
    s.saveSourceStatus('a', st);
    expect(s.sourceStatus('a')!.checkedAt, DateTime.utc(2026));

    // Eliminare la sorgente elimina anche il suo stato.
    final mem = LibraryStore.inMemory()
      ..saveSource(s.sources().single)
      ..saveSourceStatus('a', st)
      ..removeSource('a');
    addTearDown(mem.close);
    expect(mem.sourceStatus('a'), isNull);
  });
}
