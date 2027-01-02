// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

const _link = 'plugin://plugin.video.wltvhelper/?play/rai/Rai 1';

/// Fake sidecar: it answers like the real HTTP API.
Future<HttpServer> _fakeSidecar(String token) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final resp = req.response..headers.contentType = ContentType.json;
    final auth = req.headers.value(HttpHeaders.authorizationHeader);
    if (req.uri.path == '/health') {
      resp.write(jsonEncode({'ok': true}));
    } else if (auth != 'Bearer $token') {
      resp.statusCode = 401;
      resp.write(jsonEncode({'error': 'unauthorized'}));
    } else if (req.uri.path == '/v1/unprotected') {
      resp.write(
        jsonEncode({
          'broadcasters': ['sky'],
        }),
      );
    } else if (req.uri.path == '/v1/addon' && req.method == 'GET' ||
        req.uri.path == '/v1/update' && req.method == 'POST') {
      resp.write(
        jsonEncode({
          'installed': {
            'version': '1.2.14',
            'hotfix': 8,
            'installed_at': 1798000000.5,
          },
          'previous': {'version': '1.2.13', 'hotfix': 0},
          'skipped': null,
          'checked_at': 1798000100,
          'error': null,
          'updating': false,
        }),
      );
    } else if (req.uri.path == '/v1/rollback') {
      resp.statusCode = 404; // like a component from before
      resp.write(jsonEncode({'error': 'not_found'}));
    } else if (req.uri.path == '/v1/lists') {
      resp.write(
        jsonEncode({
          'lists': [
            {
              'id': 'tv',
              'name': 'Canali TV',
              'groups': [
                {'id': 'g1', 'name': 'Nazionali'},
                {'id': 'g2'},
              ],
            },
            {'id': 'radio'},
          ],
        }),
      );
    } else if (req.uri.path == '/v1/lists/url') {
      final picks = req.uri.queryParametersAll['pick'] ?? const [];
      if (picks.isEmpty) {
        resp.statusCode = 400;
        resp.write(jsonEncode({'error': 'invalid_url'}));
      } else {
        resp.write(
          jsonEncode({'url': 'https://liste.example/${picks.join('+')}'}),
        );
      }
    } else {
      final url = req.uri.queryParameters['url'] ?? '';
      if (url.contains('drm')) {
        resp.write(
          jsonEncode({
            'url': 'https://cdn/x.mpd',
            'manifest': 'dash',
            'drm': {'system': 'widevine', 'license_key': 'k'},
          }),
        );
      } else if (url.contains('requests')) {
        resp.statusCode = 502;
        resp.write(
          jsonEncode({
            'error': 'broadcaster_error',
            'message': "ModuleNotFoundError: No module named 'requests'",
          }),
        );
      } else if (url == _link) {
        resp.write(
          jsonEncode({
            'url': 'https://cdn/live.m3u8',
            'headers': {'User-Agent': 'UA', 'Referer': 'https://rai'},
            'manifest': 'hls',
            'drm': null,
            'title': 'Rai 1',
          }),
        );
      } else if (url.contains('estero')) {
        resp.statusCode = 451;
        resp.write(jsonEncode({'error': 'wrong_country', 'message': ''}));
      } else {
        resp.statusCode = 404;
        resp.write(jsonEncode({'error': 'not_found', 'message': 'vuoto'}));
      }
    }
    await resp.close();
  });
  return server;
}

