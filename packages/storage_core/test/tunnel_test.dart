// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => NetworkOptions.tunnel = null);

  test('che cosa passa dal tunnel', () {
    const all = NetworkTunnel(proxy: '127.0.0.1:1');
    // I nomi di casa li controlla il proxy; un numero può essere un indirizzo.
    for (final host in ['canali.example', '8.8.8.8', 'nas', '134744072']) {
      expect(all.covers(host), isTrue, reason: host);
    }
    for (final host in ['127.0.0.1', 'localhost', '192.168.1.9', '::1']) {
      expect(all.covers(host), isFalse, reason: host);
    }
    const home = NetworkTunnel(
      proxy: '127.0.0.1:1',
      private: ['192.168.0.0/23', '127.0.0.0/8'],
    );
    expect(home.covers('192.168.1.9'), isTrue);
    expect(home.covers('192.168.2.9'), isFalse);
    expect(home.covers('127.0.0.1'), isFalse);
  });

  test('da un processo all\'altro: nel dubbio non esce nulla', () {
    const t = NetworkTunnel(proxy: '127.0.0.1:5', private: ['10.0.0.0/8']);
    expect(NetworkTunnel.fromJson(jsonDecode(jsonEncode(t.toJson()))), t);
    expect(NetworkTunnel.fromJson(null), isNull);
    expect(NetworkTunnel.fromJson('boh')!.proxy, isNull);
  });

  test('VPN accesa ma ferma: la richiesta non parte', () async {
    NetworkOptions.tunnel = const NetworkTunnel();
    final client = NetworkOptions.client();
    addTearDown(client.close);
    for (final url in ['http://canali.example/', 'https://canali.example/']) {
      await expectLater(
        client.getUrl(Uri.parse(url)),
        throwsA(isA<VpnDownException>()),
      );
    }
    await expectLater(
      NetworkOptions.connect(
        'canali.example',
        21,
        timeout: const Duration(seconds: 1),
      ),
      throwsA(isA<VpnDownException>()),
    );
  });

  test('la VPN vince sul proxy delle preferenze e segue i cambi', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => proxy.close(force: true));
    proxy.listen((r) async {
      r.response.write('dal tunnel');
      await r.response.close();
    });
    addTearDown(() => NetworkOptions.current = const NetworkOptions());
    NetworkOptions.current = const NetworkOptions(proxy: '127.0.0.1:1');
    final changes = <NetworkTunnel?>[];
    final sub = NetworkOptions.tunnelChanges.listen(changes.add);
    addTearDown(sub.cancel);
    final tunnel = NetworkTunnel(proxy: '127.0.0.1:${proxy.port}');
    NetworkOptions.tunnel = tunnel;
    NetworkOptions.tunnel = NetworkTunnel(proxy: tunnel.proxy);
    expect(changes, [tunnel]);
    final client = NetworkOptions.client();
    addTearDown(client.close);
    final r = await (await client.getUrl(Uri.parse('http://canali.example/')))
        .close();
    expect(await utf8.decodeStream(r), 'dal tunnel');
  });

  test('collegamento grezzo (FTP) attraverso il CONNECT del proxy', () async {
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(proxy.close);
    final asked = Completer<String>();
    proxy.listen((s) {
      s.listen((bytes) {
        final text = utf8.decode(bytes);
        if (!asked.isCompleted) {
          asked.complete(text.split('\r\n').first);
          // La prima riga del server arriva attaccata alla risposta.
          s.write('HTTP/1.1 200 OK\r\n\r\n220 ciao\r\n');
        } else {
          s.write('eco $text');
          s.close();
        }
      });
    });
    NetworkOptions.tunnel = NetworkTunnel(proxy: '127.0.0.1:${proxy.port}');
    final s = await NetworkOptions.connect(
      'ftp.example',
      21,
      timeout: const Duration(seconds: 5),
    );
    s.write('USER x');
    expect(await utf8.decodeStream(s), '220 ciao\r\neco USER x');
    expect(await asked.future, 'CONNECT ftp.example:21 HTTP/1.1');
    s.destroy();
  });
}
