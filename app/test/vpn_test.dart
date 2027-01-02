// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:backend_core/backend_core.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/vpn_choice.dart';
import 'package:palinsestra/src/ui/vpn_section.dart';
import 'package:palinsestra/src/vpn.dart';
import 'package:storage_core/storage_core.dart';

import 'helpers.dart';

class _Secrets implements SecretStore {
  final all = <String, String>{};
  bool broken = false;
  int reads = 0;

  T _try<T>(T Function() f) => broken ? throw StateError('chiuso') : f();
  @override
  Future<String?> read(String key) async {
    reads++;
    return _try(() => all[key]);
  }

  @override
  Future<void> write(String key, String value) async =>
      _try(() => all[key] = value);
  @override
  Future<void> delete(String key) async => _try(() => all.remove(key));
  @override
  Future<Map<String, String>> readAll() async => _try(() => {...all});
}

/// Fake support program: it answers like the real one, and obeys the
/// configuration ("cade" = it closes right after starting).
const _helper = r'''#!/bin/sh
read -r line
case "$line" in
  *BUONA*'"check":true'*) echo '{"event":"checked","kind":"wireguard","login":false,"endpoint":"vpn.example:51820","full":true,"private":[]}'; exit 0 ;;
  *CHIUSA*'"username":"io"'*'"check":true'*) echo '{"event":"checked","kind":"openvpn","login":false,"endpoint":"ch.example:1194","full":true,"private":[]}'; exit 0 ;;
  *CHIUSA*'"check":true'*) echo '{"event":"checked","kind":"openvpn","login":true,"endpoint":"ch.example:1194","full":true,"private":[]}'; exit 0 ;;
  *'"check":true'*) echo '{"event":"error","message":"manca PrivateKey"}'; exit 1 ;;
esac
echo '{"event":"ready","port":4321,"private":["192.168.7.0/24"]}'
echo '{"event":"status","state":"idle"}'
case "$line" in *cade*) exit 1 ;; esac
while read -r line; do
  case "$line" in *'"connect":true'*) echo '{"event":"status","state":"up","rx":1,"tx":1}' ;; esac
done
''';

