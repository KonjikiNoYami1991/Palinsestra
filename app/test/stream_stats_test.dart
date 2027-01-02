// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/stream_stats.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  test('description: rows always present, what is missing is stated', () {
    final empty = Map.fromEntries(
      const StreamStats().describe().map((r) => MapEntry(r.$1, r.$2)),
    );
    expect(empty.remove('Decodifica'), 'software');
    expect(empty.values.toSet(), {StreamStats.missing});
    expect(empty.keys, contains('Fotogrammi persi'));

    const s = StreamStats(
      width: 1280,
      height: 720,
      audioCodec: 'aac',
      audioBitrate: 128000,
      hwdec: 'no',
      gamma: 'hlg',
      pixelFormat: 'yuv420p10',
      container: 'hls',
      audioLanguage: 'und',
      dropped: 0,
    );
    expect(s.hardware, isFalse);
    expect(
      s.describe(),
      containsAll([
        ('Risoluzione', '1280×720 (HD)'),
        ('Profilo', '10 bit'),
        ('HDR', 'sì, HLG'),
        ('Audio', 'aac'),
        ('Lingua audio', StreamStats.missing),
        ('Bitrate audio', '128 kbit/s'),
        ('Fotogrammi persi', '0'),
        ('Flusso', 'HLS'),
        ('Decodifica', 'software'),
      ]),
    );
    expect(formatBitrate(4.25e6), '4.3 Mbit/s');
  });

  testWidgets('statistics tile with button and I key', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(engine.opened, isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const Key('player-stats')));
    await tester.pump();
    await tester.pump();
    expect(find.text('1920×1080 (Full HD)'), findsOneWidget);
    expect(find.text('4.2 Mbit/s'), findsOneWidget);
    expect(find.text('hardware (vaapi)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('3.0 s'), findsOneWidget);

    // I closes and reopens (outside text fields).
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pump();
    expect(find.text('Decodifica'), findsNothing);
    expect(playback.showStats.value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pump();
    await tester.pump();
    expect(find.text('hardware (vaapi)'), findsOneWidget);

    // On phones they are below the video, and Back closes them.
    tester.view.physicalSize = const Size(390, 800);
    await tester.pump();
    await tester.pump();
    expect(
      tester.getTopLeft(find.byKey(const Key('stream-info'))).dy,
      greaterThan(390 * 9 / 16),
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('stream-info')), findsNothing);
    expect(playback.channel, isNotNull);
    engine.ready();
    await tester.pump();
  });

  testWidgets('the video says when it waits for data, and when it is over', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    final film = const LibraryBuilder()
        .build([
          LoadedPlaylist(
            const PlaylistSource(
              id: 'a',
              name: 'A',
              kind: SourceKind.file,
              location: '',
            ),
            M3uDocument.parseString(
              '#EXTM3U\n#EXTINF:60,Film\nhttp://s/f.mp4\n',
            ),
          ),
        ])
        .allChannels
        .first;
    await playback.play(film);
    engine.ready();
    await tester.pump();
    engine.waiting();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('In attesa della sorgente'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('In attesa della sorgente'), findsOneWidget);
    engine.ready();
    await tester.pump();
    expect(find.text('In attesa della sorgente'), findsNothing);

    engine.end();
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Finito'), findsOneWidget);
    expect(find.byKey(const Key('player-pause')), findsNothing);
    await tester.tap(find.text('Riguarda'));
    await tester.pump();
    expect(engine.opened, hasLength(2));
    expect(playback.state, PlaybackState.opening);
    expect(find.text('Finito'), findsNothing);
  });

  testWidgets('information bar: disappears, returns with mouse and Info key', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    engine.ready();
    await tester.pump();
    expect(playback.state, PlaybackState.playing);

    double opacity() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byKey(const Key('player-tracks')),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(opacity(), 1);
    await tester.pump(const Duration(seconds: 6));
    expect(opacity(), 0);

    // Info key on the remote control.
    await tester.sendKeyEvent(
      LogicalKeyboardKey.info,
      physicalKey: PhysicalKeyboardKey.f14,
    );
    await tester.pump();
    expect(opacity(), 1);
    await tester.pump(const Duration(seconds: 6));
    expect(opacity(), 0);

    // Mouse moving over the video.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(1000, 450));
    await mouse.moveTo(const Offset(1010, 440));
    await tester.pump();
    expect(
      opacity(),
      0,
      reason: 'in the middle of the video it does not get in the way',
    );
    await mouse.moveTo(const Offset(1010, 880));
    await tester.pump();
    expect(opacity(), 1);
    // Mouse away from the edge, bar gone, without waiting for the 5 seconds.
    await mouse.moveTo(const Offset(1010, 400));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(opacity(), 0);

    // Closed by hand it disappears at once, and the mouse resting there does
    // not call it back.
    await mouse.moveTo(const Offset(1010, 880));
    await tester.pump();
    expect(opacity(), 1);
    await tester.tap(find.byKey(const Key('osd-close')));
    await tester.pump();
    expect(opacity(), 0);
    await mouse.moveTo(const Offset(1030, 890));
    await tester.pump();
    expect(opacity(), 0);
    await mouse.moveTo(const Offset(1030, 400));
    await mouse.moveTo(const Offset(1030, 890));
    await tester.pump();
    expect(opacity(), 1);
    // O key: hides it and calls it back.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.pump();
    expect(opacity(), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.pump();
    expect(opacity(), 1);
    await mouse.moveTo(const Offset(1, 1));
    await tester.pump(const Duration(seconds: 6));
    expect(opacity(), 0);

    // Wheel: volume (up = louder).
    final before = playback.volume;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(1000, 450),
        kind: PointerDeviceKind.mouse,
        scrollDelta: Offset(0, 20),
      ),
    );
    await tester.pump();
    expect(playback.volume, before - 5);
    expect(find.byKey(const Key('volume-hint')), findsOneWidget);
    expect(opacity(), 0, reason: 'the volume does not need the whole bar');

    // In error it stays visible.
    engine.fail();
    await tester.pump(const Duration(seconds: 6));
    expect(opacity(), 1);
    // Stop: really stopped, and it can be resumed.
    final stops = engine.stops;
    await tester.tap(find.byKey(const Key('player-stop')));
    await tester.pump();
    expect(engine.stops, stops + 1);
    expect(playback.state, PlaybackState.idle);
    await tester.tap(find.byKey(const Key('player-resume')));
    await tester.pump();
    expect(playback.state, PlaybackState.opening);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.pump();
    expect(playback.channel, isNull);
    await tester.pump(const Duration(seconds: 6));
  });
}
