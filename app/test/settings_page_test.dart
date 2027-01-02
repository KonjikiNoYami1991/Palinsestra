// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/folders.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/reminders.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/app_menu.dart';
import 'package:palinsestra/src/ui/settings_entries.dart';

import 'helpers.dart';

void main() {
  late LibraryController lib;
  late AppSettings settings;
  late PlaybackController playback;

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    lib = LibraryController(t.backend);
    settings = AppSettings();
    playback = PlaybackController(FakeEngine());
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        settings: settings,
        video: (_) =>
            const ColoredBox(key: Key('video finto'), color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.pump();
  }

  // A channel opening spins a wheel: no pumpAndSettle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
  }

  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  final page = find.byKey(const Key('settings-page'));
  final search = find.byKey(const Key('settings-search'));

  test('entry names all different, and the search is forgiving', () {
    final entries = settingsEntries(
      SettingsScope(
        AppSettings(file: File('settings.json')),
        parental: ParentalControl(),
        reminders: Reminders(),
      ),
    );
    final titles = [for (final e in entries) e.title];
    expect(titles.toSet(), hasLength(titles.length));
    List<String> found(String q) => [
      for (final e in entries)
        if (e.matches(q)) e.title,
    ];
    expect(found('QUALITA rete'), ['Risparmio dati']);
    expect(found('proxy'), ['Attesa per collegarsi, proxy e User-Agent']);
    expect(found('xyzzy'), isEmpty);
  });

  testWidgets('next to the channel being watched, which does not stop', (
    tester,
  ) async {
    await start(tester, const Size(1400, 900));
    await playback.play(lib.visibleChannels.first);
    await settle(tester);
    final video = tester.element(find.byKey(const Key('video finto')));

    await ctrl(tester, LogicalKeyboardKey.comma);
    final panel = tester.getRect(page);
    final pane = tester.getRect(find.byKey(const Key('video finto')));
    expect(panel.left, 0);
    expect(pane.left, greaterThanOrEqualTo(panel.right));
    expect(pane.right, 1400);
    expect(video.mounted, isTrue, reason: 'the video stays the same');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(page, findsNothing);
    expect(playback.channel, isNotNull);
    expect(find.text('Tutti i canali'), findsOneWidget);

    // With nothing being watched they take up the whole window.
    await playback.stop();
    await settle(tester);
    await ctrl(tester, LogicalKeyboardKey.comma);
    expect(tester.getSize(page).width, 1400);
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('keyboard only: searches, reaches the entry, changes it', (
    tester,
  ) async {
    await start(tester, const Size(1400, 900));
    await ctrl(tester, LogicalKeyboardKey.comma);
    await ctrl(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(search, 'accelerazione');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.byKey(const Key('settings-hwdec')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(settings.hardwareDecoding, isFalse);

    // Esc: first it removes the search, then it closes.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(page, findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('data saving: off at first, then limit and metered networks', (
    tester,
  ) async {
    await start(tester, const Size(1400, 900));
    await ctrl(tester, LogicalKeyboardKey.comma);
    await tester.enterText(search, 'dati mobili');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final saver = find.byKey(const Key('settings-data-saver'));
    final metered = find.byKey(const Key('settings-data-saver-metered'));
    expect(settings.saving, isNull);
    expect(find.byKey(const Key('settings-data-saver-limit')), findsNothing);
    await tester.tap(saver);
    await settle(tester);
    expect(settings.saving, 480);
    expect(find.byKey(const Key('settings-data-saver-limit')), findsOneWidget);
    // Only where the system knows the network.
    expect(metered, findsNothing);
    settings.metered = false;
    await settle(tester);
    await tester.tap(metered);
    await settle(tester);
    expect((settings.qualityLimit, settings.saving), (480, null));
    settings.metered = true;
    expect(settings.saving, 480);
    await settle(tester);
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('phones and TVs: no switches that do nothing there', (
    tester,
  ) async {
    const useless = {'Deinterlacciamento', 'Volume livellato'};
    addTearDown(() => AppFolders.pretendMobile = null);
    await start(tester, const Size(1400, 900));
    for (final phone in [false, true]) {
      AppFolders.pretendMobile = phone;
      settings.hardwareDecoding = !settings.hardwareDecoding; // builds again
      await settle(tester);
      final shown = {
        for (final e in settingsEntries(
          SettingsScope(
            settings,
            parental: ParentalControl(),
            reminders: Reminders(),
          ),
        ))
          e.title,
      };
      final menu = {
        for (final g
            in tester.widget<AppMenuBar>(find.byType(AppMenuBar)).menus)
          for (final c in g.commands) c.label,
      };
      expect(shown, containsAll(['Decodifica hardware', 'Buffer']));
      expect(shown.intersection(useless), phone ? isEmpty : useless);
      expect(menu, contains('Decodifica hardware'));
      expect(menu.intersection(useless), phone ? isEmpty : useless);
    }
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('memory for pausing: minutes of pause, not of pause and rewind', (
    tester,
  ) async {
    await start(tester, const Size(1400, 900));
    await ctrl(tester, LogicalKeyboardKey.comma);
    await tester.enterText(search, 'timeshift');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final menu = tester.widget<DropdownMenu<int>>(
      find.byKey(const Key('settings-timeshift')),
    );
    // Half of the memory is for what has already been seen.
    expect(
      [for (final e in menu.dropdownMenuEntries) e.label],
      [
        '128 MB (circa 1 min in HD)',
        '512 MB (circa 4 min in HD)',
        '1 GB (circa 8 min in HD)',
        '2 GB (circa 17 min in HD)',
        '4 GB (circa 34 min in HD)',
      ],
    );
  }, variant: linux);

  testWidgets('Esc also works from a drop-down menu', (tester) async {
    await start(tester, const Size(1400, 900));
    await ctrl(tester, LogicalKeyboardKey.comma);
    await tester.enterText(search, 'buffer');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.byKey(const Key('settings-buffer')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(page, findsNothing);
  }, variant: linux);

  testWidgets('narrow window: first the sections, then the entries', (
    tester,
  ) async {
    await start(tester, const Size(420, 800));
    await ctrl(tester, LogicalKeyboardKey.comma);
    expect(find.byKey(const Key('settings-theme')), findsNothing);
    for (final s in SettingsSection.values) {
      final tile = find.byKey(Key('settings-section-${s.name}'));
      if (tile.evaluate().isEmpty) continue;
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await settle(tester);
      expect(search, findsNothing);
      expect(tester.takeException(), isNull, reason: s.label);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(search, findsOneWidget);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(page, findsNothing);
  }, variant: linux);

  testWidgets('the menus lead to the right section', (tester) async {
    await start(tester, const Size(1400, 900));
    await tester.tap(find.text('Strumenti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personalizza le scorciatoie…'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('keys-reset')), findsOneWidget);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Strumenti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Controllo parentale…'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('parental-new-pin')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: linux);
}
