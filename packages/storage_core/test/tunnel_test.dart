// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => NetworkOptions.routes = const NetworkRoutes());

  test('what goes through the tunnel', () {
    const all = NetworkTunnel(proxy: '127.0.0.1:1');
    // Home names are checked by the proxy; a number may be an address.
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

  test('from one process to another: if in doubt nothing goes out', () {
    const t = NetworkTunnel(proxy: '127.0.0.1:5', private: ['10.0.0.0/8']);
    expect(NetworkTunnel.fromJson(jsonDecode(jsonEncode(t.toJson()))), t);
    const routes = NetworkRoutes(
      tunnels: {'ch': t},
      rules: {'c:rsi': 'ch', 's:casa': null},
      everything: 'ch',
    );
    final back = NetworkRoutes.fromJson(jsonDecode(jsonEncode(routes)));
    expect(back, routes);
    expect(back.of(['s:casa']), isNull);
    for (final odd in [null, 'boh']) {
      NetworkOptions.routes = NetworkRoutes.fromJson(odd);
      expect(
        () => const NetworkOptions().proxyFor(Uri.parse('http://a.example/')),
        throwsA(isA<VpnDownException>()),
      );
    }
  });

  test('VPN on but down: the request does not leave', () async {
    NetworkOptions.routes = NetworkRoutes.all(const NetworkTunnel(block: true));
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

  test('the VPN wins over the preferences proxy and follows changes', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => proxy.close(force: true));
    proxy.listen((r) async {
      r.response.write('dal tunnel');
      await r.response.close();
    });
    addTearDown(() => NetworkOptions.current = const NetworkOptions());
    NetworkOptions.current = const NetworkOptions(proxy: '127.0.0.1:1');
    final changes = <NetworkRoutes>[];
    final sub = NetworkOptions.routesChanges.listen(changes.add);
    addTearDown(sub.cancel);
    final tunnel = NetworkTunnel(proxy: '127.0.0.1:${proxy.port}');
    NetworkOptions.routes = NetworkRoutes.all(tunnel);
    NetworkOptions.routes = NetworkRoutes.all(
      NetworkTunnel(proxy: tunnel.proxy),
    );
    expect(changes, [NetworkRoutes.all(tunnel)]);
    final client = NetworkOptions.client();
    addTearDown(client.close);
    final r = await (await client.getUrl(Uri.parse('http://canali.example/')))
        .close();
    expect(await utf8.decodeStream(r), 'dal tunnel');
  });

  test('the most specific rule wins', () {
    const ch = NetworkTunnel(proxy: '127.0.0.1:1');
    const uk = NetworkTunnel(proxy: '127.0.0.1:2');
    const rules = {'c:rsi': 'ch', 'g:svizzera': 'uk', 's:lista': null};
    const some = NetworkRoutes(tunnels: {'ch': ch, 'uk': uk}, rules: rules);
    expect(some.of(['c:rsi', 'g:svizzera', 's:lista']), ch);
    expect(some.of(['c:srf', 'g:svizzera', 's:lista']), uk);
    expect(some.of(['c:rai', 's:lista']), isNull);
    expect(some.of(const []), isNull);
    const all = NetworkRoutes(
      tunnels: {'uk': uk},
      rules: rules,
      everything: 'uk',
    );
    expect(all.of(['c:altro', 's:altra']), uk);
    expect(all.of(['c:rai', 's:lista']), isNull);
    // The rule's VPN no longer exists.
    expect(all.of(['c:rsi']), isNull);
  });

  test('every request follows whoever made it, after a redirect too', () async {
    Future<HttpServer> server(String text, {String? to}) async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => s.close(force: true));
      s.listen((r) async {
        if (to != null && r.uri.path == '/') {
          await r.response.redirect(Uri.parse(to));
          return;
        }
        r.response.write('$text ${r.uri}');
        await r.response.close();
      });
      return s;
    }

    final vpn = await server('vpn', to: 'http://altro.example/fine');
    final normal = await server('normale');
    addTearDown(() => NetworkOptions.current = const NetworkOptions());
    NetworkOptions.current = NetworkOptions(proxy: '127.0.0.1:${normal.port}');
    NetworkOptions.routes = NetworkRoutes(
      tunnels: {'ch': NetworkTunnel(proxy: '127.0.0.1:${vpn.port}')},
      rules: const {'c:rsi': 'ch'},
    );
    final client = NetworkOptions.client();
    addTearDown(client.close);
    Future<String> get() async {
      await Future<void>.delayed(Duration.zero);
      final req = await client.getUrl(Uri.parse('http://canali.example/'));
      return utf8.decodeStream(await req.close());
    }

    expect(
      await Future.wait([
        NetworkOptions.via(['c:rsi', 's:x'], get),
        get(),
        NetworkOptions.via(['c:rai', 's:x'], get),
      ]),
      [
        'vpn http://altro.example/fine',
        'normale http://canali.example/',
        'normale http://canali.example/',
      ],
    );
  });

  test('a channel outside the VPN never reuses the connection of one inside, '
      'even on the same https site', () async {
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(_certificate))
      ..usePrivateKeyBytes(utf8.encode(_key));
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      utf8.encode(_certificate),
    );
    final site = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    addTearDown(() => site.close(force: true));
    final from = <int>[];
    site.listen((r) async {
      from.add(r.connectionInfo!.remotePort);
      r.response.write('ok');
      await r.response.close();
    });
    // The VPN's proxy: it notes which connections came out of it.
    final inside = <int>{};
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(proxy.close);
    proxy.listen((near) {
      Socket? far;
      near.done.ignore();
      final reading = near.listen(null, onError: (Object _) => far?.destroy());
      reading
        ..onDone(() => far?.destroy())
        ..onData((data) async {
          if (far case final far?) return far.add(data);
          reading.pause(); // that was the CONNECT
          final out = far = await Socket.connect('127.0.0.1', site.port);
          inside.add(out.port);
          out.done.ignore();
          near.write('HTTP/1.1 200 OK\r\n\r\n');
          out.listen(
            near.add,
            onDone: near.destroy,
            onError: (Object _) => near.destroy(),
          );
          reading.resume();
        });
    });
    NetworkOptions.routes = NetworkRoutes(
      tunnels: {'ch': NetworkTunnel(proxy: '127.0.0.1:${proxy.port}')},
      rules: const {'c:rsi': 'ch'},
    );
    final client = NetworkOptions.client();
    addTearDown(() => client.close(force: true));
    Future<bool> goesInside(String channel) =>
        NetworkOptions.via([channel, 's:x'], () async {
          // A name, or it would count as a home address.
          final url = Uri.parse('https://localhost.:${site.port}/');
          try {
            await (await (await client.getUrl(url)).close()).drain<void>();
          } on IOException {
            return false; /* a new connection, and that name leads nowhere */
          }
          return inside.contains(from.last);
        });
    expect(await goesInside('c:rsi'), isTrue);
    expect(await goesInside('c:rai'), isFalse);
    expect(await goesInside('c:rsi'), isTrue);
    expect(await goesInside('c:rai'), isFalse);
    // On this computer the direct connections go through a proxy too.
  });

  test('VPN down without blocking: normal network, then VPN again', () {
    NetworkOptions.routes = NetworkRoutes.all(const NetworkTunnel());
    expect(NetworkOptions.tunnel, isNull);
    expect(
      const NetworkOptions().proxyFor(Uri.parse('http://a.example/')),
      isNull,
    );
    NetworkOptions.routes = NetworkRoutes.all(
      const NetworkTunnel(proxy: '127.0.0.1:9'),
    );
    expect(
      const NetworkOptions().proxyFor(Uri.parse('http://a.example/')),
      '127.0.0.1:9',
    );
  });

  test('raw connection (FTP) through the CONNECT of the proxy', () async {
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(proxy.close);
    final asked = Completer<String>();
    proxy.listen((s) {
      s.listen((bytes) {
        final text = utf8.decode(bytes);
        if (!asked.isCompleted) {
          asked.complete(text.split('\r\n').first);
          // The server's first line arrives attached to the response.
          s.write('HTTP/1.1 200 OK\r\n\r\n220 ciao\r\n');
        } else {
          s.write('eco $text');
          s.close();
        }
      });
    });
    NetworkOptions.routes = NetworkRoutes.all(
      NetworkTunnel(proxy: '127.0.0.1:${proxy.port}'),
    );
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

/// Only for the tests: `localhost`, self-signed.
const _certificate = '''
-----BEGIN CERTIFICATE-----
MIIBnzCCAUegAwIBAgIUWwBOeCYCLKb4caZs3v8sPyUoizswCgYIKoZIzj0EAwIw
FDESMBAGA1UEAwwJbG9jYWxob3N0MCAXDTI2MTIzMTE3NTcwNFoYDzIxMjYxMjA3
MTc1NzA0WjAUMRIwEAYDVQQDDAlsb2NhbGhvc3QwWTATBgcqhkjOPQIBBggqhkjO
PQMBBwNCAATo5Op6z2cI+yJDdGM6WjeQ1+TY2SpMO2l8YlJaRZFnOMyxvuYfkwiK
9ITulK+VdqoKdaksOtnZTZGiWPPNJERZo3UwczAdBgNVHQ4EFgQUnEkJOEw2xx8j
ryhq/wws6BqZhf0wHwYDVR0jBBgwFoAUnEkJOEw2xx8jryhq/wws6BqZhf0wDwYD
VR0TAQH/BAUwAwEB/zAgBgNVHREEGTAXgglsb2NhbGhvc3SCCmxvY2FsaG9zdC4w
CgYIKoZIzj0EAwIDRgAwQwIfS/tTmfYogTFC050s+R8O/s+hXFDOp0wXWduOoSe8
xQIge1foy/zE+dlqjxzyS2ZaV7NX3RPnI/t6xuN1+XIxUYc=
-----END CERTIFICATE-----''';
const _key = '''
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgj21WJbpWrJsE/kLZ
gU1yscNdJhLgtNF/iYvXGKFYMwGhRANCAATo5Op6z2cI+yJDdGM6WjeQ1+TY2SpM
O2l8YlJaRZFnOMyxvuYfkwiK9ITulK+VdqoKdaksOtnZTZGiWPPNJERZ
-----END PRIVATE KEY-----''';
