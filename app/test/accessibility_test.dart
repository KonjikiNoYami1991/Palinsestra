// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Automatic accessibility checks (WCAG 2.2 AA) on all screens, in dark and
// light theme: text contrast, target labels, 48×48 dp targets. The editor has
// its own separate checks.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/settings_entries.dart';
import 'package:palinsestra/src/ui/focus_ring.dart';
import 'package:palinsestra/src/ui/playlist_manager.dart';
import 'package:palinsestra/src/ui/theme.dart';

import 'helpers.dart';

/// Guidelines checked: 48 dp targets (Android and iOS ask for 48×48 and 44×44:
/// the first is enough), labels and text contrast.
final _guidelines = <String, AccessibilityGuideline>{
  'bersagli 48 dp': androidTapTargetGuideline,
  'etichette': labeledTapTargetGuideline,
  'contrasto': textContrastGuideline,
};

/// Violations found in the current test: they are all collected and reported at
/// the end, so a single run shows everything to fix.
final _problems = <String>[];

/// Checks all the guidelines on [screen].
Future<void> checkAccessible(WidgetTester tester, String screen) async {
  for (final MapEntry(key: name, value: g) in _guidelines.entries) {
    final result = await g.evaluate(tester);
    if (!result.passed) _problems.add('$screen [$name]\n${result.reason}');
  }
}

/// Fails if a screen of the test did not respect the guidelines.
void expectNoProblems() {
  final found = [..._problems];
  _problems.clear();
  expect(found, isEmpty, reason: found.join('\n'));
}

