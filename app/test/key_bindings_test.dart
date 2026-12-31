// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/key_bindings.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/key_bindings_section.dart';

import 'helpers.dart';

void main() {
  test('keys: moves without conflicts, reserved ones, saving', () async {
    final dir = Directory.systemTemp.createTempSync('keys');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/settings.json');
    final s = await AppSettings.load(file);
    expect(s.keysOf(AppAction.stats), [LogicalKeyboardKey.keyI]);
    expect(s.customKeys, isFalse);

    expect(s.bindKey(AppAction.stats, LogicalKeyboardKey.keyU), isNull);
    // I moves from "statistics" to "info": removed from the former.
    expect(s.bindKey(AppAction.info, LogicalKeyboardKey.keyI), AppAction.stats);
    expect(s.keysOf(AppAction.stats), [LogicalKeyboardKey.keyU]);
    expect(s.actionOf(LogicalKeyboardKey.keyI), AppAction.info);
    expect(
      () => s.bindKey(AppAction.mute, LogicalKeyboardKey.digit5),
      throwsArgumentError,
    );
    expect(
      () => s.bindKey(AppAction.mute, LogicalKeyboardKey.arrowUp),
      throwsArgumentError,
    );

    await s.flush();
    final again = await AppSettings.load(file);
    expect(again.keysOf(AppAction.stats), [LogicalKeyboardKey.keyU]);
    expect(again.keysOf(AppAction.info), [
      LogicalKeyboardKey.keyO,
      LogicalKeyboardKey.info,
      LogicalKeyboardKey.keyI,
    ]);
    again.resetKeys();
    expect(again.customKeys, isFalse);
    expect(again.keysOf(AppAction.stats), [LogicalKeyboardKey.keyI]);

    // Same as the defaults again: not saved as custom.
    s
      ..unbindKey(AppAction.stats, LogicalKeyboardKey.keyU)
      ..unbindKey(AppAction.info, LogicalKeyboardKey.keyI)
      ..bindKey(AppAction.stats, LogicalKeyboardKey.keyI);
    expect(s.customKeys, isFalse);
    expect(isTypingKey(LogicalKeyboardKey.keyG), isTrue);
    expect(isTypingKey(LogicalKeyboardKey.pageDown), isFalse);
    expect(keyName(LogicalKeyboardKey.channelUp), 'CH+');
  });

  testWidgets('section: add by pressing the key, move and restore', (
    tester,
  ) async {
    final s = AppSettings();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: KeyBindingsSection(settings: s)),
        ),
      ),
    );

    await tester.ensureVisible(find.byKey(const Key('keys-add-stats')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('keys-add-stats')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    expect(find.textContaining('riservato'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.pump();
    expect(s.keysOf(AppAction.stats), contains(LogicalKeyboardKey.keyG));
    expect(s.keysOf(AppAction.guide), isNot(contains(LogicalKeyboardKey.keyG)));
    expect(
      find.textContaining('spostato da «Guida a griglia»'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('keys-reset')));
    await tester.tap(find.byKey(const Key('keys-reset')));
    await tester.pump();
    expect(s.customKeys, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the main screen uses the chosen keys', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final playback = PlaybackController(FakeEngine());
    final s = AppSettings();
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
        settings: s,
      ),
    );
    await tester.pump();
    s.bindKey(AppAction.stats, LogicalKeyboardKey.keyU);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    expect(playback.showStats.value, isTrue);
    s.unbindKey(AppAction.stats, LogicalKeyboardKey.keyI);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    expect(
      playback.showStats.value,
      isTrue,
      reason: 'I no longer does anything',
    );
  });
}
