// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:test/test.dart';

const good =
    '#EXTM3U\n#EXTINF:-1,Uno\nhttp://x/1\n#EXTINF:-1,Due\nhttp://x/2\n';
const better = '#EXTM3U\n#EXTINF:-1,Tre\nhttp://x/3\n';

void main() {
  late HttpServer server;
  late Directory tmp;
  late LibraryStore store;
  late PlaylistLoader loader;
  // Behaviour of the server, changeable by the tests.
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

  group('originals intact', () {
    test('playlist from link: cached copy and byte-for-byte document', () async {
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
      // Filters, hidden entries and library do not write to the original.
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
    test('download, then conditional 304, then new content', () async {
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

    test('force and a changed URL are not conditional', () async {
      await loader.load(urlSource());
      await loader.load(urlSource(), force: true);
      expect(seen.last.value('if-none-match'), isNull);
      await loader.load(urlSource(query: 'altro=1'));
      expect(seen.last.value('if-none-match'), isNull);
    });

    test('HTTP error: last valid copy and error without credentials', () async {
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

      status = 200; // it works again: the error disappears
      await loader.load(urlSource(), force: true);
      expect(store.sourceStatus('u')!.error, isNull);
    });

    test('HTML page or empty playlist do not replace the good copy', () async {
      await loader.load(urlSource());
      body = '\n  <!DOCTYPE html><html><body>Abbonamento scaduto</body></html>';
      var l = await loader.load(urlSource(), force: true);
      expect(l.origin, LoadOrigin.cache);
      expect(l.error, contains('HTML'));
      body = '#EXTM3U\n';
      l = await loader.load(urlSource(), force: true);
      expect(l.error, contains('nessun canale'));
      expect(titles(l), ['Uno', 'Due']);
    });

    test('a JSON list becomes M3U, from the copy too', () async {
      body = '[{"name":"Uno","url":"http://x/1"}]';
      var l = await loader.load(urlSource());
      expect(titles(l), ['Uno']);
      l = await loader.load(urlSource()); // 304: the copy is read
      expect(l.origin, LoadOrigin.notModified);
      expect(titles(l), ['Uno']);
      body = '{"error":"scaduto"}';
      l = await loader.load(urlSource(), force: true);
      expect(l.origin, LoadOrigin.cache);
      expect(l.error, contains('JSON'));
      expect(titles(l), ['Uno']);
    });

    test('without a cache the error reaches the caller', () async {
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

    test('unreachable server', () async {
      final s = const PlaylistSource(
        id: 'z',
        name: 'Z',
        kind: SourceKind.url,
        location: 'http://127.0.0.1:1/x.m3u',
      );
      await expectLater(loader.load(s), throwsA(isA<SourceLoadException>()));
      expect(store.sourceStatus('z')!.error, startsWith('Rete'));
    });

    test('size limit', () async {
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

    test('headers added by the decorator (credentials)', () async {
      final l = PlaylistLoader(
        store: store,
        cacheDir: '${tmp.path}/cache',
        decorate: (s, r) => r.headers.set('authorization', 'Bearer x'),
      );
      addTearDown(l.close);
      await l.load(urlSource());
      expect(seen.last.value('authorization'), 'Bearer x');
    });

    test('a sentence instead of the playlist: the good copy stays', () async {
      await loader.load(urlSource());
      etag = '';
      for (final answer in [
        'Account expired',
        'INVALID_USERNAME_OR_PASSWORD\n',
        'Error: too many connections, try later.',
        '#EXTM3U\nAccount expired',
      ]) {
        body = answer;
        final load = await loader.load(urlSource());
        expect(titles(load), ['Uno', 'Due'], reason: answer);
        expect(load.isFallback, isTrue, reason: answer);
      }
      // Lists of addresses only are playlists too.
      for (final list in ['http://x/1\nhttp://x/2', r'C:\Video\film.mkv']) {
        body = list;
        expect((await loader.load(urlSource())).isFallback, isFalse);
      }
    });

    test('compressed playlist, and a header written twice', () async {
      final packed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(packed.close);
      final data = gzip.encode(utf8.encode(good));
      packed.listen((s) async {
        s.listen((_) {});
        s.write(
          'HTTP/1.1 200 OK\r\nCache-Control: no-store, max-age=0\r\n'
          'Cache-Control: post-check=0, pre-check=0\r\n'
          'Content-Length: ${data.length}\r\nConnection: close\r\n\r\n',
        );
        s.add(data);
        await s.flush();
        await s.close();
      });
      final load = await loader.load(
        urlSource().copyWith(
          location: 'http://127.0.0.1:${packed.port}/l.m3u.gz',
        ),
      );
      expect(load.error, isNull);
      expect(titles(load), ['Uno', 'Due']);
    });

    test('hasChanged respects the update interval', () async {
      final s = urlSource();
      expect(await loader.hasChanged(s), isTrue);
      await loader.load(s);
      expect(await loader.hasChanged(s), isFalse);
      now = now.add(const Duration(hours: 6));
      expect(await loader.hasChanged(s), isTrue);
      expect(
        await loader.hasChanged(s.copyWith(location: '${s.location}&x=1')),
        isTrue,
      );
      now = DateTime.utc(2026, 12, 17, 20);
    });

    test('data saving: once a day at most, except at home', () {
      addTearDown(() => NetworkOptions.current = const NetworkOptions());
      NetworkOptions.current = const NetworkOptions(saving: true);
      const h = Duration(hours: 1);
      expect(loader.currentInterval(urlSource()), h * 6, reason: 'at home');
      expect(NetworkOptions.interval('https://tv.example/l', h), h * 24);
      expect(NetworkOptions.interval('https://tv.example/l', h * 72), h * 72);
      expect(NetworkOptions.interval('http://192.168.1.5/l', h), h);
    });
  });

  group('adaptive update', () {
    const h = Duration(hours: 1);
    Duration? learned() => store.sourceStatus('u')!.nextInterval;

    test('without changes it grows longer, with a change shorter', () async {
      final s = urlSource(); // every 6 h: limits 1 h 30 min – 24 h
      await loader.load(s);
      expect(learned(), isNull);
      expect(loader.currentInterval(s), h * 6);
      await loader.load(s); // 304
      expect(learned(), h * 9);
      expect(store.sourceStatus('u')!.unchanged, 1);
      for (var i = 0; i < 6; i++) {
        await loader.load(s);
      }
      expect(learned(), h * 24, reason: 'never beyond base × 4');
      expect(loader.nextCheckAt(s), now.add(h * 24));
      now = now.add(h * 9);
      expect(
        await loader.hasChanged(s),
        isFalse,
        reason: 'now it is 24 h, not 6',
      );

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
        reason: 'never below base / 4',
      );
      now = DateTime.utc(2026, 12, 17, 20);
    });

    test('same bytes downloaded again do not count as a change', () async {
      etag = ''; // server without validators
      final s = urlSource();
      await loader.load(s);
      final updated = store.sourceStatus('u')!.updatedAt;
      now = now.add(h * 7);
      await loader.load(s);
      expect(store.sourceStatus('u')!.updatedAt, updated);
      expect(learned(), h * 9);
      await loader.load(s, force: true); // "Update now" too
      expect(store.sourceStatus('u')!.unchanged, 2);
      now = DateTime.utc(2026, 12, 17, 20);
    });

    test(
      'respects max-age of the server and the choice not to adapt',
      () async {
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
        // An error does not make it forget what it has learned.
        status = 500;
        await loader.load(s);
        expect(learned(), h * 20);
        expect(store.sourceStatus('u')!.error, isNotNull);
      },
    );

    test('rules and headers', () {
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
    test('reading, changes and backup copy if it disappears', () async {
      final path = '${tmp.path}/lista.m3u';
      File(path).writeAsStringSync(good);
      final s = PlaylistSource(
        id: 'f/1', // id with characters unsafe for a file name
        name: 'Locale',
        kind: SourceKind.file,
        location: path,
      );
      expect(await loader.hasChanged(s), isTrue);
      final l = await loader.load(s);
      expect(l.origin, LoadOrigin.file);
      expect(titles(l), ['Uno', 'Due']);
      expect(await loader.hasChanged(s), isFalse);

      File(path).writeAsStringSync(better + better);
      expect(await loader.hasChanged(s), isTrue);
      expect(titles(await loader.load(s)), ['Tre', 'Tre']);

      File(path).deleteSync();
      expect(await loader.hasChanged(s), isTrue);
      final fb = await loader.load(s);
      expect(fb.origin, LoadOrigin.cache);
      expect(titles(fb), ['Tre', 'Tre']);
      expect(fb.error, startsWith('File'));

      loader.forget('f/1');
      await expectLater(loader.load(s), throwsA(isA<SourceLoadException>()));
    });
  });

  test('loadAll: order, disabled sources, isolated errors', () async {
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

    final lib = const LibraryBuilder().build([
      for (final r in res)
        if (r.load case final l?) l.playlist,
    ]);
    expect([for (final c in lib.allChannels) c.name], ['Uno', 'Due', 'Tre']);
  });

  group('URLs and credentials', () {
    test('redactUrl', () {
      expect(
        redactUrl('http://io:pw@h.it/get.php?username=io&password=pw&type=m3u'),
        'http://***@h.it/get.php?username=***&password=***&type=m3u',
      );
      expect(redactUrl('http://h.it/a.m3u'), 'http://h.it/a.m3u');
      expect(redactUrl('/percorso/file.m3u'), '/percorso/file.m3u');
    });
    test('coverLink: the same examples as the LG TV', () {
      final all =
          jsonDecode(File('test/cover_links.json').readAsStringSync()) as List;
      for (final one in all.cast<List<Object?>>()) {
        expect(coverLink(one[0]! as String), one[1]);
      }
    });
    test('urlHasCredentials', () {
      expect(urlHasCredentials('http://h.it/x?Token=1'), isTrue);
      expect(urlHasCredentials('http://u:p@h.it/x'), isTrue);
      expect(urlHasCredentials('http://h.it/x?type=m3u'), isFalse);
    });
  });

  test('v1 database migrated to v2 without losing the sources', () {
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

    // Deleting the source deletes its state too.
    final mem = LibraryStore.inMemory()
      ..saveSource(s.sources().single)
      ..saveSourceStatus('a', st)
      ..removeSource('a');
    addTearDown(mem.close);
    expect(mem.sourceStatus('a'), isNull);
  });
}
