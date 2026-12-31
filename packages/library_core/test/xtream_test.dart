// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

void main() {
  group('indirizzi', () {
    test('server scritto a mano o link completo', () {
      String? base(String s) => XtreamLogin.parse(s)?.base.toString();
      expect(base('tv.example:8080'), 'http://tv.example:8080/');
      expect(base(' https://tv.example/ '), 'https://tv.example/');
      expect(base('http://h/iptv/player_api.php'), 'http://h/iptv/');
      expect(base(''), isNull);
      expect(base('ftp://nas'), isNull);
      final l = XtreamLogin.fromLink(
        'http://h:80/get.php?username=a%2Bb&password=p%26q&type=m3u_plus',
      )!;
      expect((l.username, l.password), ('a+b', 'p&q'));
      expect(XtreamLogin.fromLink('http://h/lista.m3u?username=a'), isNull);
      expect(XtreamLogin.fromLink('http://h/get.php?username=a'), isNull);
    });

    test('si salva senza segreti e si ricompone uguale', () {
      final l = XtreamLogin(Uri.parse('http://h/'), 'a+b', 'p&q /%');
      final e = extractCredentials(l.apiUrl);
      expect(e.template, isNot(contains('p%26q')));
      expect(e.credentials!.password, 'p&q /%');
      final full = Uri.parse(e.credentials!.expand(e.template));
      expect(XtreamLogin.isApi(full), isTrue);
      final back = XtreamLogin.fromLink('$full')!;
      expect((back.username, back.password), ('a+b', 'p&q /%'));
    });
  });

  group('caricamento', () {
    late HttpServer server;
    late Directory tmp;
    late LibraryStore store;
    late MemoryCredentialVault vault;
    late PlaylistLoader loader;
    Object? user;
    var listStatus = 200;

    setUp(() async {
      user = {
        'auth': 1,
        'status': 'Active',
        'allowed_output_formats': ['m3u8', 'ts'],
      };
      listStatus = 200;
      tmp = Directory.systemTemp.createTempSync('xtream');
      store = LibraryStore.inMemory();
      vault = MemoryCredentialVault();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((req) async {
          final q = req.uri.queryParameters;
          final ok = q['username'] == 'io' && q['password'] == 'segre/ta';
          final action = q['action'];
          final res = req.response;
          if (action != null) res.statusCode = listStatus;
          res.write(
            jsonEncode(switch (action) {
              null => {
                'user_info': ok ? user : {'auth': 0},
                'server_info': {
                  'timestamp_now': 1766660400, // 11:00 UTC
                  'time_now': '2025-12-25 12:00:03',
                },
              },
              'get_live_categories' => [
                {'category_id': '7', 'category_name': 'Notizie "24"'},
              ],
              _ => [
                {
                  'name': 'Uno\nHD',
                  'stream_id': 10,
                  'stream_icon': 'http://l/1.png',
                  'epg_channel_id': 'uno.it',
                  'category_id': '7',
                  'tv_archive': 1,
                  'tv_archive_duration': '3',
                },
                {
                  'name': 'Due',
                  'stream_id': '11',
                  'epg_channel_id': null,
                  'category_id': null,
                  'tv_archive': 0,
                },
                {'name': 'senza id'},
              ],
            }),
          );
          await res.close();
        });
      loader = PlaylistLoader(
        store: store,
        cacheDir: '${tmp.path}/cache',
        credentials: vault,
      );
    });

    tearDown(() async {
      loader.close();
      await server.close(force: true);
      store.close();
      tmp.deleteSync(recursive: true);
    });

    XtreamLogin login([String password = 'segre/ta']) => XtreamLogin(
      Uri.parse('http://127.0.0.1:${server.port}/'),
      'io',
      password,
    );

    Future<PlaylistSource> source() async {
      final e = extractCredentials(login().apiUrl);
      await vault.write('x', e.credentials!);
      return PlaylistSource(
        id: 'x',
        name: 'Prova',
        kind: SourceKind.url,
        location: e.template,
      );
    }

    test('canali, gruppi, guida e replay', () async {
      final doc = (await loader.load(await source())).playlist.document;
      expect(doc.entries, hasLength(2));
      final [uno, due] = doc.entries;
      final base = 'http://127.0.0.1:${server.port}';
      expect(uno.title, 'Uno HD');
      expect(uno.group, "Notizie '24'");
      expect(uno.attribute('tvg-id'), 'uno.it');
      expect(uno.streamUrl, '$base/live/io/segre%2Fta/10.ts');
      expect(due.title, 'Due');
      expect(due.attribute('catchup'), isNull);
      expect(
        doc.headerAttributes['url-tvg'],
        '$base/xmltv.php?username=io&password=segre%2Fta',
      );
      // Catch-up uses the server's time (here one hour ahead).
      final info = catchupOf(uno)!;
      expect(info.days, 3);
      expect(
        catchupUrl(
          uno,
          info,
          start: DateTime.utc(2025, 12, 25, 8),
          end: DateTime.utc(2025, 12, 25, 9),
          now: DateTime.utc(2025, 12, 25, 11),
        ),
        '$base/timeshift/io/segre%2Fta/60/2025-12-25:09-00/10.ts',
      );
    });

    test(
      'errore dopo un caricamento buono: resta la copia, senza segreti',
      () async {
        final s = await source();
        await loader.load(s);
        listStatus = 403;
        final load = await loader.load(s);
        expect(load.isFallback, isTrue);
        expect(load.playlist.document.entries, hasLength(2));
        expect('${load.error}', contains('HTTP 403'));
        expect('${load.error}', isNot(contains('segre')));
      },
    );

    test('controllo dell\'accesso', () async {
      Matcher fails(String text) => throwsA(
        isA<XtreamException>().having((e) => e.message, 'm', contains(text)),
      );
      await login().check();
      await expectLater(login('no').check(), fails('utente o password'));
      user = {'auth': 1, 'status': 'Active', 'max_connections': '2'};
      expect((await login().check()).maxConnections, 2);
      user = {'auth': 1, 'status': 'Active', 'max_connections': '0'};
      expect((await login().check()).maxConnections, isNull);
      user = {'auth': '1', 'status': 'Expired'};
      await expectLater(login().check(), fails('scaduto'));
      user = null;
      await expectLater(login().check(), fails('non risponde un server'));
      final gone = login();
      await server.close(force: true);
      await expectLater(gone.check(), fails('non raggiungibile'));
    });
    test('riconosce l’accesso da un flusso della lista', () {
      final found = XtreamLogin.fromStream('http://tv.test:81/live/u/p/7.ts');
      expect((found?.username, found?.password), ('u', 'p'));
      expect(found?.base.toString(), 'http://tv.test:81/');
      for (final other in [
        'http://tv.test/canale.m3u8',
        'http://tv.test/live//p/7.ts',
        'rtsp://tv.test/live/u/p/7',
        'http://tv.test/live/%ff/p/7.ts',
      ]) {
        expect(XtreamLogin.fromStream(other), isNull, reason: other);
      }
    });
  });
}