void main() {
  group('WltvClient', () {
    late HttpServer server;
    late WltvClient client;

    setUp(() async {
      server = await _fakeSidecar('t0k');
      client = WltvClient(Uri.parse('http://127.0.0.1:${server.port}'), 't0k');
    });
    tearDown(() async {
      client.close();
      await server.close(force: true);
    });

    test('resolves a link', () async {
      expect(client.handles(_link), isTrue);
      expect(client.handles('https://x/y.m3u8'), isFalse);
      final s = await client.resolve(_link);
      expect(s.url, 'https://cdn/live.m3u8');
      expect(s.headers, {'User-Agent': 'UA', 'Referer': 'https://rai'});
      expect((s.manifest, s.drm, s.title), ('hls', null, 'Rai 1'));
      expect(await client.ping(), isTrue);
    });

    test('WorldLiveTV lists and address of the composed list', () async {
      final lists = await client.lists();
      expect(
        [for (final l in lists) (l.id, l.name)],
        [('tv', 'Canali TV'), ('radio', 'radio')],
      );
      expect(lists.first.groups, [
        (id: 'g1', name: 'Nazionali'),
        (id: 'g2', name: 'g2'),
      ]);
      expect(
        await client.listUrl({
          'tv': {'g1', 'g2'},
          'radio': {},
        }),
        'https://liste.example/tv:g1,g2+radio',
      );
      await expectLater(client.listUrl({}), throwsA(isA<WltvException>()));
    });

    test('version and updates of the add-on', () async {
      for (final s in [
        await client.addonStatus(),
        await client.updateAddon(),
      ]) {
        expect((s.installed, s.previous), ('1.2.14, hotfix 8', '1.2.13'));
        expect((s.skipped, s.error, s.updating), (null, null, false));
        expect(s.checkedAt!.millisecondsSinceEpoch, 1798000100000);
      }
      await expectLater(
        client.rollbackAddon(),
        throwsA(
          isA<WltvException>().having(
            (e) => e.message,
            'message',
            contains('più vecchio'),
          ),
        ),
      );
    });

    test('DRM reported, with the data for the licence', () async {
      final s = await client.resolve('${_link}drm');
      expect(s.drm?.label, 'Widevine');
      // Remembered, together with the broadcasters without a licence.
      final memory = ProtectionMemory.current;
      expect(memory.of('${_link}drm'), Protection.protected);
      if (!memory.knowsBroadcasters) await memory.changes.first;
      expect(
        memory.of('plugin://plugin.video.wltvhelper/play/sky/TV8'),
        Protection.free,
      );
    });

    test('errors translated for the user', () async {
      await expectLater(
        client.resolve('${_link}x'),
        throwsA(
          isA<WltvException>()
              .having((e) => e.code, 'code', 'not_found')
              .having((e) => e.transient, 'transient', isFalse),
        ),
      );
      await expectLater(
        client.resolve('${_link}requests'),
        throwsA(
          isA<WltvException>().having(
            (e) => e.message,
            'message',
            contains('"requests"'),
          ),
        ),
      );
      final wrong = WltvClient(client.base, 'sbagliato');
      await expectLater(
        wrong.resolve(_link),
        throwsA(
          isA<WltvException>().having((e) => e.code, 'code', 'unavailable'),
        ),
      );
      wrong.close();
    });

    test('sidecar off', () async {
      await server.close(force: true);
      await expectLater(
        client.resolve(_link),
        throwsA(
          isA<WltvException>().having((e) => e.code, 'code', 'unavailable'),
        ),
      );
      expect(await client.ping(), isFalse);
    });
  });

  group('WltvSidecarConfig.discover', () {
    test('environment variables', () {
      final c = WltvSidecarConfig.discover(
        env: {
          'PALINSESTRA_WLTV_SIDECAR_DIR': '/opt/wltv',
          'PALINSESTRA_WLTV_PYTHON': 'py -3',
        },
      )!;
      expect(c.sidecarDir, '/opt/wltv');
      expect(c.python, ['py', '-3']);
    });

    test('looks for the folder going up from the executable', () {
      final tmp = Directory.systemTemp.createTempSync('wltv');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/sidecar/wltv_resolver/wltv_resolver/__main__.py')
        ..createSync(recursive: true)
        ..writeAsStringSync('');
      final exe = '${tmp.path}/app/build/bundle/palinsestra';
      final c = WltvSidecarConfig.discover(env: {}, executable: exe)!;
      expect(c.sidecarDir, '${tmp.path}/sidecar/wltv_resolver');
      expect(
        WltvSidecarConfig.discover(env: {}, executable: '/nessuna/parte/x'),
        isNull,
      );
    });

    test('Python prepared by the script next to the sidecar', () {
      final tmp = Directory.systemTemp.createTempSync('wltv');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/sidecar/wltv_resolver/wltv_resolver/__main__.py')
          .createSync(recursive: true);
      final exe = '${tmp.path}/palinsestra';
      expect(
        WltvSidecarConfig.discover(env: {}, executable: exe)!.python,
        isEmpty,
      );
      final python = File('${tmp.path}/sidecar/python/bin/python3')
        ..createSync(recursive: true);
      expect(WltvSidecarConfig.discover(env: {}, executable: exe)!.python, [
        python.path,
      ]);
      // That of the ready-made package for Windows.
      final windows = File('${tmp.path}/sidecar/python/python.exe')
        ..createSync();
      expect(WltvSidecarConfig.discover(env: {}, executable: exe)!.python, [
        windows.path,
      ]);
    });

    test('default interpreters', () {
      expect(WltvSidecarConfig.defaultPythons('windows').first, ['py', '-3']);
      expect(WltvSidecarConfig.defaultPythons('linux').first, ['python3']);
    });
  });

  group('WltvSidecar', () {
    const config = WltvSidecarConfig(
      sidecarDir: '.',
      startTimeout: Duration(seconds: 5),
    );

    test('missing Python', () async {
      final tried = <String>[];
      final sidecar = WltvSidecar(
        config,
        spawn: (cmd, env) async {
          tried.add(cmd.first);
          throw ProcessException(cmd.first, cmd.sublist(1));
        },
      );
      await expectLater(
        sidecar.resolve(_link),
        throwsA(
          isA<WltvException>()
              .having((e) => e.code, 'code', 'unavailable')
              .having((e) => e.message, 'message', contains('Python 3')),
        ),
      );
      expect(tried, isNotEmpty);
      expect(sidecar.running, isFalse);
    });

    test('chooses the Python that lacks nothing', () async {
      Future<HttpServer> health(bool requests) async {
        final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        s.listen((req) {
          req.response
            ..write(
              jsonEncode({
                'ok': true,
                'requests': requests,
                'addon': {'version': '1'},
              }),
            )
            ..close();
        });
        addTearDown(() => s.close(force: true));
        return s;
      }

      final bare = await health(false), full = await health(true);
      Future<String?> check(List<HttpServer> found) async {
        final left = [...found];
        final sidecar = WltvSidecar(
          config,
          spawn: (cmd, env) {
            if (left.isEmpty) throw ProcessException(cmd.first, const []);
            final port = left.removeAt(0).port;
            return Process.start('sh', [
              '-c',
              'echo \'{"event":"ready","port":$port}\'; exec sleep 20',
            ]);
          },
        );
        addTearDown(sidecar.dispose);
        return sidecar.check(wait: Duration.zero);
      }

      expect(await check([bare, full]), isNull);
      // None complete: it says what is missing, not "Python not found".
      expect(await check([bare]), contains('requests'));
    }, testOn: '!windows');

    test('process that closes at start', () async {
      final sidecar = WltvSidecar(
        const WltvSidecarConfig(sidecarDir: '.', python: ['finto']),
        spawn: (cmd, env) => Process.start('sh', [
          '-c',
          'echo "No module named wltv_resolver" >&2; exit 1',
        ]),
      );
      await expectLater(
        sidecar.resolve(_link),
        throwsA(
          isA<WltvException>().having(
            (e) => e.message,
            'message',
            contains('non è completo'),
          ),
        ),
      );
    }, testOn: '!windows');
  });

  // Full test with the real Python sidecar and a fake add-on (the one from the
  // Python tests): skipped if Python 3 or `requests` are not there.
  group('real sidecar', () {
    final sidecarDir = Directory('../../sidecar/wltv_resolver').absolute.path;
    final hasPython = () {
      try {
        return Process.runSync('python3', ['-c', 'import requests']).exitCode ==
            0;
      } on ProcessException {
        return false;
      }
    }();

    test('lazy start, resolution and restart', () async {
      final tmp = Directory.systemTemp.createTempSync('wltv-e2e');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final repo = Process.runSync('python3', [
        '-c',
        'import sys; from pathlib import Path; from tests.support import '
            'write_repo; print(write_repo(Path(sys.argv[1])))',
        '${tmp.path}/repo',
      ], workingDirectory: sidecarDir);
      expect(repo.exitCode, 0, reason: '${repo.stderr}');
      final sidecar = WltvSidecar(
        WltvSidecarConfig(
          sidecarDir: sidecarDir,
          python: const ['python3'],
          environment: {
            'PALINSESTRA_DATA_DIR': tmp.path,
            'PALINSESTRA_WLTV_REPO': '${repo.stdout}'.trim(),
          },
        ),
      );
      addTearDown(sidecar.dispose);
      expect(sidecar.running, isFalse);

      const link = 'plugin://plugin.video.wltvhelper/play/fake/Rai 1';
      Future<ResolvedStream> resolveWhenReady() async {
        // On the first start the add-on is downloaded in the background.
        for (var i = 0; ; i++) {
          try {
            return await sidecar.resolve(link);
          } on WltvException catch (e) {
            if (e.code != 'not_installed' || i > 50) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
        }
      }

      final s = await resolveWhenReady();
      expect(sidecar.running, isTrue);
      expect(s.url, 'https://cdn.example/Rai_1/0/index.m3u8');
      expect(s.headers['User-Agent'], 'UA-Finto');
      await expectLater(
        sidecar.resolve('plugin://plugin.video.wltvhelper/play/boom/x'),
        throwsA(isA<WltvException>().having((e) => e.transient, 't', isTrue)),
      );

      // Each channel through its own VPN, without restarting the sidecar.
      addTearDown(() => NetworkOptions.routes = const NetworkRoutes());
      NetworkOptions.routes = const NetworkRoutes(
        tunnels: {
          'ch': NetworkTunnel(proxy: '127.0.0.1:7'),
          'giu': NetworkTunnel(block: true),
        },
        rules: {'c:rsi': 'ch', 'c:fermo': 'giu'},
      );
      const asks = 'plugin://plugin.video.wltvhelper/play/proxy/x';
      Future<String> proxyOf(List<String> targets) => NetworkOptions.via(
        targets,
        () async => (await sidecar.resolve(asks)).url,
      );
      expect(await proxyOf(['c:rsi']), contains('http://127.0.0.1:7'));
      expect(await proxyOf(['c:rai']), isNot(contains('127.0.0.1:7')));
      await expectLater(
        proxyOf(['c:fermo']),
        throwsA(isA<WltvException>().having((e) => e.transient, 't', isTrue)),
      );

      // After closing it starts again by itself at the next request.
      await sidecar.dispose();
      expect(sidecar.running, isFalse);
      expect((await resolveWhenReady()).url, s.url);
    }, skip: hasPython ? false : 'serve python3 con requests');
  });
}
