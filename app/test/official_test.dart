// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/drm_engine.dart';
import 'package:palinsestra/src/hybrid_engine.dart';
import 'package:palinsestra/src/pip.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/drm_surface.dart';
import 'package:palinsestra/src/ui/official_pane.dart';
import 'package:storage_core/storage_core.dart';

import 'helpers.dart';

ChannelNode _node(String url) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 's',
          name: 'Prova',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,Prova\n$url\n'),
      ),
    ])
    .allChannels
    .first;

const _tube = 'https://youtu.be/M7lc1UVf-VE';

class _Host extends DrmHost {
  DrmPlace where = DrmPlace.browser;
  bool broken = false;
  final opened = <Uri>[];
  final commands = <Map<String, Object?>>[];
  WebSocket? page;

  @override
  void listen(void Function() failed) {}

  @override
  Future<DrmPlace> place() async => where;

  @override
  Future<List<int>> asset(String name) async => utf8.encode(name);

  @override
  Future<void> openBrowser(Uri address) async {
    if (broken) throw StateError('niente browser');
    opened.add(address);
    if (address.host != '127.0.0.1') return;
    page = await WebSocket.connect(
      '${address.resolve('official-ws')}'.replaceFirst('http', 'ws'),
      headers: {'Origin': address.origin},
    );
    page!.listen((m) => commands.add(jsonDecode('$m') as Map<String, Object?>));
  }

  void say(String ev, [Map<String, Object?> data = const {}]) => page!.add(
    jsonEncode({
      'ev': ev,
      'id': commands.lastWhere((c) => c['cmd'] == 'open')['id'],
      ...data,
    }),
  );
}

class _Wltv implements PluginResolver {
  @override
  bool handles(String url) => isWltvUrl(url);

  @override
  Future<ResolvedStream> resolve(String url) async => const ResolvedStream(
    url: 'plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE',
  );
}

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 200 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