Future<void> wait(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final brightness in Brightness.values) {
    final mode = brightness == Brightness.dark
        ? ThemeMode.dark
        : ThemeMode.light;
    final label = brightness.name;

    testWidgets('main screen, guide and dialogs ($label)', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = (await tester.runAsync(testBackend))!;
      final now = DateTime.now().toUtc();
      await tester.runAsync(
        () => t.backend.run(
          importXmltv(
            xmltv([
              ('due.it', now.subtract(const Duration(minutes: 20)), 'Tg'),
              ('due.it', now.add(const Duration(minutes: 40)), 'Film'),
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
          themeMode: mode,
        ),
      );
      await checkAccessible(tester, 'nessuna playlist');

      await tester.runAsync(() async {
        await lib.addSource(name: 'Prova', location: t.playlistFile.path);
        // Two lists: the star becomes a menu.
        await lib.createFavoriteList('Sera');
        await lib.createFavoriteList('Sport');
      });
      await wait(tester);
      await tester.tap(find.text('Due'));
      engine.ready();
      await wait(tester);
      await checkAccessible(tester, 'elenco canali e video');

      await tester.tap(find.text('Generalisti'));
      await wait(tester, 3);
      await tester.tap(find.byTooltip('Modifica ordine'));
      await wait(tester, 3);
      await checkAccessible(tester, 'modifica ordine');
      await tester.tap(find.text('Fine'));
      await wait(tester, 3);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await wait(tester, 3);
      await checkAccessible(tester, 'schermo intero');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await wait(tester, 3);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await wait(tester);
      await checkAccessible(tester, 'guida');
      await tester.tap(find.text('Tg'));
      await wait(tester, 5);
      await checkAccessible(tester, 'dettagli del programma');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await wait(tester, 5);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await wait(tester, 5);

      await tester.tap(find.byTooltip('Nuova lista di preferiti'));
      await wait(tester, 5);
      await checkAccessible(tester, 'nuova lista');
      await tester.tap(find.text('Annulla'));
      await wait(tester, 5);

      await tester.tap(find.byTooltip('Impostazioni'));
      await wait(tester, 5);
      for (final s in SettingsSection.values) {
        final tile = find.byKey(Key('settings-section-${s.name}'));
        if (tile.evaluate().isEmpty) continue;
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await wait(tester, 5);
        await checkAccessible(tester, 'impostazioni, ${s.label}');
      }
      await tester.enterText(find.byKey(const Key('settings-search')), 'video');
      await wait(tester, 5);
      await checkAccessible(tester, 'ricerca nelle impostazioni');
      await tester.tap(find.byTooltip('Chiudi'));
      await wait(tester, 5);

      await tester.tap(find.byTooltip('Informazioni'));
      await wait(tester, 5);
      await checkAccessible(tester, 'informazioni');

      expectNoProblems();
      await tester.pumpWidget(const SizedBox());
      playback.dispose();
      lib.dispose();
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });

    testWidgets('playlist manager, all tabs ($label)', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = (await tester.runAsync(testBackend))!;
      final lib = LibraryController(t.backend);
      await tester.runAsync(() async {
        await lib.addSource(name: 'A', location: t.playlistFile.path);
        await lib.addSource(name: 'B', location: t.playlistFile.path);
        await lib.createDerived(
          name: 'Scelta',
          parents: [
            ParentLink(lib.sources.first.id, newChannels: NewChannels.review),
          ],
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: palinsestraTheme(brightness),
          home: PlaylistManagerPage(library: lib),
        ),
      );
      await wait(tester);
      await checkAccessible(tester, 'gestore vuoto');

      await tester.tap(find.text('Scelta'));
      await wait(tester);
      for (final tab in [
        'Panoramica',
        'Famiglia',
        'Contenuto',
        'Editor',
        'Statistiche',
        'Regole',
        'Guida',
        'Salute',
        'Doppioni',
        'Nascosti',
        'Cronologia',
        'Impostazioni',
      ]) {
        final f = find.widgetWithText(Tab, tab);
        await tester.ensureVisible(f);
        await tester.tap(f);
        await wait(tester);
        await checkAccessible(tester, 'scheda $tab');
      }

      await tester.tap(find.byTooltip('Aggiungi playlist'));
      await wait(tester, 5);
      await checkAccessible(tester, 'aggiungi playlist');
      // Xtream Codes: fields of its own; a full link fills them by itself.
      await tester.tap(find.byKey(const Key('source-type-xtream')));
      await wait(tester, 5);
      await checkAccessible(tester, 'accesso Xtream Codes');
      await tester.enterText(
        find.byKey(const Key('source-location')),
        'tv.example:8080',
      );
      await tester.tap(find.text('Aggiungi'));
      await wait(tester, 5);
      expect(find.text('Servono nome utente e password'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('source-location')),
        'http://tv.example:8080/get.php?username=io&password=segreta',
      );
      await tester.pump();
      expect(find.text('http://tv.example:8080/'), findsOneWidget);
      expect(find.text('io'), findsOneWidget);
      await tester.tap(find.text('Cambia tipo'));
      await wait(tester, 5);
      await tester.tap(find.byKey(const Key('source-type-link')));
      await wait(tester, 5);
      await tester.enterText(
        find.byKey(const Key('source-location')),
        'http://tv.example/get.php?username=io&password=segreta',
      );
      await tester.pump();
      await checkAccessible(tester, 'link Xtream riconosciuto');
      await tester.tap(find.byKey(const Key('use-xtream')));
      await tester.pump();
      expect(find.byKey(const Key('source-password')), findsOneWidget);
      await tester.tap(find.text('Cambia tipo'));
      await wait(tester, 5);
      await tester.tap(find.byKey(const Key('source-type-link')));
      await wait(tester, 5);
      // Credentials and sharing link recognised while typing.
      await tester.enterText(
        find.byKey(const Key('source-location')),
        'http://io:segreta@h.example/lista.m3u',
      );
      await tester.pump();
      expect(find.byKey(const Key('add-source-notice')), findsOneWidget);
      expect(find.textContaining('portachiavi e non'), findsOneWidget);
      expect(
        find.textContaining('segreta'),
        findsOneWidget,
        reason: 'only in the field',
      );
      await checkAccessible(tester, 'avviso credenziali');
      await tester.enterText(
        find.byKey(const Key('source-location')),
        'https://www.dropbox.com/s/abc/lista.m3u?dl=0',
      );
      await tester.pump();
      expect(find.textContaining('Link di condivisione'), findsOneWidget);
      expect(find.textContaining('dl=1'), findsOneWidget);
      await tester.tap(find.text('Cambia tipo'));
      await wait(tester, 5);
      await tester.tap(find.byKey(const Key('source-type-server')));
      await wait(tester, 5);
      // Wrong address: error written, window still open.
      await tester.enterText(
        find.widgetWithText(TextField, 'Indirizzo del server'),
        'ftp://nas',
      );
      await tester.tap(find.text('Collega'));
      await wait(tester, 5);
      expect(find.text('Indirizzo del server non valido'), findsOneWidget);
      await checkAccessible(tester, 'collega un server');
      await tester.tap(find.text('Annulla'));
      await wait(tester, 5);

      await tester.tap(find.byTooltip('Pulizia doppioni (tutte le playlist)'));
      await wait(tester);
      await checkAccessible(tester, 'pulizia doppioni');

      expectNoProblems();
      await tester.pumpWidget(const SizedBox());
      lib.dispose();
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
  }

  testWidgets('keyboard and remote control', (tester) async {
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
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await wait(tester);

    // Letters are typed in the search without opening guide or full screen.
    await tester.tap(find.byType(TextField));
    await wait(tester, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await wait(tester, 3);
    expect(find.text('Adesso'), findsNothing, reason: 'guide closed');
    expect(find.text('Tutti i canali'), findsOneWidget);

    // Focus ring: it appears with the keyboard, not on touch.
    final ring = tester.state<FocusRingState>(find.byType(FocusRing));
    await tester.tap(find.text('Uno HD'));
    await wait(tester, 2);
    expect(ring.rect, isNull, reason: 'click: no ring');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await wait(tester, 2);
    expect(ring.rect, isNotNull);
    expect(ring.rect!.height, lessThan(200));

    // CH+ / CH- on the remote control.
    expect(engine.opened.last, 'http://flussi.example/uno-hd');
    await tester.sendKeyEvent(LogicalKeyboardKey.channelUp);
    await wait(tester, 2);
    expect(engine.opened.last, 'http://flussi.example/due');
    await tester.sendKeyEvent(LogicalKeyboardKey.channelDown);
    await wait(
      tester,
      4,
    ); // two quick steps: the second one opens when they end
    expect(engine.opened.last, 'http://flussi.example/uno-hd');

    // Reordering without dragging: the arrows of each row.
    await tester.tap(find.text('Generalisti'));
    await wait(tester, 2);
    await tester.tap(find.byTooltip('Modifica ordine'));
    await wait(tester, 2);
    await tester.tap(find.byTooltip('Sposta giù Uno HD'));
    await wait(tester, 3);
    expect(lib.visibleChannels.map((c) => c.name), ['Due', 'Uno HD']);

    await tester.pumpWidget(const SizedBox());
    playback.dispose();
    lib.dispose();
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });

  testWidgets('text enlarged to 200% without cuts', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final t = (await tester.runAsync(testBackend))!;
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
    await tester.runAsync(() async {
      await lib.addSource(name: 'Prova', location: t.playlistFile.path);
      await lib.createFavoriteList('Sera');
      await lib.createFavoriteList('Sport');
    });
    await wait(tester);
    await tester.tap(find.text('Due'));
    engine.ready();
    await wait(tester);
    await tester.tap(find.text('Generalisti'));
    await wait(tester, 2);
    await tester.tap(find.byTooltip('Modifica ordine'));
    await wait(tester, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await wait(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(tester, 5);
    await tester.tap(find.byTooltip('Playlist'));
    await wait(tester);
    await tester.tap(find.text('Prova'));
    await wait(tester);
    for (final tab in ['Panoramica', 'Contenuto', 'Statistiche', 'Salute']) {
      final f = find.widgetWithText(Tab, tab);
      await tester.ensureVisible(f);
      await tester.tap(f);
      await wait(tester);
    }
    // "Overflow" errors make the test fail by themselves.

    await tester.pumpWidget(const SizedBox());
    playback.dispose();
    lib.dispose();
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });
}
