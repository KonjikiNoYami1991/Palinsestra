// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  testWidgets('from the empty screen to watching', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final window = FakeWindow();

    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) =>
            const ColoredBox(key: Key('video'), color: Color(0xFF000000)),
        window: window,
      ),
    );
    expect(find.text('Nessuna playlist'), findsOneWidget);

    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);
    expect(find.text('Italia'), findsOneWidget);
    expect(find.text('Uno HD'), findsOneWidget);
    expect(find.text('2'), findsWidgets, reason: 'variants badge');

    await tester.tap(find.text('Due'));
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(find.byKey(const Key('video')), findsOneWidget);

    // Zapping with PgDn; full screen (window + video only) with F, F11 and the
    // button on the video; Esc leaves it.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/tre');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsNothing);
    expect(window.fullscreen, [true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);
    expect(window.fullscreen, [true, false]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(window.fullscreen, [
      true,
      false,
    ], reason: 'Esc outside full screen: nothing');

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
    await tester.tap(find.byIcon(Icons.fullscreen_exit));
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pump();
    expect(find.text('Tutti i canali'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(window.fullscreen, [true, false, true, false, true, false]);

    // Mini player: P or button, video only, Esc goes back; F closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsNothing);
    expect(window.mini, [true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);
    expect(window.mini, [true, false]);
    await tester.tap(find.byKey(const Key('player-mini')));
    await tester.pump();
    expect(window.mini, [true, false, true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(window.mini, [true, false, true, false]);
    expect(window.fullscreen.last, isTrue);
    expect(find.byKey(const Key('player-mini')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);

    // Favourites: Ctrl+D on the channel being watched, then Ctrl+1 opens the
    // list.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(find.text('Preferiti'), findsWidgets);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(lib.favoriteListId, isNotNull);
    expect(find.text('Radio Tre'), findsWidgets);
    expect(find.text('Uno HD'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    playback.dispose();
    lib.dispose();
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });

  testWidgets('files found damaged at the start: the app says so', (
    tester,
  ) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final playback = PlaybackController(FakeEngine());
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const SizedBox(),
        notices: const ['Promemoria: rovinati'],
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Promemoria: rovinati'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    playback.dispose();
    lib.dispose();
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });
}
