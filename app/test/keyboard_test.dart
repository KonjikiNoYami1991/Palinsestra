// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/home_page.dart';

import 'helpers.dart';

void main() {
  testWidgets('channel number from the keyboard and list of shortcuts', (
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

    // No tvg-chno in the playlist: the position in the list counts.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    expect(find.byKey(const Key('channel-number')), findsOneWidget);
    expect(engine.opened, isEmpty);
    await tester.pump(HomePageNumbers.delay);
    expect(engine.opened.last, 'http://flussi.example/tre');
    expect(find.byKey(const Key('channel-number')), findsNothing);

    // Enter does not wait; numeric keypad included.
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad2);
    await tester.pump();
    expect(find.byKey(const Key('channel-number')), findsOneWidget);
    // Under the buttons of the corner, not over them.
    expect(
      tester.getRect(find.byKey(const Key('channel-number'))).top,
      greaterThan(
        tester.getRect(find.byKey(const Key('player-fullscreen'))).bottom,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/due');

    // Number that does not exist: written, then it disappears; the channel does
    // not change.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
    await tester.pump(HomePageNumbers.delay);
    expect(find.text('Nessun canale con il numero 9'), findsOneWidget);
    await tester.pump(HomePageNumbers.delay);
    expect(find.byKey(const Key('channel-number')), findsNothing);
    expect(engine.opened.last, 'http://flussi.example/due');

    // Last channel: Backspace or yellow, back and forth.
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/tre');
    await tester.sendKeyEvent(
      LogicalKeyboardKey.colorF2Yellow,
      // The simulator does not know the remote control's physical key.
      physicalKey: PhysicalKeyboardKey.f13,
    );
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/due');

    // ⏭ changes channel; ⏯ pauses and resumes.
    await tester.sendKeyEvent(
      LogicalKeyboardKey.mediaTrackNext,
      physicalKey: PhysicalKeyboardKey.mediaTrackNext,
    );
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/tre');
    await tester.sendKeyEvent(
      LogicalKeyboardKey.mediaPlayPause,
      physicalKey: PhysicalKeyboardKey.mediaPlayPause,
    );
    await tester.pump();
    expect(engine.paused, isTrue);
    expect(playback.channel, isNotNull);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.mediaPlayPause,
      physicalKey: PhysicalKeyboardKey.mediaPlayPause,
    );
    await tester.pump();
    expect(engine.paused, isFalse);
    expect(engine.opened.last, 'http://flussi.example/tre');

    // "?" opens the list of shortcuts.
    await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Scorciatoie da tastiera e telecomando'), findsOneWidget);
    await tester.tap(find.text('Chiudi'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });
}
