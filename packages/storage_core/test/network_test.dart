// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

void main() {
  test('proxy typed by hand: cleaned up or refused with an explanation', () {
    expect(NetworkOptions.parseProxy('  '), isNull);
    expect(
      NetworkOptions.parseProxy('proxy.example:3128'),
      'proxy.example:3128',
    );
    expect(NetworkOptions.parseProxy('http://10.0.0.1:80/'), '10.0.0.1:80');
    expect(NetworkOptions.parseProxy('[fd00::1]:8080'), '[fd00::1]:8080');
    for (final bad in [
      'proxy.example',
      'socks5://a:1',
      'http://tizio:pw@a.example:1',
      'a.example:99999',
      'a.example:80/x',
      'a b:80',
    ]) {
      expect(
        () => NetworkOptions.parseProxy(bad),
        throwsFormatException,
        reason: bad,
      );
    }
  });

  test(
    'the home network does not go through the proxy, the rest does',
    () async {
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => proxy.close(force: true));
      final seen = <Uri>[];
      proxy.listen((r) async {
        seen.add(r.requestedUri);
        r.response.write('dal proxy');
        await r.response.close();
      });
      addTearDown(() => NetworkOptions.current = const NetworkOptions());
      final client = NetworkOptions.client();
      addTearDown(client.close);
      // Changed after creating the client: they apply just the same.
      NetworkOptions.current = NetworkOptions(proxy: '127.0.0.1:${proxy.port}');
      final r = await (await client.getUrl(
        Uri.parse('http://canali.example/lista'),
      )).close();
      expect(r.statusCode, 200);
      expect(seen.single.host, 'canali.example');
      for (final local in ['127.0.0.1', '192.168.1.9', 'nas', 'nas.local']) {
        expect(
          NetworkOptions.current.proxyFor(Uri(scheme: 'http', host: local)),
          isNull,
        );
      }
    },
  );
}
