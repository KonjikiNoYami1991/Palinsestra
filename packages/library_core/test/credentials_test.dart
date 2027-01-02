// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

const good = '#EXTM3U\n#EXTINF:-1,Uno\nhttp://x/1\n';

void main() {
  group('extractCredentials', () {
    test('links with a fragment or with bytes that are not UTF-8', () {
      final a = extractCredentials('http://h/list.m3u?token=abc#frag');
      expect(a.template, 'http://h/list.m3u?token={{token}}#frag');
      expect(a.credentials!.token, 'abc');
      final b = extractCredentials('http://h/l?a=%E0&token=1');
      expect(b.template, 'http://h/l?a=%E0&token={{token}}');
      expect(b.credentials!.token, '1');
      expect(urlHasCredentials('http://h/l?%E0=1&a=2'), isFalse);
      expect(redactUrl('http://h/l?%E0=1&pwd=2'), isNot(contains('pwd=2')));
    });

    test('an already saved template does not become a password', () {
      final saved = extractCredentials(
        'http://h/get.php?username=io&password=pw',
      );
      final again = extractCredentials(saved.template);
      expect(again.template, saved.template);
      expect(again.credentials, isNull);
    });

    test('Xtream query becomes placeholders', () {
      final r = extractCredentials(
        'http://h:8080/get.php?username=io&password=p%40ss&type=m3u_plus',
      );
      expect(
        r.template,
        'http://h:8080/get.php?username={{username}}&password={{password}}'
        '&type=m3u_plus',
      );
      expect(r.credentials!.username, 'io');
      expect(r.credentials!.password, 'p@ss');
      expect(r.credentials!.expand(r.template), contains('password=p%40ss'));
    });

    test('user:password@ becomes HTTP Basic', () {
      final r = extractCredentials('https://io:pw@h/lista.m3u?token=abc');
      expect(r.template, 'https://h/lista.m3u?token={{token}}');
      final c = r.credentials!;
      expect(c.token, 'abc');
      expect(
        c.headersFor(r.template)['authorization'],
        'Basic ${base64.encode(utf8.encode('io:pw'))}',
      );
    });

    test('an address without secrets stays as it is', () {
      final r = extractCredentials('http://h/lista.m3u?type=m3u');
      expect(r.template, 'http://h/lista.m3u?type=m3u');
      expect(r.credentials, isNull);
    });
  });

  group('SourceCredentials', () {
    test('missing placeholders, JSON and masking', () {
      const c = SourceCredentials(username: 'mario', values: {'key': 'k123'});
      expect(c.missingFor('{{username}}/{{password}}'), {'password'});
      expect(() => c.expand('{{password}}'), throwsStateError);
      final back = SourceCredentials.fromJson(
        jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>,
      );
      expect(back.expand('/{{username}}/{{key}}'), '/mario/k123');
      expect(
        c.redact('http://h/live/mario/k123/1.ts'),
        'http://h/live/***/***/1.ts',
      );
      expect('$c', isNot(contains('mario')));
    });

    test('token as Bearer, custom headers', () {
      const c = SourceCredentials(token: 't0k', headers: {'X-Api-Key': 'zz'});
      final h = c.headersFor('http://h/x.m3u');
      expect(h['authorization'], 'Bearer t0k');
      expect(h['x-api-key'], 'zz');
    });
  });

  group('SecretsFileVault', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('secrets'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('reading, read-only, missing file', () async {
      final f = File('${tmp.path}/cred.json')
        ..writeAsStringSync('{"s1": {"username": "a", "password": "b"}}');
      final v = SecretsFileVault.fromEnvironment({
        SecretsFileVault.envSecretsFile: f.path,
      })!;
      expect((await v.read('s1'))!.password, 'b');
      expect(await v.read('altro'), isNull);
      expect(
        () => v.write('s1', const SourceCredentials()),
        throwsUnsupportedError,
      );
      expect(await SecretsFileVault('${tmp.path}/no.json').read('s1'), isNull);
      expect(SecretsFileVault.fromEnvironment(const {}), isNull);
    });

    test('broken JSON: error without content', () async {
      final f = File('${tmp.path}/cred.json')
        ..writeAsStringSync('{"s1": segreto');
      await expectLater(
        SecretsFileVault(f.path).read('s1'),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'messaggio',
            isNot(contains('segreto')),
          ),
        ),
      );
    });
  });

  group('PlaylistLoader with keychain', () {
    late HttpServer server;
    late Directory tmp;
    late LibraryStore store;
    late PlaylistLoader loader;
    late MemoryCredentialVault vault;
    final requests = <HttpRequest>[];
    var status = 200;

    setUp(() async {
      status = 200;
      requests.clear();
      tmp = Directory.systemTemp.createTempSync('credloader');
      store = LibraryStore.inMemory();
      vault = MemoryCredentialVault();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((req) async {
          requests.add(req);
          req.response.statusCode = status;
          req.response.write(good);
          await req.response.close();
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

    PlaylistSource source(String pathAndQuery) => PlaylistSource(
      id: 'x',
      name: 'X',
      kind: SourceKind.url,
      location: 'http://127.0.0.1:${server.port}$pathAndQuery',
    );

    test('placeholders replaced only in the request', () async {
      final pasted = extractCredentials(
        'http://127.0.0.1:${server.port}/get.php?username=io&password=s3greto',
      );
      await vault.write('x', pasted.credentials!);
      final s = PlaylistSource(
        id: 'x',
        name: 'X',
        kind: SourceKind.url,
        location: pasted.template,
      );
      final l = await loader.load(s);
      expect(l.origin, LoadOrigin.downloaded);
      expect(requests.last.uri.queryParameters['password'], 's3greto');
      expect(store.sourceStatus('x')!.fetchedUrl, isNot(contains('s3greto')));
    });

    test('Basic auth and 401 without secrets in the message', () async {
      await vault.write(
        'x',
        const SourceCredentials(username: 'mario', password: 'pw-segreta'),
      );
      status = 401;
      await expectLater(
        loader.load(source('/live/mario/pw-segreta/lista.m3u')),
        throwsA(isA<SourceLoadException>()),
      );
      expect(
        requests.last.headers.value('authorization'),
        'Basic ${base64.encode(utf8.encode('mario:pw-segreta'))}',
      );
      final err = store.sourceStatus('x')!.error!;
      expect(err, contains('401'));
      expect(err, isNot(contains('pw-segreta')));
      expect(err, isNot(contains('mario')));
      expect(const PlaylistHttpException(403, '').isAuthError, isTrue);
      expect(const PlaylistHttpException(500, '').isAuthError, isFalse);
    });

    test('missing credentials: no request', () async {
      await expectLater(
        loader.load(source('/get.php?username={{username}}')),
        throwsA(isA<SourceLoadException>()),
      );
      expect(requests, isEmpty);
      expect(store.sourceStatus('x')!.error, contains('username'));
    });
  });
}