void main() {
  late _Host host;
  late FakeEngine clear;
  late DrmEngine official;
  late PlaybackController playback;
  var asked = 0;

  setUp(() {
    host = _Host();
    clear = FakeEngine();
    official = DrmEngine(host: host);
    asked = 0;
    playback = PlaybackController(
      HybridEngine(clear, official),
      pluginResolver: _Wltv(),
    )..askOfficial = (_) async => ++asked > 0;
    addTearDown(() async {
      playback.dispose();
      await official.dispose();
    });
  });

  test('from the link to the official player, with pause and volume', () async {
    await playback.play(_node(_tube));
    expect(asked, 1);
    expect(clear.opened, isEmpty);
    expect(playback.official!.service, OfficialService.youtube);
    await _until(() => host.commands.isNotEmpty);
    expect(host.opened.single.path, endsWith('/official'));
    expect(host.commands.single, containsPair('video', 'M7lc1UVf-VE'));
    expect(playback.state, PlaybackState.opening);
    host.say('ready');
    await _until(() => playback.state == PlaybackState.playing);
    await playback.setPaused(true);
    await playback.setVolume(30);
    await _until(() => host.commands.length == 3);
    expect(host.commands[1], {'cmd': 'pause', 'value': true});
    expect(host.commands[2], {'cmd': 'volume', 'value': 30.0});

    // Off the air: it says so, without retrying by itself.
    host.say('failed', {'why': 'embedding'});
    await _until(() => playback.state == PlaybackState.failed);
    expect(playback.message, contains('aprilo lì'));
    expect(playback.retryAt, isNull);

    // Back to a normal channel.
    await playback.play(_node('http://s/1.ts'));
    expect(playback.official, isNull);
    expect(clear.opened, ['http://s/1.ts']);
  });

  test('from WorldLiveTV too, which finds out by opening it', () async {
    await playback.play(_node('plugin://plugin.video.wltvhelper/?play/yt/x'));
    expect(playback.official!.id, 'M7lc1UVf-VE');
    expect(playback.resolvedUrl, 'https://www.youtube.com/watch?v=M7lc1UVf-VE');
  });

  group('channel of a server', () {
    late HttpServer server;
    late String url;
    var status = 0;
    Map<String, Object?> answer = const {};
    final requests = <String>[];
    var gate = Future<void>.value();
    setUp(() async {
      requests.clear();
      // The one of the widget tests never goes on the network.
      final fake = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = fake);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        requests.add('${req.uri}');
        await gate;
        req.response.statusCode = status;
        req.response.write(jsonEncode(answer));
        await req.response.close();
      });
      url =
          'http://127.0.0.1:${server.port}/stream/0123456789abcdef0123?token=a';
    });

    test('that leads to YouTube opens with the official player', () async {
      status = 502;
      answer = {
        'error': 'stream',
        'message': 'su YouTube',
        'official': {'service': 'YouTube', 'url': _tube},
      };
      await playback.play(_node(url));
      expect(playback.official, isNull);
      // libmpv often gives several errors for the same address.
      clear
        ..fail()
        ..fail();
      await _until(() => playback.official != null);
      expect(playback.official!.id, 'M7lc1UVf-VE');
      expect(asked, 1);
      expect(requests, ['/stream/0123456789abcdef0123?token=a']);
      await _until(() => host.commands.isNotEmpty);
    });

    test('otherwise it gives the server\'s reason', () async {
      status = 502;
      answer = {'error': 'stream', 'message': 'Protetto', 'protected': true};
      await playback.play(_node(url));
      clear.fail();
      await _until(() => playback.state == PlaybackState.failed);
      expect(playback.message, 'Protetto');
      expect(playback.retryAt, isNull);

      answer = {'error': 'stream', 'message': 'Sorgente spenta'};
      await playback.play(_node(url));
      clear.fail();
      await _until(() => playback.state == PlaybackState.failed);
      expect(playback.message, startsWith('Sorgente spenta. Nuovo'));
      expect(playback.retryAt, isNotNull);
    });

    test('another channel opened meanwhile stays', () async {
      status = 502;
      answer = {
        'official': {'url': _tube},
      };
      final late = Completer<void>();
      gate = late.future;
      await playback.play(_node(url));
      clear.fail();
      await _until(() => requests.isNotEmpty);
      await playback.play(_node('http://s/1.ts'));
      late.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(playback.official, isNull);
      expect(playback.state, PlaybackState.opening);
    });
  });

  test('whoever says no does not open it', () async {
    playback.askOfficial = (_) async => false;
    await playback.play(_node(_tube));
    expect(playback.state, PlaybackState.failed);
    expect(host.opened, isEmpty);
    // Tiles and detached windows do not ask: it cannot be watched there.
    playback.askOfficial = null;
    await playback.play(_node(_tube));
    expect(playback.message, contains('lettore principale'));
  });

  test('a VPN that lets nothing out is still respected', () async {
    NetworkOptions.routes = NetworkRoutes.all(const NetworkTunnel(block: true));
    addTearDown(() => NetworkOptions.routes = const NetworkRoutes());
    await playback.play(_node(_tube));
    expect(playback.state, PlaybackState.failed);
    expect(playback.message, contains('VPN'));
    expect(host.opened, isEmpty);
  });

  test('on the TV and for the pages: official app or site', () async {
    official.preferOutside = () => true;
    await playback.play(_node('https://www.twitch.tv/bobross'));
    expect(host.opened, [Uri.parse('https://www.twitch.tv/bobross')]);
    expect(official.place.value, DrmPlace.outside);
    await _until(() => playback.state == PlaybackState.playing);
    official.preferOutside = null;
    await playback.play(_node('https://www.youtube.com/@Qualcuno/live'));
    expect('${host.opened.last}', 'https://www.youtube.com/@Qualcuno/live');

    // Neither app nor browser: the embedded player remains.
    official.preferOutside = () => true;
    host
      ..broken = true
      ..where = DrmPlace.embedded;
    await playback.play(_node(_tube));
    expect(official.place.value, DrmPlace.embedded);
    expect(official.onTop.value, isTrue);
  });

  test('no tiles', () {
    expect(PipSession.unfit(_node(_tube)), contains('YouTube'));
    expect(PipSession.unfit(_node('http://s/1.ts')), isNull);
  });

  test('the consent stays saved', () {
    final settings = AppSettings.fromJson({
      'officialPlayers': ['twitch'],
    });
    expect(settings.acceptsOfficial(OfficialService.twitch), isTrue);
    expect(settings.acceptsOfficial(OfficialService.youtube), isFalse);
  });

  testWidgets('controls above and not in front, and only the ones needed', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await playback.play(_node(_tube));
      await _until(() => host.commands.isNotEmpty);
    });
    Widget page() => MaterialApp(
      home: Material(
        child: OfficialPane(
          playback: playback,
          video: (_) => DrmSurface(engine: official),
          fullscreen: false,
          onToggleFullscreen: () {},
        ),
      ),
    );
    await tester.pumpWidget(page());
    expect(find.textContaining('Si guarda nel browser'), findsOneWidget);
    expect(
      tester.getRect(find.byType(DrmSurface)).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const Key('official-pause'))).bottom,
      ),
    );
    expect(find.byKey(const Key('player-record')), findsNothing);
    await tester.tap(find.byKey(const Key('official-open')));
    await tester.pump();
    expect('${host.opened.last}', contains('youtube.com/watch'));

    // As narrow as a phone: they all fit.
    tester.view.physicalSize = const Size(360, 356);
    await tester.pumpWidget(page());
    expect(tester.takeException(), isNull);
  });

  testWidgets('another page over the player: no second copy of the video', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(child: DrmSurface(engine: official)),
      ),
    );
    host.where = DrmPlace.embedded;
    const protected =
        '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
        '#KODIPROP:inputstream.adaptive.license_key=https://lic.example/w\n'
        'https://cdn.example/x.mpd';
    for (final url in [_tube, protected]) {
      await tester.runAsync(() async {
        await playback.play(_node(url));
        await _until(() => official.place.value == DrmPlace.embedded);
      });
      await tester.pump();
      const text = 'Questo canale continua dietro questa pagina';
      expect(find.text(text), findsNothing);
      // The guide, with the channel in a small frame.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => Material(
              child: Center(
                child: SizedBox(
                  width: 320,
                  height: 180,
                  child: DrmSurface(engine: official),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(text), findsOneWidget);
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(text), findsNothing);
    }
  });

  testWidgets('the first time it says whose player it is', (tester) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await confirmOfficial(
              context,
              OfficialService.youtube,
            ),
            child: const Text('via'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('via'));
    await tester.pumpAndSettle();
    expect(find.textContaining('youtube.com/t/terms'), findsOneWidget);
    await tester.tap(find.byKey(const Key('official-accept')));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });
}
