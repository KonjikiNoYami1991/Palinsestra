// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/guide_page.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> waitFor(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(f, findsWidgets);
}

/// App on a library where the channel "Due" is blocked, with the guide open.
Future<(FakeEngine, PlaybackController, ParentalControl)> open(
  WidgetTester tester,
) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final t = (await tester.runAsync(testBackend))!;
  addTearDown(() async {
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });
  final now = DateTime.now().toUtc();
  await tester.runAsync(
    () => t.backend.run(
      importXmltv(
        xmltv([
          ('due.it', now.subtract(const Duration(minutes: 20)), 'Telegiornale'),
          ('due.it', now.add(const Duration(minutes: 40)), 'Documentario'),
        ]),
      ),
    ),
  );
  final lib = LibraryController(t.backend);
  await tester.runAsync(
    () => lib.addSource(name: 'P', location: t.playlistFile.path),
  );
  final parental = ParentalControl();
  await tester.runAsync(() => parental.setPin('2468'));
  parental.setChannelLocked(
    lib.visibleChannels.firstWhere((c) => c.name == 'Due'),
    true,
  );
  final engine = FakeEngine();
  final playback = PlaybackController(engine);
  await tester.pumpWidget(
    PalinsestraApp(
      library: lib,
      playback: playback,
      video: (_) => const SizedBox(),
      parental: parental,
    ),
  );
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
  await settle(tester);
  return (engine, playback, parental);
}

void main() {
  final pin = find.byKey(const Key('parental-pin'));

  /// Nobody has typed the PIN yet: with the right one the channel opens, and
  /// the guide is closed.
  Future<void> typePin(
    WidgetTester tester,
    FakeEngine engine,
    ParentalControl parental,
  ) async {
    expect(parental.unlocked, isFalse);
    expect(engine.opened, isEmpty, reason: 'nobody typed the PIN');
    expect(pin, findsOneWidget);
    await tester.enterText(pin, '2468');
    await tester.tap(find.byKey(const Key('parental-unlock')));
    for (var i = 0; i < 100 && engine.opened.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(engine.opened, ['http://flussi.example/due']);
    await settle(tester);
    expect(find.byType(GuidePage), findsNothing);
    parental.lockNow();
  }

  testWidgets('search in the guide: a blocked channel wants the PIN', (
    tester,
  ) async {
    final (engine, _, parental) = await open(tester);
    await tester.tap(find.byKey(const Key('open-guide-search')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const Key('guide-search')),
      'Documentario',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.text('Cerco…'), findsOneWidget);
    final hit = find.widgetWithText(ListTile, 'Documentario');
    await waitFor(tester, hit);
    await tester.tap(hit);
    await settle(tester);
    await tester.tap(find.text('Guarda il canale'));
    await settle(tester);
    await typePin(tester, engine, parental);
  });

  testWidgets('click on a blocked channel of the guide: the PIN question '
      'stays open', (tester) async {
    final (engine, _, parental) = await open(tester);
    await tester.tap(find.text('Due').last);
    await settle(tester);
    await typePin(tester, engine, parental);
  });

  testWidgets('"Watch now" on a blocked channel: the PIN question stays open', (
    tester,
  ) async {
    final (engine, _, parental) = await open(tester);
    await waitFor(tester, find.text('Telegiornale'));
    await tester.tap(find.text('Telegiornale').first);
    await settle(tester);
    await tester.tap(find.text('Guarda ora'));
    await settle(tester);
    await typePin(tester, engine, parental);
  });

  testWidgets('a PIN question closed by something else lets nothing through', (
    tester,
  ) async {
    final (engine, playback, _) = await open(tester);
    final guide = tester.widget<GuidePage>(find.byType(GuidePage));
    unawaited(
      playback.play(
        guide.library.visibleChannels.firstWhere((c) => c.name == 'Due'),
      ),
    );
    await settle(tester);
    tester.state<NavigatorState>(find.byType(Navigator)).pop(true);
    await settle(tester);
    expect(engine.opened, isEmpty);
  });
}
