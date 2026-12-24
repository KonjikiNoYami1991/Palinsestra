// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/keychain_vault.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/vpn_section.dart';
import 'package:palinsestra/src/vpn.dart';
import 'package:storage_core/storage_core.dart';

import 'helpers.dart';

class _Secrets implements SecretStore {
  final all = <String, String>{};
  bool broken = false;

  T _try<T>(T Function() f) => broken ? throw StateError('chiuso') : f();
  @override
  Future<String?> read(String key) async => _try(() => all[key]);
  @override
  Future<void> write(String key, String value) async =>
      _try(() => all[key] = value);
  @override
  Future<void> delete(String key) async => _try(() => all.remove(key));
  @override
  Future<Map<String, String>> readAll() async => _try(() => {...all});
}

/// Programma d'appoggio finto: risponde come quello vero, e obbedisce alla
/// configurazione ("cade" = si chiude subito dopo essere partito).
const _helper = r'''#!/bin/sh
read -r line
case "$line" in
  *BUONA*'"check":true'*) echo '{"event":"checked","endpoint":"vpn.example:51820","full":true,"private":[]}'; exit 0 ;;
  *'"check":true'*) echo '{"event":"error","message":"manca PrivateKey"}'; exit 1 ;;
esac
echo '{"event":"ready","port":4321,"private":["192.168.7.0/24"]}'
echo '{"event":"status","state":"up","rx":1,"tx":1}'
case "$line" in *cade*) exit 1 ;; esac
cat >/dev/null
''';

void main() {
  late Directory dir;
  late File file;
  late String helper;
  late _Secrets secrets;
  late List<NetworkTunnel?> applied;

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
    NetworkOptions.tunnel = null;
    dir.deleteSync(recursive: true);
  });

  Future<VpnController> load({
    String? at,
    Map<String, String> env = const {},
  }) async {
    final vpn = await VpnController.load(
      file,
      secrets: secrets,
      apply: (t) async => applied.add(NetworkOptions.tunnel = t),
      helper: at ?? helper,
      environment: env,
    );
    addTearDown(vpn.close);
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

  test('importa, accende, spegne; le chiavi solo nel portachiavi', () async {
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
    expect(p.endpoint, 'vpn.example:51820');
    await vpn.setEnabled(true);
    await until(() => vpn.state == VpnState.up);
    // Prima si chiude tutto, poi arriva il tunnel.
    expect(applied, [const NetworkTunnel(), ready]);
    await vpn.flush();
    expect(file.readAsStringSync(), isNot(contains('SEGRETO')));
    expect(secrets.all.values, ['BUONA SEGRETO']);

    await vpn.setEnabled(false);
    expect(applied.last, isNull);
    await vpn.remove(p.id);
    expect(secrets.all, isEmpty);
    expect(vpn.profiles, isEmpty);
  });

  test('riaperta: riparte da sola, bloccando prima la rete', () async {
    final first = await load();
    await first.add('Casa', 'BUONA');
    await first.setEnabled(true);
    await first.close();
    applied.clear();
    final again = await load();
    expect(applied.first, const NetworkTunnel());
    await until(() => again.state == VpnState.up);
    expect(applied.last, ready);
  });

  test('in ogni guaio la rete resta chiusa e lo si dice', () async {
    final vpn = await load();
    await vpn.add('Casa', 'BUONA');
    await vpn.setEnabled(true);
    await vpn.close();
    final saved = file.readAsStringSync();

    Future<void> blocked(
      String about, {
      String? at,
      Map<String, String> env = const {},
    }) async {
      applied.clear();
      final v = await load(at: at, env: env);
      await until(() => v.state == VpnState.failed);
      expect(v.problem, contains(about));
      expect(applied.toSet(), {const NetworkTunnel()});
    }

    await blocked('non parte', at: '${dir.path}/manca');
    await blocked('no_proxy', env: {'NO_PROXY': 'localhost,.example.com'});
    secrets.all.clear();
    await blocked('portachiavi');
    file.writeAsStringSync('{rovinato');
    await blocked('Non riesco a leggere');
    file.writeAsStringSync(saved);
  });

  test('il programma cade: rete chiusa e riavvio', () async {
    final vpn = await load();
    await vpn.add('Casa', 'BUONA cade');
    await vpn.setEnabled(true);
    await until(() => applied.where((t) => t == ready).length >= 2);
    final i = applied.indexOf(ready);
    expect(applied[i + 1], const NetworkTunnel());
    expect(applied, isNot(contains(null)));
  });

  test('senza portachiavi vale per la sessione, e lo dice', () async {
    final vpn = await load();
    secrets.broken = true;
    await vpn.add('Casa', 'BUONA');
    expect(vpn.problem, contains('Portachiavi'));
    await vpn.setEnabled(true);
    await until(() => vpn.state == VpnState.up);
  });

  test('no_proxy con soli indirizzi di casa va bene', () async {
    final vpn = await load(env: {'no_proxy': 'localhost,127.0.0.1,*.local'});
    await vpn.add('Casa', 'BUONA');
    await vpn.setEnabled(true);
    await until(() => vpn.state == VpnState.up);
  });

  test('il canale aspetta la VPN e riparte appena c\'è', () async {
    final engine = FakeEngine();
    final p = PlaybackController(engine);
    addTearDown(p.dispose);
    final channel = LibraryBuilder()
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
    NetworkOptions.tunnel = const NetworkTunnel();
    expect(engine.opened, hasLength(2), reason: 'ancora ferma');
    NetworkOptions.tunnel = ready;
    await Future<void>.delayed(Duration.zero);
    expect(engine.opened, hasLength(3));
    expect(p.variant, channel.primary);
  });

  testWidgets('impostazioni: importa un file e accende', (tester) async {
    late VpnController vpn;
    final conf = File('${dir.path}/ufficio.conf')..writeAsStringSync('BUONA');
    await tester.runAsync(() async => vpn = await load());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VpnSection(vpn: vpn, pick: () async => conf.path),
          ),
        ),
      ),
    );
    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
    }

    final toggle = find.byKey(const Key('vpn-switch'));
    expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
    // Fuori dal tempo finto: qui partono processi veri.
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('vpn-import'))),
    );
    await waitFor(() => vpn.profiles.isNotEmpty);
    await tester.pump();
    expect(find.text('ufficio'), findsOneWidget);
    await tester.runAsync(() => tester.tap(toggle));
    await waitFor(() => vpn.state == VpnState.up);
    await tester.pump();
    expect(find.text('Collegata a ufficio'), findsOneWidget);
    await tester.runAsync(vpn.flush);
    expect(jsonDecode(file.readAsStringSync())['enabled'], isTrue);
    await tester.runAsync(vpn.close);
  }, skip: Platform.isWindows);
}
