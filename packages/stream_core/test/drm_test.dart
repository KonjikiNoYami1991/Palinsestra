// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

const _challenge = LicenseChallenge(
  [0, 1, 250],
  sessionId: 'S1',
  keyId: '000102030405060708090a0b0c0d0e0f',
);

DrmInfo _info(DrmConfig c) => DrmInfo(
  [c],
  manifestHeaders: const {'X-Manifest': 'm'},
  streamHeaders: const {'X-Stream': 's'},
);

void main() {
  group('licenza', () {
    test('richiesta com\'è, o dentro il corpo voluto dalla sorgente', () {
      expect(licenseBody(const DrmConfig(DrmSystem.widevine), _challenge), [
        0,
        1,
        250,
      ]);
      expect(
        utf8.decode(
          licenseBody(
            const DrmConfig(
              DrmSystem.widevine,
              body: '{"c":"{CHA-B64}","s":"{SID-RAW}","k":"{KID-UUID}"}',
            ),
            _challenge,
          ),
        ),
        '{"c":"AAH6","s":"S1","k":"00010203-0405-0607-0809-0a0b0c0d0e0f"}',
      );
      expect(
        licenseBody(
          const DrmConfig(DrmSystem.widevine, body: 'x={CHA-RAW}'),
          _challenge,
        ),
        [0x78, 0x3d, 0, 1, 250],
      );
      expect(
        licenseUrl('https://l.example/a%2Fb?c={CHA-B64U}', _challenge),
        'https://l.example/a%2Fb?c=AAH6',
      );
    });

    test('risposta: base64, JSON annidato, XML', () {
      List<int> read(List<String> steps, String? path, String text) =>
          licenseFrom(
            DrmConfig(DrmSystem.widevine, unwrap: steps, unwrapPath: path),
            utf8.encode(text),
          );
      expect(read(['base64'], null, 'AAH6'), [0, 1, 250]);
      expect(read(['json', 'base64'], 'a/b', '{"a":{"b":"AAH6"}}'), [
        0,
        1,
        250,
      ]);
      // Kodi up to 21 gives only the name, wherever it is.
      expect(read(['json', 'base64'], 'lic', '{"a":[{"lic":["AAH6"]}]}'), [
        0,
        1,
        250,
      ]);
      expect(read(['xml', 'base64'], 'r/Lic', '<r><x:Lic>AAH6</x:Lic></r>'), [
        0,
        1,
        250,
      ]);
      expect(() => read(['json'], 'no', '{"a":1}'), throwsFormatException);
    });
  });

  test('chiavi pubblicate: solo se chi trasmette dichiara ClearKey', () {
    const widevine = 'urn:uuid:EDEF8BA9-79D6-4ACE-A3C8-27DCD51D21ED';
    const clearkey = 'urn:uuid:e2719d58-a985-b3c9-781a-b030af78d30e';
    final keys = _info(const DrmConfig(DrmSystem.clearkey, keys: {'a': 'b'}));
    final server = _info(
      const DrmConfig(DrmSystem.clearkey, licenseUrl: 'https://l.example'),
    );
    for (final d in [keys, server]) {
      expect(publishedKeysNotAllowed(d, widevine), isTrue);
      expect(publishedKeysNotAllowed(d, '$widevine $clearkey'), isFalse);
      expect(publishedKeysNotAllowed(d, '<MPD/>'), isFalse);
    }
    expect(
      publishedKeysNotAllowed(
        _info(const DrmConfig(DrmSystem.widevine)),
        widevine,
      ),
      isFalse,
    );
  });

  group('tramite', () {
    late HttpServer source;
    late DrmGateway gateway;
    final seen = <(String, Map<String, String?>, String)>[];
    var manifest = '<MPD/>';

    setUp(() async {
      seen.clear();
      manifest = '<MPD/>';
      source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      source.listen((r) async {
        final body = await utf8.decodeStream(r);
        seen.add((
          '${r.method} ${r.uri}',
          {
            for (final h in const [
              'user-agent',
              'x-manifest',
              'x-stream',
              'x-lic',
              'soapaction',
              'range',
              'cookie',
            ])
              h: r.headers.value(h),
          },
          body,
        ));
        switch (r.uri.path) {
          case '/vecchio.mpd':
            r.response.headers.add('set-cookie', 'pass=1; Path=/');
            await r.response.redirect(Uri.parse('/nuovo/x.mpd'));
            return;
          case '/nuovo/x.mpd':
            r.response.write(manifest);
          case '/lic':
            r.response.write('{"license":"AAH6"}');
          case '/no':
            r.response.statusCode = 403;
          default:
            r.response.write('segmento');
        }
        await r.response.close();
      });
      gateway = await DrmGateway.start((name) async => utf8.encode(name));
    });

    tearDown(() async {
      await gateway.close();
      await source.close(force: true);
    });

    test(
      'lettore ufficiale: solo YouTube e Twitch, e niente segreti',
      () async {
        final http = HttpClient();
        addTearDown(() => http.close(force: true));
        Future<HttpClientResponse> get(Uri u) async =>
            (await http.getUrl(u)).close();
        final page = await get(gateway.officialAddress);
        expect(await utf8.decodeStream(page), 'official.html');
        expect(
          page.headers.value('referrer-policy'),
          'strict-origin-when-cross-origin',
        );
        final policy = page.headers.value('content-security-policy')!;
        expect(
          policy,
          contains(
            'frame-src https://www.youtube.com https://player.twitch.tv;',
          ),
        );
        // The other page stays closed to everything.
        final drm = await get(gateway.address);
        await drm.drain<void>();
        expect(drm.headers.value('referrer-policy'), 'no-referrer');
        expect(
          drm.headers.value('content-security-policy'),
          isNot(contains('youtube')),
        );

        Future<List<Object?>> connect(String path) async {
          final got = <Object?>[];
          final ws = await WebSocket.connect(
            '${gateway.address.resolve(path)}'.replaceFirst('http', 'ws'),
            headers: {'Origin': gateway.address.origin},
          );
          ws.listen(
            (m) => got.add(jsonDecode('$m')),
            onDone: () => got.add('fine'),
          );
          return got;
        }

        Future<void> settle() =>
            Future<void>.delayed(const Duration(milliseconds: 100));
        gateway.openOfficial(
          OfficialVideo.of('https://www.twitch.tv/bobross')!,
          title: 'Bob',
          options: const {'volume': 50},
        );
        final wrong = await connect('ws'), right = await connect('official-ws');
        await settle();
        expect(wrong, ['fine']);
        expect(gateway.connected, isTrue);
        expect(right.single, {
          'cmd': 'open',
          'id': 1,
          'title': 'Bob',
          'service': 'twitch',
          'kind': 'live',
          'video': 'bobross',
          'volume': 50,
        });
        // A protected channel wants the other page.
        gateway.open(
          DrmSession(
            url: 'https://a/x.mpd',
            drm: _info(const DrmConfig(DrmSystem.widevine)),
          ),
        );
        await settle();
        expect(right.last, 'fine');
        expect(gateway.connected, isFalse);
      },
    );

    String at(String path) => 'http://127.0.0.1:${source.port}$path';

    void open([DrmConfig? config]) => gateway.open(
      DrmSession(
        url: at('/vecchio.mpd'),
        headers: const {'User-Agent': 'Sorgente'},
        drm: _info(
          config ??
              DrmConfig(
                DrmSystem.widevine,
                licenseUrl: at('/lic'),
                headers: const {'X-Lic': 'l'},
                unwrap: const ['json', 'base64'],
                unwrapPath: 'license',
              ),
        ),
      ),
    );

    Future<HttpClientResponse> ask(
      String path, {
      String method = 'GET',
      Map<String, String> headers = const {},
      List<int> body = const [],
    }) async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.openUrl(method, gateway.address.resolve(path));
      headers.forEach(req.headers.set);
      req.add(body);
      return req.close();
    }

    String get(String url, {String type = 'media', int id = 1}) => Uri(
      path: 'get',
      queryParameters: {'id': '$id', 't': type, 'u': url},
    ).toString();

    test('serve la pagina solo con il codice giusto e il suo host', () async {
      expect(await utf8.decodeStream(await ask('')), 'player.html');
      expect((await ask('/altro/')).statusCode, 404);
      expect(
        (await ask('', headers: {'Host': 'sito.example'})).statusCode,
        404,
      );
      expect((await ask('ws')).statusCode, 403);
    });

    test('manifest: intestazioni della sorgente e indirizzo finale', () async {
      open();
      final r = await ask(get(at('/vecchio.mpd'), type: 'manifest'));
      expect(await utf8.decodeStream(r), '<MPD/>');
      expect(
        Uri.decodeComponent(r.headers.value('x-final-url')!),
        at('/nuovo/x.mpd'),
      );
      expect(seen.last.$2['user-agent'], 'Sorgente');
      expect(seen.last.$2['x-manifest'], 'm');
      expect(seen.last.$2['x-stream'], isNull);
      expect(seen.last.$2['cookie'], 'pass=1');
    });

    test('segmenti: Range e niente altri canali', () async {
      open();
      final r = await ask(get(at('/s.m4s')), headers: {'Range': 'bytes=0-3'});
      expect(await utf8.decodeStream(r), 'segmento');
      expect(seen.last.$2['range'], 'bytes=0-3');
      expect(seen.last.$2['x-stream'], 's');
      expect((await ask(get(at('/s.m4s'), id: 9))).statusCode, 410);
      expect((await ask(get('file:///etc/passwd'))).statusCode, 400);
      gateway.stop();
      expect((await ask(get(at('/s.m4s')))).statusCode, 410);
    });

    test('licenza: consegna la richiesta e apre la risposta', () async {
      open();
      final r = await ask(
        'license?id=1&u=https%3A%2F%2Flicenza.invalid%2F'
        '&system=com.widevine.alpha',
        method: 'POST',
        headers: {
          'X-Drm': Uri.encodeComponent(
            jsonEncode({
              'headers': {'SOAPAction': 'azione'},
            }),
          ),
        },
        body: utf8.encode('richiesta'),
      );
      expect((await r.toList()).expand((b) => b), [0, 1, 250]);
      expect(seen.single.$1, 'POST /lic');
      expect(seen.single.$3, 'richiesta');
      expect(seen.single.$2['x-lic'], 'l');
      expect(seen.single.$2['soapaction'], 'azione');
    });

    test('licenza rifiutata: arriva il codice del server', () async {
      open(DrmConfig(DrmSystem.widevine, licenseUrl: at('/no')));
      final r = await ask(
        'license?id=1&u=x&system=com.widevine.alpha',
        method: 'POST',
      );
      expect(r.statusCode, 403);
    });

    test('chiavi non date da chi trasmette: canale rifiutato', () async {
      manifest = 'urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed';
      open(const DrmConfig(DrmSystem.clearkey, keys: {'a': 'b'}));
      final refused = gateway.events.first;
      final r = await ask(get(at('/nuovo/x.mpd'), type: 'manifest'));
      expect(r.statusCode, 403);
      expect((await refused)['ev'], 'refused');
    });

    test('la pagina riceve il canale appena si collega', () async {
      open();
      final ws = await WebSocket.connect(
        '${gateway.address.replace(scheme: 'ws')}ws',
        headers: {'Origin': gateway.address.origin},
      );
      final messages = StreamIterator(ws);
      expect(await messages.moveNext(), isTrue);
      final m = jsonDecode('${messages.current}') as Map<String, Object?>;
      expect(m['cmd'], 'open');
      expect(m['servers'], {'com.widevine.alpha': 'https://licenza.invalid/'});
      expect(gateway.connected, isTrue);
      final next = gateway.events.first;
      ws
        ..add(jsonEncode({'ev': 'playing', 'id': 0})) // previous channel
        ..add(jsonEncode({'ev': 'playing', 'id': 1}));
      expect((await next)['id'], 1);
      await ws.close();
    });
  });
}
