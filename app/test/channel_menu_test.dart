// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  testWidgets('channel menu: variants, favourites and information', (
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

    Future<void> openMenu(String channel) async {
      await tester.tap(
        find.widgetWithText(ListTile, channel).first,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    final first = lib.visibleChannels.first;
    await openMenu(first.name);
    expect(find.text('Guarda'), findsOneWidget);
    if (!first.isFlat) {
      await tester.tap(find.textContaining('Guarda la variante 2'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(engine.opened.last, first.variants[1].entry.url);
      await openMenu(first.name);
    }
    await tester.tap(find.text('Aggiungi ai preferiti'));
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 50 && lib.listsContaining(first.key).isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(lib.listsContaining(first.key), isNotEmpty);

    await openMenu(first.name);
    expect(find.text('Togli dai preferiti'), findsOneWidget);
    await tester.tap(find.text('Informazioni sul canale'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Gruppo'), findsOneWidget);
    expect(find.text('Italia | Generalisti'), findsOneWidget);
    expect(find.text('uno.it'), findsOneWidget);
    expect(find.textContaining('http'), findsNothing);
    await tester.tap(find.text('Chiudi'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    engine.ready(); // no wait for the source left behind
    await tester.pump();
  });
}
