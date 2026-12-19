// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

import 'import_test.dart' show src;

void main() {
  late HttpServer server;
  late String base;
  var openStreams = 0;
  final userAgents = <String?>[];

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      userAgents.add(req.headers.value(HttpHeaders.userAgentHeader));
      final res = req.response;
      switch (req.uri.path) {
        case '/live.ts':
          // Stream che non finisce mai: il controllo deve chiuderlo.
          openStreams++;
          res
            ..bufferOutput = false
            ..headers.contentType = ContentType('video', 'mp2t');
          final timer = Timer.periodic(
            const Duration(milliseconds: 20),
            (_) => res.add(List.filled(188, 0x47)),
          );
          await res.done.catchError((_) {});
          timer.cancel();
          openStreams--;
          return;
        case '/master.m3u8':
          res.write('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nvar.m3u8\n');
        case '/var.m3u8':
          res.write('#EXTM3U\n#EXTINF:6,\nseg1.ts\n');
        case '/lower.m3u8':
          res.write('#extm3u\n#extinf:6,\nseg1.ts\n');
        case '/empty.m3u8':
          res.write('#EXTM3U\n#EXT-X-TARGETDURATION:6\n');
        case '/html':
          res.headers.contentType = ContentType.html;
          res.write('<!DOCTYPE html><p>login</p>');
        case '/denied':
          res.statusCode = 403;
        case '/gone':
          res.statusCode = 404;
        case '/broken':
          res.statusCode = 503;
        case '/hang':
          await Future<void>.delayed(const Duration(seconds: 2));
      }
      await res.close();
    });
  });

  tearDownAll(() => server.close(force: true));

  group('controllo di uno stream', () {
    late StreamProbe probe;
    setUp(
      () => probe = StreamProbe(timeout: const Duration(milliseconds: 600)),
    );
    tearDown(() => probe.close());

    Future<HealthStatus> status(String path) async =>
        (await probe.probe('$base$path')).status;

    test('stream live: legge l\'inizio e chiude la connessione', () async {
      final r = await probe.probe('$base/live.ts', userAgent: 'Prova/1');
      expect(r.status, HealthStatus.ok);
      expect(r.httpCode, 200);
      expect(userAgents.last, 'Prova/1');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(openStreams, 0);
    });

    test('HLS: master → variante con segmenti; playlist vuota', () async {
      final r = await probe.probe('$base/master.m3u8');
      expect((r.status, r.hls), (HealthStatus.ok, true));
      expect(await status('/empty.m3u8'), HealthStatus.emptyPlaylist);
      // Etichette senza maiuscole: valgono lo stesso.
      expect(await status('/lower.m3u8'), HealthStatus.ok);
    });

    test('codici HTTP, pagine web, tempo scaduto', () async {
      expect(await status('/denied'), HealthStatus.denied);
      expect(await status('/gone'), HealthStatus.notFound);
      expect(await status('/broken'), HealthStatus.serverError);
      expect(await status('/html'), HealthStatus.notStream);
      expect(await status('/hang'), HealthStatus.timeout);
    });

    test('irraggiungibile, protocolli non verificabili, plugin', () async {
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      expect(
        (await probe.probe('http://127.0.0.1:$port/x')).status,
        HealthStatus.unreachable,
      );
      expect(
        (await probe.probe('rtmp://host/live')).status,
        HealthStatus.unchecked,
      );
      expect(
        (await probe.probe('plugin://plugin.video.wltvhelper/?x=1')).status,
        HealthStatus.needsResolver,
      );
    });
  });

  group('controllo di una playlist', () {
    final lib = LibraryBuilder(const LibraryRules()).build([
      src('a', [
        ('A', null, null, 'http://h/1'),
        ('B', null, null, 'http://h/2'),
        ('B', null, null, 'http://h/1'),
        ('C', null, null, 'http://h/3'),
      ]),
    ]);
    final variants = [for (final c in lib.allChannels) ...c.variants]
      ..sort((a, b) => a.order.compareTo(b.order));

    test(
      'una connessione alla volta, URL uguali controllati una volta',
      () async {
        var running = 0, maxRunning = 0, calls = 0;
        final checker = StreamHealthChecker(
          pause: Duration.zero,
          probe: (v) async {
            calls++;
            maxRunning = ++running > maxRunning ? running : maxRunning;
            await Future<void>.delayed(const Duration(milliseconds: 10));
            running--;
            return const ProbeResult(HealthStatus.ok);
          },
        );
        final events = await checker.run(variants).toList();
        expect(events.map((e) => e.done), [1, 2, 3, 4]);
        expect(events.last.total, 4);
        expect(calls, 3);
        expect(maxRunning, 1);
      },
    );

    test('si ferma a richiesta', () async {
      late StreamHealthChecker checker;
      checker = StreamHealthChecker(
        pause: Duration.zero,
        probe: (v) async {
          checker.cancel();
          return const ProbeResult(HealthStatus.ok);
        },
      );
      expect(await checker.run(variants).length, 1);
    });
  });

  test('archivio: esiti e problemi di fila', () {
    final store = LibraryStore.inMemory();
    const k = VariantKey('a', 'A');
    store.saveHealth({k: const ProbeResult(HealthStatus.notFound)});
    store.saveHealth({k: const ProbeResult(HealthStatus.timeout)});
    store.saveHealth({k: const ProbeResult(HealthStatus.unchecked)});
    expect(store.health('a')[k]!.fails, 2);
    store.saveHealth({
      k: const ProbeResult(
        HealthStatus.slow,
        latency: Duration(seconds: 4),
        httpCode: 200,
      ),
    }, at: DateTime(2026, 12, 19));
    final h = store.health('a')[k]!;
    expect(
      (h.fails, h.result.status, h.result.latency, h.result.httpCode),
      (0, HealthStatus.slow, const Duration(seconds: 4), 200),
    );
    expect(h.checkedAt, DateTime(2026, 12, 19));
    store.removeSource('a');
    expect(store.health('a'), isEmpty);
    store.close();
  });
}
