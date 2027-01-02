// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/detached.dart';
import 'package:palinsestra/src/drm_engine.dart';
import 'package:palinsestra/src/engine_slot.dart';
import 'package:palinsestra/src/hybrid_engine.dart';
import 'package:palinsestra/src/pip.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/tracks.dart';
import 'package:palinsestra/src/ui/drm_surface.dart';
import 'package:stream_core/stream_core.dart' show DrmSession;

import 'helpers.dart';

const _protected =
    '#EXTM3U\n#EXTINF:-1 tvg-id="r",Rai 1\n'
    '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
    '#KODIPROP:inputstream.adaptive.license_key=https://lic.example/w\n'
    'https://cdn.example/x.mpd\n';

ChannelNode _node(String m3u) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 's',
          name: 'Prova',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString(m3u),
      ),
    ])
    .allChannels
    .first;

/// Fake system: the "browser" is a WebSocket that answers like the page.
class _Host extends DrmHost {
  _Host(this.where);

  final DrmPlace where;

  /// The stream made for Apple's system (a Mac that can show it inside).
  DrmSession? forApple;

  @override
  bool get apple => forApple != null;

  @override
  Future<DrmSession?> appleStream(String url, String title) async => forApple;

  /// The system's web view: it opens the page by itself.
  Future<void> view(Uri address) => _connect(address);

  /// There is a browser that acts as a window.
  bool window = false;
  final windows = <Uri>[];
  int closed = 0;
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
  Future<bool> openWindow(Uri address) async {
    if (!window) return false;
    windows.add(address);
    await _connect(address);
    return true;
  }

  @override
  Future<void> closeWindow() async {
    if (!window) return;
    closed++;
    await page?.close();
  }

  @override
  Future<void> openBrowser(Uri address) {
    opened.add(address);
    return _connect(address);
  }

