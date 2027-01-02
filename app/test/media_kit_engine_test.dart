// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The real engine against a small server that misbehaves. It plays a tone made
// here; without libmpv on this computer the tests are skipped.
import 'dart:async';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:media_kit/media_kit.dart';
import 'package:palinsestra/src/media_kit_engine.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:storage_core/storage_core.dart'
    show NetworkOptions, NetworkRoutes, NetworkTunnel;

/// There is no video surface here: whoever asks for one is told so at once.
class _Messenger extends BinaryMessenger {
  _Messenger(this.real);
  final BinaryMessenger real;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel != 'com.alexmercerind/media_kit_video') {
      return real.send(channel, message);
    }
    final call = const StandardMethodCodec().decodeMethodCall(message);
    return Future.value(
      call.method.endsWith('Create')
          ? null
          : const StandardMethodCodec().encodeSuccessEnvelope(null),
    );
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      real.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {}
}

/// Not the binding of the tests: the engine lives in real time.
class _Binding extends WidgetsFlutterBinding {
  static _Binding? _one;
  static void ensure() => _one ??= _Binding();

  @override
  BinaryMessenger createBinaryMessenger() =>
      _Messenger(super.createBinaryMessenger());
}

ChannelNode _channel(String url, [String name = 'X']) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 's',
          name: 'S',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,$name\n$url\n'),
      ),
    ])
    .allChannels
    .first;

const _rate = 8000;

/// A WAV of [seconds]: one byte per sample.
Uint8List _sound(int seconds) {
  final size = _rate * seconds;
  final head = ByteData(44);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      head.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  head.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVEfmt ');
  head
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _rate, Endian.little)
    ..setUint32(28, _rate, Endian.little)
    ..setUint16(32, 1, Endian.little)
    ..setUint16(34, 8, Endian.little);
  text(36, 'data');
  head.setUint32(40, size, Endian.little);
  return Uint8List(44 + size)
    ..setAll(0, head.buffer.asUint8List())
    ..fillRange(44, 44 + size, 128);
}

String? _missing() {
  if (!Platform.isLinux) return 'only where libmpv is a system library';
  for (final name in const ['libmpv.so.2', 'libmpv.so']) {
    try {
      DynamicLibrary.open(name);
      return null;
    } on ArgumentError {
      continue;
    }
  }
  return 'libmpv is not installed';
}

