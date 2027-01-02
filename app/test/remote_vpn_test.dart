// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/remote_vpn.dart';
import 'package:palinsestra/src/vpn.dart';

import 'helpers.dart';

const _helper = r'''#!/bin/sh
read -r line
case "$line" in
  *CHIUSA*'"username":"io"'*'"check":true'*|*BUONA*'"check":true'*) echo '{"event":"checked","kind":"openvpn","login":false,"endpoint":"ch.example:1194","full":true,"private":[]}'; exit 0 ;;
  *CHIUSA*'"check":true'*) echo '{"event":"checked","kind":"openvpn","login":true,"endpoint":"ch.example:1194","full":true,"private":[]}'; exit 0 ;;
  *'"check":true'*) echo '{"event":"error","message":"manca PrivateKey"}'; exit 1 ;;
esac
echo '{"event":"ready","port":4321,"private":[]}'
while read -r line; do echo '{"event":"status","state":"up"}'; done
''';

class _Secrets implements SecretStore {
  final all = <String, String>{};
  bool broken = false;
  @override
  Future<String?> read(String key) async => all[key];
  @override
  Future<void> write(String key, String value) async =>
      broken ? throw StateError('closed') : all[key] = value;
  @override
  Future<void> delete(String key) async => all.remove(key);
  @override
  Future<Map<String, String>> readAll() async => {...all};
}

void main() {
  test('the VPN from the phone: file, test, choices for every level', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final list = File('${t.dir.path}/a.m3u')
      ..writeAsStringSync(
        '#EXTM3U\n#EXTINF:-1 group-title="G",Uno\nhttp://s/1.ts\n'
        '#EXTINF:-1 group-title="G",Due\nhttp://s/2.ts\n',
      );
    await lib.addSource(name: 'Mia', location: list.path);
    final secrets = _Secrets();
    final helper = File('${t.dir.path}/helper')..writeAsStringSync(_helper);
    Process.runSync('chmod', ['+x', helper.path]);
    final vpn = await VpnController.load(
      File('${t.dir.path}/vpn.json'),
      secrets: secrets,
      apply: t.backend.setRoutes,
      helper: helper.path,
      environment: const {},
    );
    addTearDown(() async {
      await vpn.close();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final view = RemoteView(lib, Lcn());
    final remote = RemoteVpn(vpn, lib, view);
    view.ruleOf = remote.ruleOf;
    Matcher refused(String part) => throwsA(
      isA<RemoteRefused>().having((e) => e.message, 'm', contains(part)),
    );

    await expectLater(remote.change({'do': 'add'}), refused('Scegli il file'));
    await expectLater(
      remote.change({'do': 'add', 'config': 'boh'}),
      refused('PrivateKey'),
    );
    final file = {'do': 'add', 'name': 'Svizzera', 'config': 'CHIUSA'};
    await expectLater(remote.change(file), refused('nome utente'));
    await remote.change({...file, 'username': 'io', 'password': 'segreta'});
    final id = vpn.profiles.single.id;
    final about = jsonEncode(remote.about());
    expect(about, isNot(matches('CHIUSA|segreta|ch.example')));
    expect(vpn.profiles.single.country, 'ch');
    await remote.change({'do': 'test', 'vpn': id});

    final source = lib.sources.single.id;
    final channel = lib.library!.root.allChannels.first;
    final g =
        ((await view.groups(source, {}))['items']! as List).single
            as Map<String, Object?>;
    expect(g.containsKey('vpn'), isFalse);
    await remote.change({
      'do': 'rule',
      'of': 'group',
      'id': source,
      'key': g['key'],
      'vpn': id,
    });
    expect(vpn.profileOf(channel.primary.route)?.id, id);
    expect(
      ((await view.groups(source, {}))['items']! as List).single,
      containsPair('vpn', id),
    );
    final one = {
      'do': 'rule',
      'of': 'channel',
      'id': source,
      'group': g['key'],
      'key': channel.key.value,
    };
    await remote.change({...one, 'vpn': null});
    expect(vpn.profileOf(channel.primary.route), isNull);
    final rows =
        (await view.channels(source, {'group': g['key']}))['items']! as List;
    expect(rows.first, containsPair('vpn', null));
    expect((rows.last as Map).containsKey('vpn'), isFalse);
    await remote.change({...one, 'inherit': true});
    expect(vpn.profileOf(channel.primary.route)?.id, id);
    await remote.change({'do': 'rule', 'id': source, 'vpn': id});
    expect(remote.ruleOf('s:$source'), {'vpn': id});
    await remote.change({'do': 'general', 'on': false, 'everything': id});
    expect((vpn.enabled, vpn.everything), (false, id));
    await remote.change({
      'do': 'set',
      'vpn': id,
      'block': true,
      'country': 'IT',
    });
    expect(
      (vpn.profiles.single.block, vpn.profiles.single.country),
      (true, 'it'),
    );
    await expectLater(
      remote.change({'do': 'rule', 'id': source, 'vpn': 'altra'}),
      refused('non c\'è più'),
    );
    // What was not saved is told to whoever asked.
    final login = {
      'do': 'login',
      'vpn': id,
      'username': 'io',
      'password': 'nuova',
    };
    secrets.broken = true;
    await expectLater(remote.change(login), refused('solo finché'));
    secrets.broken = false;
    await remote.change(login);
    await remote.change({'do': 'remove', 'vpn': id});
    expect(vpn.rules, isEmpty);
  }, skip: Platform.isWindows);
}
