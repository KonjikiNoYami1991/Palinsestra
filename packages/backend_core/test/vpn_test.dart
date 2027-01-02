// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

@TestOn('!windows')
library;

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart' show SecretStore;
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

class _Secrets implements SecretStore {
  final all = <String, String>{};
  @override
  Future<String?> read(String key) async => all[key];
  @override
  Future<void> write(String key, String value) async => all[key] = value;
  @override
  Future<void> delete(String key) async => all.remove(key);
  @override
  Future<Map<String, String>> readAll() async => all;
}

/// The VPN itself is in `app/test/vpn_test.dart`; here, a support program that
/// starts and never answers.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vpn'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<VpnService> service(String script) async {
    final helper = File('${dir.path}/helper')..writeAsStringSync(script);
    Process.runSync('chmod', ['+x', helper.path]);
    final vpn = VpnService(
      File('${dir.path}/vpn.json'),
      secrets: _Secrets(),
      apply: (routes) async => NetworkOptions.routes = routes,
      helper: helper.path,
      environment: const {},
      patience: const Duration(milliseconds: 500),
    );
    await vpn.start();
    addTearDown(() async {
      await vpn.close();
      NetworkOptions.routes = const NetworkRoutes();
    });
    return vpn;
  }

  test('a check without an answer does not last for ever', () async {
    final vpn = await service('#!/bin/sh\nexec sleep 30\n');
    await expectLater(vpn.add('Casa', 'x'), throwsA(isA<VpnException>()));
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('one that starts and is never ready is given up', () async {
    final vpn = await service(r'''#!/bin/sh
read -r line
case "$line" in *'"check":true'*) echo '{"event":"checked"}'; exit 0 ;; esac
exec sleep 30
''');
    final p = await vpn.add('Casa', 'x');
    await vpn.setEverything(p.id);
    expect(vpn.stateOf(p.id), VpnState.failed);
    expect(vpn.problemOf(p.id), isNotNull);
  }, timeout: const Timeout(Duration(seconds: 10)));
}