void main() {
  late MediaKitEngine engine;
  late HttpServer server;
  late Future<void> Function(HttpRequest) handler;
  String base() => 'http://127.0.0.1:${server.port}';
  NativePlayer native() => engine.player.platform! as NativePlayer;
  Future<double?> position() async =>
      double.tryParse(await native().getProperty('time-pos'));

  /// Serves [bytes] up to [until], then the line drops.
  Future<void> serve(HttpRequest r, Uint8List bytes, {int? until}) async {
    final range = RegExp(r'bytes=(\d+)-')
        .firstMatch(r.headers.value('range') ?? '');
    final from = range == null ? 0 : int.parse(range[1]!);
    final end = until ?? bytes.length;
    final socket = await r.response.detachSocket(writeHeaders: false);
    socket.done.ignore();
    socket.write(
      'HTTP/1.1 ${range == null ? '200 OK' : '206 Partial Content'}\r\n'
      'Content-Type: audio/wav\r\nAccept-Ranges: bytes\r\n'
      '${range == null ? '' : 'Content-Range: bytes $from-${bytes.length - 1}/${bytes.length}\r\n'}'
      'Content-Length: ${bytes.length - from}\r\nConnection: close\r\n\r\n',
    );
    if (from < end) socket.add(bytes.sublist(from, end));
    await socket.flush();
    await socket.close();
  }

  Future<void> until(FutureOr<bool> Function() ok, {int seconds = 15}) async {
    final t = Stopwatch()..start();
    while (!await ok()) {
      if (t.elapsed.inSeconds >= seconds) fail('too long');
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  setUp(() async {
    _Binding.ensure();
    HttpOverrides.global = null;
    MediaKit.ensureInitialized();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => unawaited(handler(r).catchError((_) {})));
    engine = MediaKitEngine();
    // The video controller waits for a frame.
    Timer.periodic(const Duration(milliseconds: 20), (t) {
      WidgetsBinding.instance.scheduleWarmUpFrame();
      if (t.tick > 20) t.cancel();
    });
    await engine.controller.platform.future.then((_) {}, onError: (_) {});
    await native().setProperty('vo', 'null');
    await native().setProperty('ao', 'null');
  });
  tearDown(() async {
    NetworkOptions.routes = const NetworkRoutes();
    await engine.dispose();
    await server.close(force: true);
  });

  final skip = _missing();

  test('the wait of the settings is the one of the player', () async {
    handler = (r) => r.response.close();
    await engine.open('${base()}/x.wav');
    expect(
      double.parse(await native().getProperty('network-timeout')),
      NetworkOptions.defaultTimeout.inSeconds,
    );
  }, skip: skip);

  test('the same address opened again: not ready with the old file', () async {
    var requests = 0, served = false;
    handler = (r) async {
      if (++requests > 1) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        served = true;
      }
      await serve(r, _sound(2));
    };
    final url = '${base()}/x.wav', ready = Completer<bool>();
    late final StreamSubscription<void> end;
    end = engine.ended.listen((_) {
      unawaited(end.cancel());
      engine.buffering.listen((on) {
        if (!on && !ready.isCompleted) ready.complete(served);
      });
      unawaited(engine.open(url));
    });
    await engine.open(url);
    expect(await ready.future, isTrue, reason: 'that was the old one');
  }, skip: skip);

  test('film cut half way: resumes there; from its end it goes back', () async {
    final film = _sound(120);
    var back = false;
    handler = (r) async {
      if (!back) return serve(r, film, until: _rate * 40);
      await serve(r, film);
    };
    engine.ended.listen((_) => back = true);
    final p = PlaybackController(engine);
    addTearDown(p.dispose);
    await p.play(_channel('${base()}/film.mp3'));
    await until(() => p.state == PlaybackState.playing);
    await p.seekTo(const Duration(seconds: 38));
    await until(() => back && p.state == PlaybackState.opening);
    await until(() => p.state == PlaybackState.playing);
    await until(() async => (await position() ?? 0) > 35);

    await p.seekTo(const Duration(seconds: 119));
    await until(() => p.ended);
    await p.seekBy(const Duration(seconds: -10));
    expect(p.ended, isFalse);
    await until(() async => (await position() ?? 120) < 112);
    final from = (await position())!;
    expect(from, greaterThan(107));
    await until(() async => (await position())! > from + 0.3);
  }, skip: skip);

  test('data saving changed on a channel with a VPN: nothing goes out, and '
      'nothing at all in pause', () async {
    // The tunnel: a proxy that answers by itself. The site does not exist.
    final asked = <String>[];
    handler = (r) async {
      final name = r.uri.pathSegments.last;
      asked.add(name);
      if (name != 'main.m3u8') return Completer<void>().future;
      r.response
        ..headers.contentType = ContentType('application', 'x-mpegurl')
        ..write(
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1920x1080\nhi.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360\nlo.m3u8\n',
        );
      await r.response.close();
    };
    NetworkOptions.routes = NetworkRoutes(
      tunnels: {
        'vpn': NetworkTunnel(proxy: '127.0.0.1:${server.port}', block: true),
      },
      rules: const {'mine': 'vpn'},
    );
    await engine.setQualityLimit(0);
    await NetworkOptions.via(const [
      'mine',
    ], () => engine.open('http://192.0.2.1/live/main.m3u8'));
    await until(() => asked.contains('lo.m3u8'));
    asked.clear();
    await engine.setPaused(true);
    await engine.setQualityLimit(480);
    expect(asked, isEmpty);
    await engine.setPaused(false);
    await engine.setQualityLimit(1080);
    expect(asked, contains('main.m3u8'));
    await until(() => asked.contains('hi.m3u8'));
  }, skip: skip);

  test(
    'a channel the VPN blocks, passed over quickly, leaves no error',
    () async {
      handler = (r) => serve(r, _sound(60));
      final errors = <String>[], ready = <bool>[];
      engine.errors.listen(errors.add);
      engine.buffering.where((on) => !on).listen(ready.add);
      await engine.open('${base()}/first.wav');
      await until(() => ready.isNotEmpty);
      NetworkOptions.routes = const NetworkRoutes(
        tunnels: {'vpn': NetworkTunnel(block: true)}, // it is down
        rules: {'closed': 'vpn'},
      );
      unawaited(
        NetworkOptions.via(const [
          'closed',
        ], () => engine.open('http://192.0.2.1/x.ts')),
      );
      ready.clear();
      await engine.open('${base()}/second.wav');
      await until(() => ready.isNotEmpty);
      expect(errors, isEmpty);
    },
    skip: skip,
  );
}