  Future<void> _connect(Uri address) async {
    page = await WebSocket.connect(
      '${address.replace(scheme: 'ws', query: '')}'.replaceFirst('?', 'ws'),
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

/// The WorldLiveTV component, which only knows Widevine.
class _Widevine implements PluginResolver {
  @override
  bool handles(String url) => true;

  @override
  Future<ResolvedStream> resolve(String url) async => const ResolvedStream(
    url: 'https://cdn.example/x.mpd',
    manifest: 'dash',
    drm: DrmInfo([
      DrmConfig(DrmSystem.widevine, licenseUrl: 'https://lic.example/w'),
    ], manifest: 'dash'),
  );
}

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 200 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

void main() {
  late FakeEngine clear;
  late DrmEngine drm;
  late PlaybackController p;

  void start(_Host host, [PluginResolver? resolver]) {
    clear = FakeEngine();
    drm = DrmEngine(host: host);
    p = PlaybackController(HybridEngine(clear, drm), pluginResolver: resolver);
    final (engine, player) = (drm, p);
    addTearDown(() async {
      player.dispose();
      await engine.dispose();
      await host.page?.close();
    });
  }

  test(
    'protected channel: other engine, controls and return to clear',
    () async {
      final host = _Host(DrmPlace.browser);
      start(host);
      await p.setVolume(40);
      await p.play(_node(_protected));
      await _until(() => host.commands.isNotEmpty);
      expect(clear.opened, isEmpty);
      expect(host.opened.single.query, 'browser');
      final open = host.commands.first;
      expect(open['url'], 'https://cdn.example/x.mpd');
      expect(open['systems'], ['com.widevine.alpha']);
      expect(open['volume'], 40);
      expect(p.state, PlaybackState.opening);

      host.say('playing');
      await _until(() => p.state == PlaybackState.playing);
      host
        ..say('status', {
          'position': 50.5,
          'start': 0,
          'end': 60,
          'live': true,
          'width': 1280,
          'height': 720,
          'system': 'com.widevine.alpha',
        })
        ..say('tracks', {
          'audio': [
            {'id': 'it', 'language': 'it', 'on': true},
          ],
        });
      await _until(() => drm.address != null);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((await p.engine.timeline())!.behind.inMilliseconds, 9500);
      expect(
        (await p.engine.stats()).describe(),
        contains(('Protezione', 'Widevine')),
      );
      expect((await p.engine.tracks()).single.kind, TrackKind.audio);
      expect(await p.engine.screenshot(), isNull);

      await p.setPaused(true);
      await _until(() => host.commands.last['cmd'] == 'pause');
      // Another protected channel uses the same page.
      await p.play(_node(_protected.replaceAll('x.mpd', 'y.mpd')));
      await _until(() => host.commands.last['url'] != null);
      expect(host.commands.last['url'], endsWith('y.mpd'));
      expect(host.opened, hasLength(1));

      await p.play(_node('#EXTM3U\n#EXTINF:-1,Due\nhttp://s/due\n'));
      expect(clear.opened, ['http://s/due']);
      expect(drm.place.value, isNull);
      await _until(() => host.commands.last['cmd'] == 'stop');
    },
  );

  test('licence denied: it says why and does not retry', () async {
    final host = _Host(DrmPlace.browser);
    start(host);
    await p.play(_node(_protected));
    await _until(() => host.commands.isNotEmpty);
    host.say('error', {'code': 6007, 'status': 403});
    await _until(() => p.state == PlaybackState.failed);
    expect(p.message, startsWith('Licenza negata'));
    expect(p.retryAt, isNull);
  });

  test('page closed: it says so, and you can retry', () async {
    final host = _Host(DrmPlace.browser);
    start(host);
    await p.play(_node(_protected));
    await _until(() => host.commands.isNotEmpty);
    await host.page!.close();
    await _until(() => p.state == PlaybackState.failed);
    expect(p.message, contains('è stata chiusa'));
    await p.retryNow();
    await _until(() => host.opened.length == 2);
  });

  test('window of its own: no browser, it closes on channel change', () async {
    final host = _Host(DrmPlace.browser)..window = true;
    start(host);
    await p.play(_node(_protected));
    await _until(() => host.commands.isNotEmpty);
    expect((host.windows.length, host.opened.length), (1, 0));
    expect(drm.inWindow.value, isTrue);
    host.say('playing');
    await _until(() => p.state == PlaybackState.playing);
    await p.play(_node('#EXTM3U\n#EXTINF:-1,Due\nhttp://s/due\n'));
    await _until(() => host.closed == 1);
    expect(clear.opened, ['http://s/due']);
  });

  test('window without the DRM module: it switches to the browser', () async {
    final host = _Host(DrmPlace.browser)..window = true;
    start(host);
    await p.play(_node(_protected));
    await _until(() => host.commands.isNotEmpty);
    host.say('error', {'code': 6001});
    await _until(() => host.opened.length == 1);
    expect(p.state, isNot(PlaybackState.failed));
    expect(drm.inWindow.value, isFalse);
  });

  group('Mac, with the protection of its system', () {
    const la7 =
        '#EXTM3U\n#EXTINF:-1,La7\n'
        'plugin://plugin.video.wltvhelper/?play/la7/La7\n';
    const own = DrmSession(
      url: 'https://cdn.example/x.m3u8',
      drm: DrmInfo([
        DrmConfig(DrmSystem.fairplay, licenseUrl: 'https://lic.example/f'),
      ], manifest: 'hls'),
    );
    late _Host host;

    Future<void> open() async {
      host = _Host(DrmPlace.browser)
        ..window = true
        ..forApple = own;
      start(host, _Widevine());
      await p.play(_node(la7));
      await _until(() => drm.place.value == DrmPlace.embedded);
      await host.view(drm.address!);
      await _until(() => host.commands.isNotEmpty);
    }

    test('inside the window, with the controls above', () async {
      await open();
      expect(host.commands.single['url'], own.url);
      expect(host.commands.single['systems'], ['com.apple.fps']);
      host.say('playing');
      await _until(() => p.state == PlaybackState.playing);
      expect([...host.windows, ...host.opened], isEmpty);
      expect(drm.onTop.value, isFalse);
      await p.setVolume(30);
      await _until(() => host.commands.last['cmd'] == 'volume');
      // Seen, then broken: it retries the same way, no window appears.
      host.say('error', {'code': 6007, 'status': 401});
      await _until(() => p.retryAt != null);
      expect(host.windows, isEmpty);
    });

    test('from a server, which refuses it: opened with its link', () async {
      const url = 'http://192.0.2.1:8750/stream/0123456789abcdef0123?token=t';
      for (final mark in ['', ' x-palinsestra-drm="yes"']) {
        host = _Host(DrmPlace.browser)
          ..window = true
          ..forApple = own;
        start(host, _Widevine());
        final asked = <String>[];
        p
          ..ownLink = ((v) => 'plugin://plugin.video.wltvhelper/play/la7/La7')
          ..askServer = (url) async {
            asked.add(url);
            return const ServerRefusal(message: 'DRM', protected: true);
          };
        await p.play(_node('#EXTM3U\n#EXTINF:-1$mark,La7\n$url\n'));
        if (mark.isEmpty) clear.fail();
        await _until(() => drm.place.value == DrmPlace.embedded);
        // Already known to be protected: the server is not even asked.
        expect(asked, mark.isEmpty ? [url] : isEmpty);
        await host.view(drm.address!);
        await _until(() => host.commands.isNotEmpty);
        expect(host.commands.single['url'], own.url);
        host.say('error', {'code': 3016});
        await _until(() => host.windows.length == 1);
        await _until(() => host.commands.last['cmd'] == 'open');
        expect(host.commands.last['systems'], ['com.widevine.alpha']);
      }
    });

    test(
      'coming from the browser window: it closes, and gets nothing',
      () async {
        host = _Host(DrmPlace.browser)
          ..window = true
          ..forApple = own;
        start(host, _Widevine());
        await p.play(_node(_protected));
        await _until(() => host.commands.isNotEmpty);
        host.say('playing');
        await _until(() => p.state == PlaybackState.playing);
        await p.play(_node(la7));
        await _until(() => host.closed == 1);
        expect(drm.place.value, DrmPlace.embedded);
        await host.view(drm.address!);
        await _until(() => host.commands.length == 2);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        // Once only, to the page inside the app.
        expect(host.commands.last['systems'], ['com.apple.fps']);
        expect(host.commands, hasLength(2));
        expect(p.state, PlaybackState.opening);
      },
    );

    test('it does not start: the window with the browser remains', () async {
      await open();
      host.say('error', {'code': 3016});
      await _until(() => host.windows.length == 1);
      await _until(() => host.commands.last['cmd'] == 'open');
      expect(host.commands.last['systems'], ['com.widevine.alpha']);
      expect(p.state, isNot(PlaybackState.failed));
      expect(drm.place.value, DrmPlace.browser);
      host.say('playing');
      await _until(() => p.state == PlaybackState.playing);
      // The next time it tries inside again.
      await p.stop();
      await p.play(_node(la7));
      await _until(() => drm.place.value == DrmPlace.embedded);
    });

    test('a Mac that cannot do it: it is not tried again', () async {
      await open();
      host.say('error', {'code': 6006});
      await _until(() => host.windows.length == 1);
      await p.stop();
      await p.play(_node(la7));
      await _until(() => host.windows.length == 2);
    });
  });

  test('browsers that act as a window', () {
    final mac = DrmHost.windowBrowsers(
      os: 'macos',
      environment: {'HOME': '/Users/io'},
    );
    expect(
      mac.first,
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    );
    expect(mac[1], startsWith('/Users/io/Applications/'));
    expect(DrmHost.windowBrowsers(os: 'windows'), isEmpty);
  });

  test('found out to be protected when opened: not in a tile', () async {
    final host = _Host(DrmPlace.embedded);
    final slot = EngineSlot(FakeEngine());
    drm = DrmEngine(host: host);
    p = PlaybackController(
      HybridEngine(slot, drm),
      pluginResolver: _Widevine(),
    );
    final pip = PipSession(
      main: p,
      mainSlot: slot,
      createEngine: FakeEngine.new,
      video: (_, _) => const SizedBox(),
      settings: AppSettings(),
    );
    addTearDown(() async {
      pip.dispose();
      p.dispose();
      await drm.dispose();
      await host.page?.close();
    });
    await p.play(
      _node('#EXTM3U\n#EXTINF:-1,La7\nplugin://plugin.video.wltvhelper/la7\n'),
    );
    await _until(() => drm.address != null);
    await host.view(drm.address!);
    await _until(() => host.commands.isNotEmpty);
    host.say('playing');
    await _until(() => p.state == PlaybackState.playing);

    expect(await pip.shrink(), contains('protetti'));
    expect(pip.tiles, isEmpty);

    await pip.add(_node('#EXTM3U\n#EXTINF:-1,Due\nhttp://s/due\n'));
    expect(await pip.swap(0), contains('ho chiuso La7'));
    expect(p.channel?.name, 'Due');
    expect(pip.tiles, isEmpty);
    expect(drm.place.value, isNull, reason: 'its picture goes away with it');
    expect(await pip.shrink(), isNull, reason: 'the clear one can');
  });

  test('where it cannot, it moves to the clear variant or says so', () async {
    start(_Host(DrmPlace.nowhere));
    await p.play(_node(_protected));
    await _until(() => p.state == PlaybackState.failed);
    expect(p.message, contains('protetto da Widevine'));
    await p.play(
      _node('$_protected#EXTINF:-1 tvg-id="r",Rai 1\nhttp://s/rai\n'),
    );
    await _until(() => clear.opened.isNotEmpty);
    expect(clear.opened, ['http://s/rai']);
  });

  test(
    'without the second engine (multiview) the channel is explained',
    () async {
      final only = PlaybackController(FakeEngine());
      addTearDown(only.dispose);
      await only.play(_node(_protected));
      expect(only.message, contains('solo nel lettore principale'));
    },
  );

  testWidgets('video on top of everything: it shrinks around the controls', (
    tester,
  ) async {
    final onTop = ValueNotifier(false);
    final bar = GlobalKey();
    const video = Key('video');
    Future<Rect> show({required bool controls}) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoSlot(
                onTop: onTop,
                controls: controls,
                bar: bar,
                top: 56,
                child: const SizedBox.expand(key: video),
              ),
              Positioned(
                key: bar,
                left: 0,
                right: 0,
                bottom: 0,
                child: const SizedBox(height: 120),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(find.byKey(video));
    }

    expect(await show(controls: true), const Rect.fromLTWH(0, 0, 800, 600));
    onTop.value = true;
    expect(await show(controls: true), const Rect.fromLTRB(0, 56, 800, 480));
    expect(await show(controls: false), const Rect.fromLTWH(0, 0, 800, 600));
  });

  test('the detached window receives the licence data too', () {
    final sent = jsonDecode(jsonEncode(channelToJson(_node(_protected))));
    final v = channelFromJson(sent)!.primary;
    expect(v.drm!.configs.single.licenseUrl, 'https://lic.example/w');
  });
}