void main() {
  late Directory dir;
  late File file;
  late String helper;
  late _Secrets secrets;
  late List<NetworkRoutes> applied;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('vpn');
    file = File('${dir.path}/vpn.json');
    helper = '${dir.path}/helper';
    File(helper).writeAsStringSync(_helper);
    Process.runSync('chmod', ['+x', helper]);
    secrets = _Secrets();
    applied = [];
  });
  tearDown(() {
    NetworkOptions.routes = const NetworkRoutes();
    dir.deleteSync(recursive: true);
  });

  Future<VpnController> load({
    String? at,
    Map<String, String> env = const {},
  }) async {
    final vpn = await VpnController.load(
      file,
      secrets: secrets,
      apply: (t) async => applied.add(NetworkOptions.routes = t),
      helper: at ?? helper,
      environment: env,
    );
    addTearDown(vpn.close);
    await vpn.ready;
    return vpn;
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(done(), isTrue);
  }

  const ready = NetworkTunnel(
    proxy: '127.0.0.1:4321',
    private: ['192.168.7.0/24'],
  );
  const rsi = VpnRule(target: 'c:rsi', label: 'RSI LA 1');
  VpnRule via(VpnProfile p, VpnRule r) =>
      VpnRule(target: r.target, label: r.label, vpn: p.id);

  test('the start does not wait for the keychain, the channels do', () async {
    file.writeAsStringSync(
      jsonEncode({
        'everything': 'a1',
        'profiles': [
          {'id': 'a1', 'name': 'Casa', 'endpoint': 'x', 'kind': 'wireguard'},
        ],
      }),
    );
    secrets.all['palinsestra.vpn.a1'] = 'BUONA';
    final vpn = await VpnController.load(
      file,
      secrets: secrets,
      apply: (t) async => NetworkOptions.routes = t,
      helper: helper,
      environment: const {},
    );
    addTearDown(vpn.close);
    // Even without the block: for now nothing goes around the VPN.
    expect(vpn.profiles.single.block, isFalse);
    final closed = NetworkOptions.tunnelFor(const [])!;
    expect((closed.proxy, closed.block, secrets.reads), (null, true, 0));
    await vpn.ready;
    expect(NetworkOptions.tunnelFor(const []), ready);
  });

  test('imports, chooses, switches off; keys only in the keychain', () async {
    final vpn = await load();
    await expectLater(
      vpn.add('x', 'sbagliata'),
      throwsA(
        isA<VpnException>().having(
          (e) => e.message,
          'messaggio',
          contains('manca PrivateKey'),
        ),
      ),
    );
    final p = await vpn.add('Casa', 'BUONA SEGRETO');
    expect((p.endpoint, p.block), ('vpn.example:51820', false));
    // By itself it changes nothing: nothing goes through it yet.
    expect(applied, isEmpty);
    expect(vpn.state, VpnState.off);

    await vpn.setRule(via(p, rsi));
    expect(vpn.state, VpnState.idle);
    expect(applied.last.of(['c:rsi', 's:a']), ready);
    expect(applied.last.of(['c:rai', 's:a']), isNull);
    expect(vpn.profileOf(['c:rsi', 's:a']), p);
    await vpn.flush();
    expect(file.readAsStringSync(), isNot(contains('SEGRETO')));
    expect(secrets.all.values.single, contains('BUONA SEGRETO'));

    await vpn.setEnabled(false);
    expect(applied.last, const NetworkRoutes());
    expect(vpn.rules, hasLength(1), reason: 'the choices stay');
    await vpn.setEnabled(true);
    expect(applied.last.of(['c:rsi']), ready);
    await vpn.remove(p.id);
    expect(applied.last, const NetworkRoutes());
    expect([...secrets.all.keys, ...vpn.profiles, ...vpn.rules], isEmpty);
  });

  test(
    'OpenVPN: asks for user name and password, and remembers them',
    () async {
      final vpn = await load();
      await expectLater(
        vpn.add('Svizzera', 'CHIUSA'),
        throwsA(isA<VpnLoginNeeded>()),
      );
      expect(vpn.profiles, isEmpty);
      final p = await vpn.add(
        'Svizzera',
        'CHIUSA',
        username: 'io',
        password: 'segreta',
      );
      expect((p.login, p.kindName), (true, 'OpenVPN'));
      await vpn.flush();
      expect(file.readAsStringSync(), isNot(contains('segreta')));
      expect(secrets.all.values.single, contains('segreta'));
      await vpn.setRule(via(p, rsi));
      await vpn.setLogin(p.id, 'io', 'nuova');
      expect(secrets.all.values.single, contains('nuova'));
      expect(vpn.stateOf(p.id), VpnState.idle);
    },
  );

  test('everything, except what is excluded', () async {
    final vpn = await load();
    final p = await vpn.add('Casa', 'BUONA');
    await vpn.setEverything(p.id);
    await vpn.setRule(const VpnRule(target: 's:rai', label: 'Rai'));
    expect(applied.last.of(['c:rai1', 's:rai']), isNull);
    expect(applied.last.of(['c:rsi', 's:altro']), ready);
    expect(applied.last.of(const []), ready);
    await vpn.clearRule('s:rai');
    expect(applied.last.of(['c:rai1', 's:rai']), ready);
  });

  test('reopened: when it finishes loading it is already ready', () async {
    final first = await load();
    final p = await first.add('Casa', 'BUONA');
    await first.setRule(via(p, rsi));
    await first.setBlock(p.id, true);
    await first.close();
    applied.clear();
    final again = await load();
    // Whoever blocks, blocks even before the program is ready.
    expect(applied.first.of(['c:rsi']), const NetworkTunnel(block: true));
    expect(applied.last.of(['c:rsi'])!.proxy, ready.proxy);
    expect(again.profiles.single.block, isTrue);
    expect(again.rules.single.label, 'RSI LA 1');
  });

  test('settings of the first version: a single VPN for everything', () async {
    file.writeAsStringSync(
      '{"enabled":true,"selected":"a","profiles":'
      '[{"id":"a","name":"Casa","endpoint":"x:1","full":true}]}',
    );
    secrets.all['palinsestra.vpn.a'] = 'BUONA';
    final vpn = await load();
    expect(vpn.everything, 'a');
    expect(applied.last.of(const []), ready);
  });

  test('trouble: it says what, and blocks only those who want it', () async {
    final vpn = await load();
    final p = await vpn.add('Casa', 'BUONA');
    await vpn.setRule(via(p, rsi));
    await vpn.close();
    final saved = file.readAsStringSync();

    Future<void> broken(
      String about, {
      String? at,
      Map<String, String> env = const {},
    }) async {
      final v = await load(at: at, env: env);
      expect(v.state, VpnState.failed);
      expect(v.problemOf(p.id), contains(about));
      expect(NetworkOptions.tunnelFor(['c:rsi']), isNull);
      await v.setBlock(p.id, true);
      expect(
        NetworkOptions.tunnelFor(['c:rsi']),
        const NetworkTunnel(block: true),
      );
      expect(NetworkOptions.tunnelFor(['c:rai']), isNull);
      await v.setBlock(p.id, false);
      await v.close();
    }

    await broken('non parte', at: '${dir.path}/manca');
    await broken('no_proxy', env: {'NO_PROXY': 'localhost,.example.com'});
    secrets.all.clear();
    await broken('portachiavi');
    file.writeAsStringSync('{rovinato');
    final v = await load();
    expect(v.problem, contains('Non riesco a leggere'));
    file.writeAsStringSync(saved);
  });

  test('a file that cannot be read is set aside, not thrown away', () async {
    final first = await load();
    final p = await first.add('Casa', 'BUONA');
    await first.setRule(via(p, rsi));
    await first.close();
    final saved = file.readAsStringSync();
    file.writeAsStringSync(saved.substring(0, saved.length - 3));
    final again = await load();
    expect(again.problem, contains('Non riesco a leggere'));
    await again.add('Lavoro', 'BUONA');
    await again.flush();
    expect(
      File('${file.path}.damaged').readAsStringSync(),
      contains('RSI LA 1'),
    );
    await again.close();
    expect((await load()).profiles.single.name, 'Lavoro');
  });

  test('an odd entry does not take the others away', () async {
    final first = await load();
    final p = await first.add('Casa', 'BUONA');
    await first.setRule(via(p, rsi));
    await first.close();
    final data = jsonDecode(file.readAsStringSync()) as Map;
    (data['profiles'] as List).add({'id': 'x', 'name': 'Rotta', 'kind': 3});
    (data['rules'] as List)
      ..insert(0, {'target': 'c:x', 'label': 'X', 'auto': 'boh'})
      ..add(7);
    file.writeAsStringSync(jsonEncode(data));
    final again = await load();
    expect(again.profiles.single.name, 'Casa');
    expect(again.rules.single.label, 'RSI LA 1');
    expect(again.stateOf(p.id), VpnState.idle);
    expect(again.problem, contains('sono state saltate'));
    await again.clearRule(rsi.target);
    expect(again.problem, isNull);
    await again.flush();
    expect(File('${file.path}.damaged').readAsStringSync(), contains('Rotta'));
  });

  test('choices that cannot be saved: it says so until they can', () async {
    final vpn = await load();
    await vpn.add('Casa', 'BUONA');
    await vpn.flush();
    expect(vpn.problem, isNull);
    final blocked = Directory('${file.path}.tmp')..createSync();
    vpn.setAuto(true);
    await vpn.flush();
    expect(vpn.problem, contains('non si possono salvare'));
    blocked.deleteSync();
    vpn.setAuto(false);
    await vpn.flush();
    expect(vpn.problem, isNull);
  });

  test('keys lost: importing the file again repairs it', () async {
    final first = await load();
    final p = await first.add('Casa', 'BUONA');
    await first.add('Casa', 'BUONA');
    await first.setRule(via(p, rsi));
    await first.close();
    secrets.all.remove('palinsestra.vpn.${p.id}');
    final again = await load();
    expect(again.problemOf(p.id), contains('importa di nuovo'));
    expect((await again.add('Casa', 'BUONA')).id, p.id);
    expect(again.profiles, hasLength(2));
    expect(again.stateOf(p.id), VpnState.idle);
    expect(NetworkOptions.tunnelFor(const ['c:rsi']), ready);
    // With its keys in place, it is another VPN.
    expect((await again.add('Casa', 'BUONA')).name, 'Casa 3');
  });

  test('a keychain that refuses is not the same as no keys', () async {
    final first = await load();
    final p = await first.add('Casa', 'BUONA');
    await first.setRule(via(p, rsi));
    await first.close();
    secrets.broken = true;
    final again = await load();
    expect(again.stateOf(p.id), VpnState.failed);
    expect(again.problemOf(p.id), contains('non dà le chiavi'));
    expect(again.problemOf(p.id), isNot(contains('importa')));
    await expectLater(
      again.setLogin(p.id, 'io', 'nuova'),
      throwsA(isA<VpnException>()),
      reason: 'nothing was saved: whoever asked must know',
    );
    secrets.broken = false;
    await again.retry(p.id);
    expect(again.stateOf(p.id), VpnState.idle);
  });

  test('the program goes down: it starts again by itself', () async {
    final vpn = await load();
    final p = await vpn.add('Casa', 'BUONA cade');
    await vpn.setEverything(p.id);
    bool isReady(NetworkRoutes r) => r.of(const []) == ready;
    await until(() => applied.where(isReady).length >= 2);
    final i = applied.indexWhere(isReady);
    expect(applied[i + 1].of(const [])!.proxy, isNull);
  });

  test('test: it really connects, then everything as before', () async {
    final vpn = await load();
    final p = await vpn.add('Casa', 'BUONA');
    expect(await vpn.test(p.id), isNull);
    expect(vpn.stateOf(p.id), VpnState.off);
    expect(applied.last, const NetworkRoutes());
    // The test route concerns no channel.
    expect(
      {
        for (final r in applied) ...[
          r.of(const []),
          r.of(const ['c:x', 's:a']),
        ],
      },
      {null},
    );
  });

  test(
    'two tests of the same VPN together do not turn it off for each other',
    () async {
      final vpn = await load();
      final p = await vpn.add('Casa', 'BUONA');
      final release = Completer<void>();
      final longer = vpn.through(p.id, (problem) async {
        await release.future;
        return problem ?? NetworkOptions.routes.tunnels[p.id]?.proxy;
      });
      expect(await vpn.test(p.id), isNull);
      expect(vpn.stateOf(p.id), VpnState.up);
      release.complete();
      expect(await longer, '127.0.0.1:4321');
      expect(vpn.stateOf(p.id), VpnState.off);
      expect(applied.last, const NetworkRoutes());
    },
  );

  test('while retrying, if it goes without VPN it says so', () async {
    File(helper).writeAsStringSync(r'''#!/bin/sh
read -r line
case "$line" in *'"check":true'*) echo '{"event":"checked","full":true}'; exit 0 ;; esac
echo '{"event":"ready","port":4321,"private":[]}'
echo '{"event":"status","state":"connecting"}'
echo '{"event":"status","state":"connecting","problem":"non riesco","direct":true}'
cat >/dev/null
''');
    final vpn = await load();
    final p = await vpn.add('Casa', 'BUONA');
    await vpn.setEverything(p.id);
    await until(() => vpn.state == VpnState.down);
    expect(
      vpnStatusText(vpn),
      'Casa. Non riesco: intanto si usa la rete normale',
    );
  });

  test('without a keychain it lasts for the session, and it says so', () async {
    final vpn = await load();
    secrets.broken = true;
    final p = await vpn.add('Casa', 'BUONA');
    expect(vpn.problem, contains('Portachiavi'));
    await vpn.setEverything(p.id);
    expect(vpn.state, VpnState.idle);
    expect(vpn.problem, contains('Casa'));
    // As soon as it takes something, it takes what was left behind too.
    secrets.broken = false;
    await vpn.add('Lavoro', 'BUONA');
    expect(vpn.problem, isNull);
    expect(secrets.all, hasLength(2));
    secrets.broken = true;
    final other = await vpn.add('Ufficio', 'BUONA');
    expect(vpn.problem, contains('Ufficio'));
    await vpn.remove(other.id);
    expect(vpn.problem, isNull);
  });

  for (final (names, state) in [
    ('localhost,127.0.0.1,::1,*.local,192.168.0.0/16', VpnState.idle),
    // For libmpv these mean every site, or all those that end that way.
    ('*', VpnState.failed),
    ('localhost,com', VpnState.failed),
    ('*.it', VpnState.failed),
  ]) {
    test('no_proxy=$names: ${state.name}', () async {
      final vpn = await load(env: {'no_proxy': names});
      final p = await vpn.add('Casa', 'BUONA');
      await vpn.setEverything(p.id);
      expect(vpn.state, state);
    });
  }

  group('the file from a link', () {
    setUp(() => HttpOverrides.global = null);
    tearDown(() => NetworkOptions.current = const NetworkOptions());

    Future<String> serve(void Function(HttpRequest r) answer) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen(answer);
      return '127.0.0.1:${server.port}';
    }

    test('a server that accepts and never answers ends the wait', () async {
      final at = await serve((_) {});
      await expectLater(
        downloadVpnFile(
          'http://$at/casa.conf',
          wait: const Duration(milliseconds: 300),
        ),
        throwsA(
          isA<VpnException>().having((e) => '$e', 'text', contains('risponde')),
        ),
      );
    });

    test('goes through the proxy of the settings', () async {
      final asked = <Uri>[];
      final at = await serve((r) {
        asked.add(r.requestedUri);
        r.response
          ..write('client')
          ..close();
      });
      NetworkOptions.current = NetworkOptions(proxy: at);
      expect(await downloadVpnFile('http://vpn.example/a.ovpn'), 'client');
      expect('${asked.single}', 'http://vpn.example/a.ovpn');
      expect(await downloadVpnFile('client\nremote a'), isNull);
    });
  });

  test(
    'the channel waits for the VPN and restarts as soon as it is there',
    () async {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      addTearDown(p.dispose);
      final channel = const LibraryBuilder()
          .build([
            LoadedPlaylist(
              const PlaylistSource(
                id: 'a',
                name: 'A',
                kind: SourceKind.url,
                location: 'http://a',
              ),
              M3uDocument.parseString(
                '#EXTM3U\n#EXTINF:-1 tvg-id="x",X HD\nhttp://s/hd\n'
                '#EXTINF:-1 tvg-id="x",X\nhttp://s/sd\n',
              ),
            ),
          ])
          .root
          .allChannels
          .first;
      await p.play(channel);
      engine.ready();
      engine.fail(EngineNotice.vpnChanged);
      expect(p.state, PlaybackState.opening);
      expect(engine.opened, hasLength(2));
      engine.fail(EngineNotice.vpnDown);
      expect(p.state, PlaybackState.failed);
      expect(p.message, contains('VPN'));
      const rules = {'c:id:x': 'ch'};
      NetworkOptions.routes = const NetworkRoutes(
        tunnels: {'ch': NetworkTunnel(block: true)},
        rules: rules,
      );
      expect(engine.opened, hasLength(2), reason: 'still down');
      NetworkOptions.routes = const NetworkRoutes(
        tunnels: {'ch': ready},
        rules: rules,
      );
      await Future<void>.delayed(Duration.zero);
      expect(engine.opened, hasLength(3));
      expect(p.variant, channel.primary);
    },
  );

  group('block by country', () {
    const ok = ProbeResult(HealthStatus.ok);
    const denied = ProbeResult(
      HealthStatus.denied,
      httpCode: 403,
      countryBlock: CountryBlock.maybe,
    );
    ChannelNode channel(String id, [String name = 'RSI']) =>
        const LibraryBuilder()
            .build([
              LoadedPlaylist(
                const PlaylistSource(
                  id: 'a',
                  name: 'A',
                  kind: SourceKind.url,
                  location: '',
                ),
                M3uDocument.parseString(
                  '#EXTM3U\n#EXTINF:-1 tvg-id="$id" group-title="G",$name\n'
                  'http://s/x\n',
                ),
              ),
            ])
            .allChannels
            .single;
    late int asked;
    setUp(() => asked = 0);

    /// From the normal network it always refuses; from the VPN it answers
    /// [there].
    CountryRescue rescue(VpnController vpn, [ProbeResult there = ok]) =>
        CountryRescue(
          vpn..setAuto(true),
          probe: (url, headers) async {
            asked++;
            return NetworkOptions.tunnel == null ? denied : there;
          },
        );

    test('off by default', () async {
      final vpn = await load();
      await vpn.add('Svizzera', 'BUONA');
      expect(vpn.auto, isFalse);
      final r = CountryRescue(vpn, probe: (_, _) async => denied);
      expect(await r(channel('rsi.ch')), isNull);
      expect(vpn.rules, isEmpty);
    });

    test(
      'finds the VPN of the country, remembers it and the channel restarts',
      () async {
        final vpn = await load();
        await vpn.add('Italia', 'BUONA');
        final p = await vpn.add('Svizzera', 'BUONA');
        expect(p.country, 'ch');
        final engine = FakeEngine();
        final playback = PlaybackController(engine)..rescue = rescue(vpn).call;
        addTearDown(playback.dispose);
        final rsi = channel('rsi.ch');
        await playback.play(rsi);
        engine.fail();
        await until(() => vpn.found.value != null);
        expect(vpn.rule('c:id:rsi.ch')!.vpn, p.id);
        expect(asked, 2, reason: 'never through the Italian VPN');
        expect(NetworkOptions.tunnelFor(rsi.primary.route), ready);
        expect(NetworkOptions.tunnelFor(['c:altro', 's:a']), isNull);
        await until(() => engine.opened.length == 2);

        await vpn.close();
        expect((await load()).rule('c:id:rsi.ch')!.auto, rsi.primary.route);
      },
    );

    test('not working from there either: no rule, no insisting', () async {
      final vpn = await load();
      final p = await vpn.add('Svizzera', 'BUONA');
      final r = rescue(vpn, denied);
      expect(await r(channel('rsi.ch')), contains('nemmeno da Svizzera'));
      expect(await r(channel('rsi.ch')), contains('nemmeno da Svizzera'));
      expect(asked, 2);
      expect((vpn.rules.length, vpn.stateOf(p.id)), (0, VpnState.off));
    });

    test(
      'without the right VPN or without knowing the country it says so',
      () async {
        final vpn = await load();
        await vpn.add('Italia', 'BUONA');
        final r = rescue(vpn);
        expect(
          await r(channel('rsi.ch')),
          contains('Svizzera. Non hai una VPN'),
        );
        expect(await r(channel('boh')), contains('Non so di che Paese'));
        expect(asked, 2);
        // A channel that is off is not a block.
        final off = CountryRescue(
          vpn,
          probe: (_, _) async => const ProbeResult(HealthStatus.notFound),
        );
        expect(await off(channel('rai.it')), isNull);
        // But if the playlist marks it as blocked, it is tried anyway.
        expect(await off(channel('rai.uno.it', 'Rai Ⓖ')), contains('nemmeno'));
        expect(vpn.rules, isEmpty);
      },
    );

    test('the choices of the user always win', () async {
      final vpn = await load();
      final p = await vpn.add('Svizzera', 'BUONA');
      final r = rescue(vpn), rsi = channel('rsi.ch');
      const group = VpnRule(target: 'g:a/g', label: 'G');
      await vpn.setRule(group);
      expect(await r(rsi), isNull);
      await vpn.clearRule(group.target);
      await vpn.setEverything(p.id);
      expect(await r(rsi), isNull);
      await vpn.setEverything(null);
      vpn.setAuto(false);
      expect(await r(rsi), isNull);
      expect(asked, 0);
      vpn.setAuto(true);
      await r(rsi);
      expect(vpn.profileOf(rsi.primary.route)?.id, p.id);
      // Once the found choice is removed, the search can run again.
      await vpn.clearRule('c:id:rsi.ch');
      await r(rsi);
      expect(vpn.profileOf(rsi.primary.route)?.id, p.id);
      // Chosen later, by hand, for the whole group.
      await vpn.setRule(group);
      expect(vpn.profileOf(rsi.primary.route), isNull);
    });
  });

  test('"only this" drops the wider choices, and out leaves nothing', () async {
    final vpn = await load();
    await vpn.add('svizzera', 'BUONA');
    final id = vpn.profiles.single.id;
    const route = ['c:1', 'g:a/G', 's:a'];
    await vpn.choose(route, 1, 'G', id);
    await vpn.choose(route, 0, 'Uno', null, only: true);
    // The group would take it back: the normal network has to be written down.
    expect(vpn.profileOf(route), isNull);
    expect(vpn.rule('c:1'), isNotNull);
    await vpn.choose(route, 0, 'Uno', id, only: true);
    expect(vpn.rules.map((r) => r.target), ['c:1']);
    await vpn.chooseAll([(route, 0, 'Uno')], null, only: true);
    expect(vpn.rules, isEmpty);
    await vpn.close();
  }, skip: Platform.isWindows);

  test('what libmpv cannot send through the VPN', () {
    String? out(String url) => EngineNotice.outsideVpn(ready, url);
    expect(out('https://a.example/x.m3u8'), isNull);
    expect(out('rtsp://a.example/x'), 'rtsp');
    expect(out('udp://@239.0.0.1:1234'), 'udp');
    expect(out('rtsp://192.168.1.9/x'), isNull);
    expect(out('rtsp://192.168.7.9/x'), 'rtsp', reason: 'network of the VPN');
  });

  Future<void> section(
    WidgetTester tester,
    VpnController vpn, [
    String? path,
  ]) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: VpnSection(vpn: vpn, pick: () async => path),
        ),
      ),
    ),
  );
  Future<void> wait(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  testWidgets('Test: one at a time, and its result does not hide the state', (
    tester,
  ) async {
    // Connects slowly, and goes down when the file `down` appears.
    File(helper).writeAsStringSync(r'''#!/bin/sh
here=$(dirname "$0")
read -r line
case "$line" in *'"check":true'*) echo '{"event":"checked","full":true}'; exit 0 ;; esac
echo '{"event":"ready","port":4321,"private":[]}'
(while [ -d "$here" ]; do [ -f "$here/down" ] && echo '{"event":"status","state":"down"}' && exit; sleep 0.05; done) &
while read -r line; do
  echo "$line" >>"$here/asked"
  sleep 0.3
  echo '{"event":"status","state":"up"}'
done
''');
    late VpnController vpn;
    late VpnProfile p;
    await tester.runAsync(() async {
      vpn = await load();
      p = await vpn.add('Casa', 'BUONA');
      await vpn.setRule(via(p, rsi));
    });
    await section(tester, vpn);
    final button = find.byKey(const Key('vpn-test-Casa'));
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() => tester.tap(button));
      await tester.pump();
    }
    await wait(
      tester,
      () => find.text('Prova: Funziona ✓').evaluate().isNotEmpty,
    );
    expect(find.text('Collegata'), findsOneWidget);
    expect(File('${dir.path}/asked').readAsLinesSync(), hasLength(1));
    File('${dir.path}/down').writeAsStringSync('');
    await wait(tester, () => vpn.stateOf(p.id) == VpnState.down);
    await tester.pump();
    expect(find.textContaining('Funziona'), findsNothing);
    expect(find.textContaining('intanto si usa la rete normale'), findsOne);
    await tester.runAsync(vpn.close);
  }, skip: Platform.isWindows);

  testWidgets('a file with letters of an old Windows alphabet is read', (
    tester,
  ) async {
    final conf = File('${dir.path}/casa.conf')
      ..writeAsBytesSync([...'# Citt'.codeUnits, 0xe0, ...'\nBUONA'.codeUnits]);
    late VpnController vpn;
    await tester.runAsync(() async => vpn = await load());
    await section(tester, vpn, conf.path);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('vpn-import'))),
    );
    await wait(tester, () => vpn.profiles.isNotEmpty);
    expect(vpn.profiles.single.name, 'casa');
    await tester.runAsync(vpn.close);
  }, skip: Platform.isWindows);

  testWidgets('two files with the same name are two different choices', (
    tester,
  ) async {
    late VpnController vpn;
    final channels = const LibraryBuilder()
        .build([
          LoadedPlaylist(
            const PlaylistSource(
              id: 'a',
              name: 'A',
              kind: SourceKind.url,
              location: '',
            ),
            M3uDocument.parseString(
              '#EXTM3U\n#EXTINF:-1,Uno\nhttp://s/1\n#EXTINF:-1,Due\nhttp://s/2\n',
            ),
          ),
        ])
        .allChannels
        .toList();
    await tester.runAsync(() async {
      vpn = await load();
      final first = await vpn.add('wg0', 'BUONA 1');
      await vpn.add('wg0', 'BUONA 2');
      await vpn.setEverything(first.id);
    });
    expect([for (final p in vpn.profiles) p.name], ['wg0', 'wg0 2']);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showVpnChoice(
              context,
              vpn,
              label: 'Uno',
              route: channels.first.primary.route,
              among: channels,
            ),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('vpn-from-${vpn.profiles.last.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('vpn-many')));
    await tester.pumpAndSettle();
    expect(find.text('Adesso da wg0'), findsNWidgets(2));
    expect(
      [
        for (final c in tester.widgetList<CheckboxListTile>(
          find.byType(CheckboxListTile),
        ))
          c.value,
      ],
      [false, false],
    );
    await tester.runAsync(vpn.close);
  }, skip: Platform.isWindows);

  testWidgets('imports a file with a password, then the choice for a channel', (
    tester,
  ) async {
    late VpnController vpn;
    final conf = File('${dir.path}/svizzera.ovpn')..writeAsStringSync('CHIUSA');
    await tester.runAsync(() async => vpn = await load());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                VpnSection(vpn: vpn, pick: () async => conf.path),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showVpnChoice(
                      context,
                      vpn,
                      label: 'RSI LA 1',
                      route: const ['c:rsi', 's:a'],
                    ),
                    child: const Text('apri'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
    }

    expect(find.byKey(const Key('vpn-switch')), findsNothing);
    // Outside fake time: real processes start here.
    Future<void> tap(Finder f) => tester.runAsync(() => tester.tap(f));
    await tap(find.byKey(const Key('vpn-import')));
    final ok = find.byKey(const Key('vpn-login-ok'));
    await waitFor(() => ok.evaluate().isNotEmpty);
    await tester.enterText(find.byKey(const Key('vpn-user')), 'io');
    await tester.enterText(find.byKey(const Key('vpn-password')), 'segreta');
    await tap(ok);
    await waitFor(() => vpn.profiles.isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('svizzera'), findsOneWidget);
    expect(find.text('Non ci passa ancora nulla'), findsOneWidget);

    await tester.ensureVisible(find.text('apri'));
    await tap(find.text('apri'));
    await tester.pumpAndSettle();
    expect(find.text('Adesso usa la rete normale.'), findsOneWidget);
    await tap(find.byKey(const Key('vpn-step-0')));
    await waitFor(() => vpn.state == VpnState.idle);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'RSI LA 1'), findsOneWidget);
    expect(find.textContaining('Scollegata'), findsOneWidget);
    final block = find.byKey(const Key('vpn-block-svizzera'));
    expect(tester.widget<SwitchListTile>(block).value, isFalse);
    await tester.runAsync(vpn.flush);
    expect(jsonDecode(file.readAsStringSync())['rules'], [
      {'target': 'c:rsi', 'label': 'RSI LA 1', 'vpn': vpn.profiles.single.id},
    ]);

    // Out again, in one step and without leaving a choice behind.
    await tester.ensureVisible(find.text('apri'));
    await tap(find.text('apri'));
    await tester.pumpAndSettle();
    expect(
      find.text('Adesso passa da svizzera, scelta per questo canale.'),
      findsOneWidget,
    );
    await tap(find.byKey(const Key('vpn-direct')));
    await waitFor(() => vpn.rules.isEmpty);
    await tester.pumpAndSettle();

    // Everything through the VPN: only after saying yes, and with the way out
    // in plain sight.
    final all = find.byKey(const Key('vpn-all-svizzera'));
    await tester.ensureVisible(all);
    await tap(all);
    await tester.pumpAndSettle();
    expect(vpn.everything, isNull);
    await tap(find.byKey(const Key('vpn-all-ok')));
    await waitFor(() => vpn.everything != null);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('vpn-only-chosen')));
    await tap(find.byKey(const Key('vpn-only-chosen')));
    await waitFor(() => vpn.everything == null);
    await tester.pumpAndSettle();
    await tester.runAsync(vpn.close);
  }, skip: Platform.isWindows);
}
