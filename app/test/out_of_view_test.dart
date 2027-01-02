// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/drm_engine.dart';
import 'package:palinsestra/src/engine_slot.dart';
import 'package:palinsestra/src/hybrid_engine.dart';
import 'package:palinsestra/src/multiview.dart';
import 'package:palinsestra/src/out_of_view.dart';
import 'package:palinsestra/src/pip.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';

import 'helpers.dart';

List<ChannelNode> _nodes(String m3u) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 's',
          name: 'Prova',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString('#EXTM3U\n$m3u'),
      ),
    ])
    .allChannels
    .toList();

ChannelNode _node(String url, {String attributes = ''}) =>
    _nodes('#EXTINF:-1$attributes,Prova\n$url\n').first;

class _Host extends DrmHost {
  final opened = <Uri>[];

  @override
  void listen(void Function() failed) {}
  @override
  Future<DrmPlace> place() async => DrmPlace.embedded;
  @override
  Future<List<int>> asset(String name) async => utf8.encode(name);
  @override
  Future<void> openBrowser(Uri address) async => opened.add(address);
}

/// The events of the engine arrive a turn later.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeEngine clear;
  late DrmEngine drm;
  late PlaybackController playback;
  late OutOfView app;
  late _Host host;

  setUp(() {
    host = _Host();
    clear = FakeEngine();
    drm = DrmEngine(host: host);
    playback = PlaybackController(HybridEngine(clear, drm))
      ..askOfficial = (_) async => true;
    app = OutOfView(
      () => [playback],
      elsewhere: () => drm.place.value == DrmPlace.outside,
    );
  });
  tearDown(() async {
    app.dispose();
    playback.dispose();
    await drm.dispose();
  });

  Future<void> goAndComeBack() async {
    await app.hide();
    await app.show();
  }

  test('follows the life cycle of the app', () async {
    await playback.play(_node('http://s/uno'));
    final binding = WidgetsBinding.instance
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle();
    expect(playback.channel, isNull, reason: 'the connection is dropped');
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle();
    expect(playback.channel?.name, 'Prova');
    expect(clear.opened, ['http://s/uno', 'http://s/uno']);
  });

  test('TV: back from the YouTube app, YouTube does not reopen', () async {
    drm.preferOutside = () => true;
    await playback.play(_node('https://youtu.be/M7lc1UVf-VE'));
    expect(host.opened, hasLength(1));
    await goAndComeBack();
    await _settle();
    expect(host.opened, hasLength(1), reason: 'sent back to YouTube');
    // The page that says where it is, with the button to open it again.
    expect(drm.place.value, DrmPlace.outside);
    expect(playback.channel?.name, 'Prova');
  });

  group('catch-up', () {
    final from = DateTime.now().toUtc().subtract(const Duration(hours: 3));
    final to = from.add(const Duration(minutes: 30));
    Future<void> replay() async {
      await playback.playReplay(
        _node('http://s/uno', attributes: ' catchup="shift"'),
        title: 'Notiziario',
        start: from,
        end: to,
      );
      clear.ready();
      await _settle();
    }

    test('the same programme, from the same point', () async {
      await replay();
      final archive = clear.opened.single;
      expect(archive, contains('utc='));
      clear.line = const Timeline(
        position: Duration(minutes: 12),
        start: Duration.zero,
        end: Duration(minutes: 30),
        live: false,
      );
      await goAndComeBack();
      expect(playback.replayTitle, 'Notiziario');
      expect(clear.opened, [archive, archive]);
      expect(clear.seeks, isEmpty, reason: 'it has not started yet');
      clear.ready();
      await _settle();
      expect(clear.seeks, [const Duration(minutes: 12)]);
    });

    test('an archive that cannot be moved along is asked from there', () async {
      await replay();
      clear.line = const Timeline(
        position: Duration(minutes: 12),
        start: Duration(minutes: 10),
        end: Duration(minutes: 13),
        live: true,
      );
      await goAndComeBack();
      clear.ready();
      await _settle();
      final later = from.add(const Duration(minutes: 12));
      expect(
        clear.opened.last,
        contains('utc=${later.millisecondsSinceEpoch ~/ 1000}'),
      );
      expect(clear.seeks, isEmpty);
    });

    test('left again before it starts: the point is not lost', () async {
      await replay();
      clear.line = const Timeline(
        position: Duration(minutes: 12),
        start: Duration.zero,
        end: Duration(minutes: 30),
        live: false,
      );
      await goAndComeBack();
      clear.line = null;
      await goAndComeBack();
      clear.ready();
      await _settle();
      expect(clear.seeks, [const Duration(minutes: 12)]);
    });
  });

  test('what was paused stays paused', () async {
    await playback.play(_node('http://s/uno'));
    clear.ready();
    await _settle();
    await playback.setPaused(true);
    await goAndComeBack();
    clear
      ..paused = false
      ..ready();
    await _settle();
    expect((playback.paused, clear.paused), (true, true));
  });

  test('paused by a call: it goes on by itself', () async {
    final call = OutOfView(() => [playback], interrupted: () => true);
    addTearDown(call.dispose);
    await playback.play(_node('http://s/uno'));
    clear.ready();
    await _settle();
    await playback.setPaused(true);
    await call.hide();
    await call.show();
    clear.ready();
    await _settle();
    expect(playback.paused, isFalse);
  });

  test('the variant chosen by hand, and the channel before it', () async {
    final both = _nodes(
      '#EXTINF:-1 tvg-id="x",X HD\nhttp://s/hd\n'
      '#EXTINF:-1 tvg-id="x",X\nhttp://s/sd\n'
      '#EXTINF:-1,Altro\nhttp://s/altro\n',
    );
    final x = both.firstWhere((c) => c.variants.length == 2);
    final other = both.firstWhere((c) => c.name == 'Altro');
    final second = x.variants.firstWhere((v) => v.key != x.primary.key);
    await playback.play(other);
    await playback.play(x, variant: second);
    await goAndComeBack();
    expect(playback.variant?.key, second.key);
    expect(playback.previous?.name, 'Altro');
  });

  test('stopped meanwhile by the sleep timer: it stays stopped', () async {
    await playback.play(_node('http://s/uno'));
    await app.hide();
    await playback.stopAll();
    await app.show();
    expect(clear.opened, hasLength(1));
  });

  test('a film is left to whoever remembers its position', () async {
    final film = ChannelNode(
      const ChannelKey('media:s/movie/1'),
      _node('http://s/film.mp4').variants,
    );
    await playback.play(film);
    clear
      ..ready()
      ..line = const Timeline(
        position: Duration(minutes: 40),
        start: Duration.zero,
        end: Duration(minutes: 90),
        live: false,
      );
    await _settle();
    await goAndComeBack();
    clear.ready();
    await _settle();
    expect(clear.opened, hasLength(2));
    expect(clear.seeks, isEmpty);
  });

  test('the tiles come back too', () async {
    final slot = EngineSlot(clear);
    final main = PlaybackController(slot);
    final engines = <FakeEngine>[];
    final pip = PipSession(
      main: main,
      mainSlot: slot,
      createEngine: () {
        engines.add(FakeEngine());
        return engines.last;
      },
      video: (_, _) => const SizedBox(),
      settings: AppSettings(),
      limit: (_) async => null,
    );
    final view = OutOfView(() => [main], pip: pip);
    addTearDown(() {
      view.dispose();
      pip.dispose();
      main.dispose();
    });
    final two = _nodes(
      '#EXTINF:-1,Uno\nhttp://s/uno\n#EXTINF:-1,Due\nhttp://s/due\n',
    );
    await main.play(two.firstWhere((c) => c.name == 'Uno'));
    await pip.add(two.firstWhere((c) => c.name == 'Due'));
    await view.hide();
    expect(pip.tiles, isEmpty);
    await view.show();
    expect(main.channel?.name, 'Uno');
    expect(pip.tiles.single.channel?.name, 'Due');
    expect(engines.last.opened, ['http://s/due']);
  });

  test('multiview: every tile starts again', () async {
    final engines = <FakeEngine>[];
    final session = MultiviewSession(
      MultiviewSupport(
        createEngine: () {
          engines.add(FakeEngine());
          return engines.last;
        },
        video: (_, _) => const SizedBox(),
      ),
      layout: MultiviewLayout.two,
    );
    final view = OutOfView(() => session.tiles);
    addTearDown(() {
      view.dispose();
      session.dispose();
    });
    await session.play(0, _node('http://s/uno'));
    await session.play(1, _node('http://s/due'));
    await view.hide();
    expect([for (final t in session.tiles) t.channel], [null, null]);
    await view.show();
    expect(
      [for (final e in engines) e.opened],
      [
        ['http://s/uno', 'http://s/uno'],
        ['http://s/due', 'http://s/due'],
      ],
    );
  });
}
