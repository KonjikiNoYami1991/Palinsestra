// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/multiview.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/multiview_page.dart';

import 'helpers.dart';

void main() {
  test('tiles, audio from only one, layouts', () async {
    final engines = <FakeEngine>[];
    final session = MultiviewSession(
      MultiviewSupport(
        createEngine: () {
          final e = FakeEngine();
          engines.add(e);
          return e;
        },
        video: (_, _) => const SizedBox(),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(session.tiles, hasLength(4));
    expect([for (final e in engines) e.volume], [100, 0, 0, 0]);

    session.select(2);
    await Future<void>.delayed(Duration.zero);
    expect([for (final e in engines) e.volume], [0, 0, 100, 0]);
    session.select(1, audio: false);
    expect(session.audioTile, 2);
    expect(session.selected, 1);

    session.layout = MultiviewLayout.two;
    expect(session.tiles, hasLength(2));
    expect(session.audioTile, 0, reason: 'tile 3 no longer exists');
    session.toggleMaximized();
    expect(session.maximized, 1);
    session.dispose();
  });

  testWidgets('from the player to multiview and back', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final tiles = <FakeEngine>[];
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
        multiview: MultiviewSupport(
          createEngine: () {
            final e = FakeEngine();
            tiles.add(e);
            return e;
          },
          video: (_, _) => const ColoredBox(color: Color(0xFF101010)),
        ),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/tre');

    await tester.tap(find.byKey(const Key('open-multiview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Multiview'), findsOneWidget);
    expect(playback.channel, isNull, reason: 'the main player stops');
    expect(tiles.first.opened.single, 'http://flussi.example/tre');
    expect(find.text('Scegli un canale'), findsNWidgets(3));

    // Tile 2, then Enter: list with search.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byKey(const Key('multiview-search')), 'due');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tiles[1].opened.single, 'http://flussi.example/due');
    expect(tiles[1].volume, 100);
    expect(tiles[0].volume, 0);

    // PgDn changes channel only in the chosen tile.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(tiles[1].opened, hasLength(2));
    expect(tiles[0].opened, hasLength(1));

    // Esc: back to the player with the channel of the tile with the audio.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Multiview'), findsNothing);
    expect(engine.opened.last, tiles[1].opened.last);

    // Configuration remembered: on reopening the same channels come back.
    tiles.clear();
    await tester.tap(find.byKey(const Key('open-multiview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tiles[1].opened.single, engine.opened.last);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });

  group('what stops playback by itself stops the tiles too', () {
    late PlaybackController playback;
    late AppSettings settings;
    late List<FakeEngine> tiles;

    // Not pumpAndSettle: a tile that is opening turns its wheel for ever.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = (await tester.runAsync(testBackend))!;
      final lib = LibraryController(t.backend);
      addTearDown(() async {
        await tester.runAsync(() async {
          await t.backend.close();
          t.dir.deleteSync(recursive: true);
        });
      });
      await tester.runAsync(
        () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
      );
      playback = PlaybackController(FakeEngine());
      addTearDown(playback.dispose);
      settings = AppSettings();
      tiles = [];
      late BuildContext home;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              home = context;
              return const Text('Casa');
            },
          ),
        ),
      );
      await playback.play(
        lib.visibleChannels.firstWhere((c) => c.name == 'Due'),
      );
      showMultiview(
        home,
        library: lib,
        playback: playback,
        settings: settings,
        support: MultiviewSupport(
          createEngine: () {
            tiles.add(FakeEngine());
            return tiles.last;
          },
          video: (_, _) => const SizedBox(),
        ),
      ).ignore();
      await settle(tester);
      expect(find.text('Multiview'), findsOneWidget);
      expect(tiles.first.opened.single, 'http://flussi.example/due');
      // A window on top of the page does not stay behind.
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.byKey(const Key('multiview-search')), findsOneWidget);
    }

    Future<void> stopped(WidgetTester tester) async {
      await settle(tester);
      expect(find.text('Multiview'), findsNothing);
      expect(find.text('Casa'), findsOneWidget);
      expect(tiles.first.stops, greaterThan(0));
      expect(playback.channel, isNull, reason: 'nothing starts again');
      // The next time it starts from the same channels.
      expect(settings.multiviewChannels.first, isNotNull);
      expect(tester.takeException(), isNull);
    }

    testWidgets('sleep timer', (tester) async {
      await open(tester);
      playback.sleepTimer.start(const Duration(seconds: 50));
      await tester.pump();
      expect(find.byIcon(Icons.bedtime), findsOneWidget);
      playback.sleepTimer.start(Duration.zero);
      await stopped(tester);
    });

    testWidgets('"Are you still watching?"', (tester) async {
      await open(tester);
      playback.idleCheck.after = const Duration(milliseconds: 1);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('still-watching')), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await stopped(tester);
    });
  });
}
