// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/guide_data.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  test(
    'GuideData: blocks, programmes across blocks, channels without guide',
    () async {
      final t = await testBackend();
      addTearDown(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
      // A programme across the boundary between two 6-hour blocks.
      final edge = DateTime.fromMillisecondsSinceEpoch(
        (DateTime.now().millisecondsSinceEpoch ~/
                    GuideData.blockSize.inMilliseconds +
                1) *
            GuideData.blockSize.inMilliseconds,
        isUtc: true,
      );
      await t.backend.run(
        importXmltv(
          xmltv([
            ('uno.it', edge.subtract(const Duration(hours: 1)), 'Prima'),
            ('uno.it', edge.subtract(const Duration(minutes: 30)), 'Cavallo'),
            ('uno.it', edge.add(const Duration(minutes: 30)), 'Dopo'),
          ]),
        ),
      );
      final g = GuideData(t.backend);
      addTearDown(g.dispose);
      const uno = (tvgId: 'uno.it', shift: Duration.zero);
      const nessuno = (tvgId: 'nessuno', shift: Duration.zero);
      final from = edge.subtract(const Duration(hours: 2));
      final to = edge.add(const Duration(hours: 2));

      expect(g.programmes(uno, from, to), isNull, reason: 'on its way');
      expect(g.programmes(nessuno, from, to), isNull);
      await untilNotified(g);
      expect(g.programmes(uno, from, to)!.map((p) => p.title), [
        'Prima',
        'Cavallo', // only once, even if it is in two blocks
        'Dopo',
      ]);
      expect(g.programmes(nessuno, from, to), isEmpty);

      g.clear();
      expect(g.programmes(uno, from, to), isNull, reason: 'guide changed');
    },
  );

  testWidgets('grid guide: opening, details, "Watch now"', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final now = DateTime.now().toUtc();
    await tester.runAsync(
      () => t.backend.run(
        importXmltv(
          xmltv([
            (
              'due.it',
              now.subtract(const Duration(minutes: 20)),
              'Telegiornale',
            ),
            ('due.it', now.add(const Duration(minutes: 40)), 'Documentario'),
          ]),
        ),
      ),
    );
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await settle(tester);
    expect(find.text('Guida · Tutti i canali'), findsOneWidget);
    expect(find.text('Adesso'), findsOneWidget);
    // The programmes arrive from the isolate.
    for (
      var i = 0;
      i < 50 && find.text('Telegiornale').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.text('Telegiornale'), findsOneWidget);
    expect(find.text('Documentario'), findsOneWidget);
    expect(
      find.text('Nessuna guida'),
      findsWidgets,
      reason: 'channels without tvg-id',
    );

    // Arrows on the cells: move to the adjacent programme.
    Focus.of(tester.element(find.text('Telegiornale'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(
        of: find.byElementPredicate((e) => e == focused),
        matching: find.text('Documentario'),
      ),
      findsOneWidget,
    );

    // From the beginning: the channel declares catch-up.
    await tester.tap(find.text('Telegiornale'));
    await settle(tester);
    expect(find.text('Dall\'inizio'), findsOneWidget);
    await tester.tap(find.byKey(const Key('guide-replay')));
    await settle(tester);
    expect(engine.opened.last, startsWith('http://flussi.example/due?utc='));
    expect(playback.replayTitle, 'Telegiornale');
    expect(find.text('Adesso'), findsNothing, reason: 'guide closed');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await settle(tester);
    for (
      var i = 0;
      i < 50 && find.text('Telegiornale').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    await tester.tap(find.text('Telegiornale'));
    await settle(tester);
    expect(find.text('Guarda ora'), findsOneWidget);
    await tester.tap(find.text('Guarda ora'));
    await settle(tester);
    expect(engine.opened.last, 'http://flussi.example/due');
    expect(find.text('Adesso'), findsNothing, reason: 'guide closed');

    // Esc closes the guide.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await settle(tester);
    expect(find.text('Adesso'), findsOneWidget);
    // The channel being watched goes on in the frame, which can be reduced and
    // reopened.
    expect(find.byKey(const Key('pip')), findsOneWidget);
    await tester.tap(find.byTooltip('Riduci il video'));
    await settle(tester);
    expect(find.byKey(const Key('pip')), findsNothing);
    await tester.tap(find.byKey(const Key('pip-open')));
    await settle(tester);
    expect(find.byKey(const Key('pip')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('Adesso'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    playback.dispose();
    lib.dispose();
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });
}

/// Like `pumpAndSettle`, but timed: the player's spinner (channel opening)
/// never stops.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}
