// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/logo_cache.dart';

void main() {
  test('logos: a single request, old copy without network, limit', () async {
    final dir = await Directory.systemTemp.createTemp('loghi');
    addTearDown(() => dir.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var hits = 0;
    server.listen((r) async {
      hits++;
      if (r.uri.path == '/no') {
        r.response.statusCode = 404;
      } else {
        r.response.add(List.filled(1000, 7));
      }
      await r.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final cache = LogoCache(dir);
    addTearDown(cache.close);
    await Future.wait([cache.load('$base/a'), cache.load('$base/a')]);
    expect(await cache.load('$base/a'), hasLength(1000));
    expect(hits, 1);
    // What does not exist is requested only once.
    await expectLater(cache.load('$base/no'), throwsA(isA<HttpException>()));
    await expectLater(cache.load('$base/no'), throwsA(isA<HttpException>()));
    expect(hits, 2);
    // More than six together: they all arrive.
    await Future.wait([for (var i = 0; i < 20; i++) cache.load('$base/$i')]);
    expect(hits, 22);

    await server.close(force: true);
    final old = LogoCache(dir, freshFor: Duration.zero, maxTotal: 5000);
    addTearDown(old.close);
    expect(await old.load('$base/a'), hasLength(1000));
    await old.trim();
    expect(dir.listSync(), hasLength(5));
  });

  test('a site that hangs at times still gives the other logos', () async {
    final dir = await Directory.systemTemp.createTemp('loghi');
    addTearDown(() => dir.delete(recursive: true));
    // Bare connections, to see when the app gives them up.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final open = <Socket>{};
    server.listen((s) {
      open.add(s);
      s.done.ignore();
      s.listen(
        (data) {
          final path = String.fromCharCodes(data).split(' ')[1];
          if (path.startsWith('/slow')) return;
          s.write('HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\n');
          // Begun and never finished.
          s.write(path.startsWith('/half') ? 'a' : 'abc');
        },
        onDone: () => open.remove(s..destroy()),
        onError: (Object _) {},
      );
    });
    final cache = LogoCache(dir, patience: const Duration(milliseconds: 500));
    addTearDown(cache.close);
    final base = 'http://127.0.0.1:${server.port}';
    await Future.wait([
      for (var i = 0; i < 6; i++)
        for (final how in ['slow', 'half'])
          expectLater(cache.load('$base/$how$i'), throwsA(anything)),
    ]);
    expect(await cache.load('$base/good'), 'abc'.codeUnits);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(open, hasLength(1), reason: 'only the good one is kept');
  });
}
