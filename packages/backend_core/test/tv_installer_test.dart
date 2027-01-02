// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:test/test.dart';

/// The fake component: it answers like `vpn/install.go`. Files are good if they
/// start with `ok-android-` and the version, or with `ok-lg`.
const helper = r'''#!/bin/sh
read first
echo '{"event":"ready"}'
while read line; do
  echo "$line" >> "$0.log"
  case "$line" in
    *'"do":"inspect"'*)
      for f in $(echo "$line" | grep -o '/[^"]*'); do
        case "$(head -c 40 "$f")" in
          ok-android-*) echo '{"event":"package","file":"'$f'","kind":"android","version":"0.1.0","code":4,"minSdk":'$(head -c 13 "$f" | tail -c 2)'}';;
          ok-lg*) echo '{"event":"package","file":"'$f'","kind":"lg","version":"0.8.2"}';;
          *) echo '{"event":"package","file":"'$f'","message":"no"}';;
        esac
      done
      echo '{"event":"inspected"}';;
    *'"do":"scan"'*)
      echo '{"event":"found","kind":"android","address":"192.168.1.50","port":37001,"wireless":true}'
      echo '{"event":"found","kind":"android","address":"192.168.1.50","pair":37002,"wireless":true}'
      echo '{"event":"found","kind":"lg","address":"192.168.1.60","keys":true,"name":"salotto"}'
      echo '{"event":"scanned"}';;
    *'"do":"pair","address":"192.168.1.99'*) ;;
    *'"code":"000000"'*) echo '{"event":"error","code":"code","message":"Il codice non va"}';;
    *'"do":"pair"'*) echo '{"event":"paired"}';;
    *'"address":"192.168.1.99'*) echo '{"event":"step","step":"authorize","percent":0}';;
    *'"do":"install"'*)
      echo '{"event":"step","step":"connect","percent":0}'
      echo '{"event":"step","step":"send","percent":50}'
      echo '{"event":"done","name":"Finta","version":"0.1.0","updated":true,"opened":true,"off":true}';;
  esac
done
''';

void main() {
  late Directory tmp;
  late TvInstaller installer;
  late File log;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('palinsestra-inst');
    final program = File('${tmp.path}/helper')..writeAsStringSync(helper);
    Process.runSync('chmod', ['+x', program.path]);
    log = File('${program.path}.log');
    installer = TvInstaller(
      folder: Directory('${tmp.path}/installers'),
      helper: program.path,
    );
  });

  tearDown(() async {
    await installer.close();
    tmp.deleteSync(recursive: true);
  });

  File make(String name, String text) =>
      File('${tmp.path}/$name')..writeAsStringSync(text);

  test('keeps the good files and installs what is needed', () async {
    expect(await installer.add(make('foto.apk', 'altro')), isNotNull);
    expect(installer.packages, isEmpty);
    expect(await installer.add(make('a.apk', 'ok-android-29')), isNull);
    expect(await installer.add(make('b.apk', 'ok-android-26')), isNull);
    expect(await installer.add(make('c.ipk', 'ok-lg')), isNull);
    expect(
      {for (final p in installer.packages) p.name},
      {
        'palinsestra-standard.apk',
        'palinsestra-legacy.apk',
        'palinsestra-tv-lg.ipk',
      },
    );

    await installer.search(host: '192.168.1.50');
    final tv = installer.targets.firstWhere((t) => t.kind == 'android');
    expect((tv.port, tv.pairPort, tv.wireless), (37001, 37002, true));
    expect(await installer.pair(tv.address, tv.pairPort, '000000'), isFalse);
    expect(installer.problemCode, 'code');
    expect(await installer.pair(tv.address, tv.pairPort, '123456'), isTrue);
    expect(installer.isPaired(tv), isTrue);
    await installer.install(tv);
    expect(installer.stage, InstallStage.done);
    expect(installer.result!.off, isTrue);
    final order = jsonDecode(log.readAsLinesSync().last) as Map;
    expect(order['address'], '192.168.1.50:37001');
    expect(order['files'], hasLength(3));

    // Closed and reopened: the key is new, the files are still there.
    await installer.close();
    await installer.search(host: '192.168.1.50');
    expect(installer.isPaired(tv), isFalse);
    expect(installer.packages, hasLength(3));
  });

  test('given up halfway, it can start again', () async {
    await installer.add(make('a.apk', 'ok-android-29'));
    const wrong = InstallTarget(
      kind: 'android',
      address: '192.168.1.99',
      port: 5555,
    );
    Future<void> reach(InstallStage stage) async {
      while (installer.stage != stage) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    // The TV waits for an answer that does not come.
    final work = installer.install(wrong);
    await reach(InstallStage.authorize);
    await installer.cancel();
    await work;
    expect((installer.stage, installer.problem), (InstallStage.idle, null));

    final pairing = installer.pair(wrong.address, 37002, '123456');
    await reach(InstallStage.pairing);
    await installer.cancel();
    expect(await pairing, isFalse);
    expect(installer.isPaired(wrong), isFalse);

    await installer.install(
      const InstallTarget(
        kind: 'android',
        address: '192.168.1.50',
        port: 37001,
      ),
    );
    expect(installer.stage, InstallStage.done);
    // With nothing in progress it does nothing.
    await installer.cancel();
    expect(installer.stage, InstallStage.done);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('plain debugging wins over the one that needs pairing', () {
    const plain = InstallTarget(kind: 'android', address: 'a', port: 5555);
    const secure = InstallTarget(
      kind: 'android',
      address: 'a',
      port: 40000,
      wireless: true,
    );
    for (final t in [plain.merge(secure), secure.merge(plain)]) {
      expect((t.port, t.wireless), (5555, false));
    }
  });

  test('the page gives everyone the right file', () async {
    await installer.add(make('a.apk', 'ok-android-29'));
    await installer.add(make('b.apk', 'ok-android-26'));
    await installer.add(make('c.ipk', 'ok-lg'));
    String? fit(String agent) =>
        DownloadPage.fit(agent, installer.packages)?.name;
    expect(fit('(Linux; Android 14; Pixel)'), 'palinsestra-standard.apk');
    expect(fit('(Linux; Android 10; K)'), 'palinsestra-standard.apk');
    expect(fit('(Linux; Android 9; AFTKA)'), 'palinsestra-legacy.apk');
    expect(fit('(Linux; Android 7.1.2; AFTT)'), isNull);
    expect(fit('(iPhone; CPU iPhone OS 26_0)'), isNull);

    final server = await DownloadPage.open(() => installer.packages, port: 0);
    addTearDown(server.close);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<HttpClientResponse> get(String path) async => (await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/$path'),
    )).close();
    final page = await utf8.decodeStream(await get(''));
    expect(page, contains('href="palinsestra-standard.apk"'));
    expect(page, isNot(contains('.ipk')));
    final file = await get('palinsestra-legacy.apk');
    expect(
      '${file.headers.contentType}',
      'application/vnd.android.package-archive',
    );
    expect(await utf8.decodeStream(file), 'ok-android-26');
    for (final path in ['altro', '..%2fhelper', 'palinsestra-tv-lg.ipk']) {
      final r = await get(path);
      expect(r.statusCode, 404);
      await r.drain<void>();
    }
  });
}
