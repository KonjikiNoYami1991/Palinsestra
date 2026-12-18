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
  testWidgets('dalla schermata vuota alla visione', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);

    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) =>
            const ColoredBox(key: Key('video'), color: Color(0xFF000000)),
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
    expect(find.text('2'), findsWidgets, reason: 'badge delle varianti');

    await tester.tap(find.text('Due'));
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(find.byKey(const Key('video')), findsOneWidget);

    // Zapping con PagGiù e modalità "solo video" con F.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/tre');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Tutti i canali'), findsOneWidget);

    // Preferiti: Ctrl+D sul canale in visione, poi Ctrl+1 apre la lista.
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
}
