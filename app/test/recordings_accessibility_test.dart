// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Accessibility (WCAG 2.2 AA) of recordings, rules, guide search and video
// controls, in dark and light theme and with text at 200%.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/app_tools.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

Future<void> _wait(WidgetTester tester, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUp(() => HttpOverrides.global = null);

  for (final (mode, scale) in [
    (ThemeMode.dark, 1.0),
    (ThemeMode.light, 1.0),
    (ThemeMode.dark, 2.0),
  ]) {
    testWidgets('recordings and search (${mode.name}, text ×$scale)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final problems = <String>[];
      Future<void> check(String screen) async {
        expect(tester.takeException(), isNull, reason: screen);
        for (final g in [
          androidTapTargetGuideline,
          labeledTapTargetGuideline,
          textContrastGuideline,
        ]) {
          final r = await g.evaluate(tester);
          if (!r.passed) problems.add('$screen: ${r.reason}');
        }
      }

      final t = (await tester.runAsync(testBackend))!;
      final now = DateTime.now().toUtc();
      await tester.runAsync(
        () => t.backend.run(
          importXmltv(
            xmltv([
              ('due.it', now.subtract(const Duration(minutes: 20)), 'Tg'),
              ('due.it', now.add(const Duration(minutes: 40)), 'Film'),
              ('due.it', now.add(const Duration(minutes: 90)), 'Dopo'),
            ]),
          ),
        ),
      );
      String iso(int minutes) =>
          now.add(Duration(minutes: minutes)).toIso8601String();
      File('${t.dir.path}/prova.ts').writeAsStringSync('x' * 2000000);
      File('${t.dir.path}/recordings.json').writeAsStringSync(
        jsonEncode([
          for (final (id, state, error) in [
            ('1', 'scheduled', null),
            ('2', 'done', null),
            ('3', 'failed', 'La sorgente non risponde'),
          ])
            {
              'id': id,
              'channelId': 'x',
              'channel': 'Due',
              'title': 'Trasmissione $id',
              'autoTitle': false,
              'start': iso(id == '1' ? 600 : -90),
              'stop': iso(id == '1' ? 660 : -30),
              'state': state,
              'file': id == '2' ? 'prova.ts' : null,
              'error': error,
            },
        ]),
      );
      File('${t.dir.path}/record-rules.json').writeAsStringSync(
        jsonEncode({
          'rules': [
            {
              'id': 'r',
              'text': 'Telefilm',
              'days': [1, 2],
              'keep': 3,
            },
          ],
        }),
      );
      final lib = LibraryController(t.backend);
      final engine = FakeEngine()
        ..line = const Timeline(
          position: Duration(seconds: 100),
          start: Duration.zero,
          end: Duration(seconds: 200),
          live: true,
        );
      final playback = PlaybackController(engine);
      final settings = AppSettings(themeMode: mode)..infoBarSeconds = 0;
      final recorder = (await tester.runAsync(() async {
        await lib.addSource(name: 'Prova', location: t.playlistFile.path);
        return LocalRecorder.start(
          library: lib,
          settings: settings,
          root: t.dir.path,
          directory: t.dir.path,
          free: (_) async => 100 * 1000 * 1000 * 1000,
        );
      }))!;
      addTearDown(
        () => tester.runAsync(() async {
          await recorder.close();
          lib.dispose();
          await t.backend.close();
          t.dir.deleteSync(recursive: true);
        }),
      );
      await tester.pumpWidget(
        PalinsestraApp(
          library: lib,
          playback: playback,
          video: (_) => const ColoredBox(color: Colors.black),
          settings: settings,
          recorder: recorder,
          tools: AppTools(
            backup: (f) async => f,
            restore: (f) async {},
            quit: () async {},
            checkWorldLive: () async => null,
          ),
        ),
      );
      await _wait(tester);
      await tester.tap(find.text('Due'));
      await _wait(tester, 2);
      engine.ready();
      await _wait(tester, 3);
      await check('comandi del video');

      await tester.tap(find.byKey(const Key('player-record')));
      await _wait(tester, 4);
      await check('fino a quando registrare');
      await tester.tap(find.text('Annulla'));
      await _wait(tester, 4);

      await tester.tap(find.byKey(const Key('open-recordings')));
      await _wait(tester);
      // The failed one is told at the top, until it has been seen.
      const lost = '«Trasmissione 3» non è stata registrata';
      expect(find.text(lost), findsOneWidget);
      await check('avvisi');
      await tester.tap(find.byTooltip('Ho visto: $lost'));
      await _wait(tester, 4);
      expect(find.text(lost), findsNothing);
      expect(find.text('Trasmissione 2'), findsOneWidget);
      expect(find.text('Telefilm'), findsOneWidget);
      await check('registrazioni');
      await tester.ensureVisible(find.byTooltip('Elimina Trasmissione 2'));
      await _wait(tester, 2);
      await tester.tap(find.byTooltip('Elimina Trasmissione 2'));
      await _wait(tester, 4);
      await check('conferma');
      await tester.tap(find.text('Annulla'));
      await _wait(tester, 4);
      await tester.ensureVisible(find.text('Telefilm'));
      await _wait(tester, 2);
      await tester.tap(find.text('Telefilm'));
      await _wait(tester, 4);
      await check('regola');
      await tester.tap(find.text('Annulla'));
      await _wait(tester, 4);
      // Several together: the finished ones go, the scheduled one stays.
      await tester.tap(find.byKey(const Key('recordings-several')));
      await _wait(tester, 4);
      await tester.tap(find.text('Seleziona tutto'));
      await _wait(tester, 4);
      await check('più registrazioni');
      await tester.tap(find.text('Elimina (2)'));
      await _wait(tester, 4);
      expect(find.textContaining('Spazio liberato: 2 MB'), findsOneWidget);
      await check('conferma di più registrazioni');
      await tester.tap(find.byKey(const Key('several-confirm')));
      await _wait(tester);
      expect(recorder.all.map((r) => r.id), ['1']);
      expect(File('${t.dir.path}/prova.ts').existsSync(), isFalse);
      await tester.tap(find.byType(BackButton));
      await _wait(tester);

      await tester.tap(find.byTooltip('Guida (G)'));
      await _wait(tester);
      await tester.tap(find.byKey(const Key('open-guide-search')));
      await _wait(tester);
      await tester.enterText(find.byKey(const Key('guide-search')), 'film');
      await _wait(tester);
      await check('ricerca nella guida');
      await tester.tap(find.widgetWithText(ListTile, 'Film'));
      await _wait(tester, 5);
      expect(find.byKey(const Key('guide-record-local')), findsOneWidget);
      await check('programma');
      await tester.tap(find.text('Chiudi'));
      await _wait(tester, 4);
      await tester.tap(find.byType(BackButton));
      await _wait(tester);
      await tester.tap(find.byType(BackButton));
      await _wait(tester);

      await tester.tap(find.byTooltip('Impostazioni'));
      await _wait(tester, 4);
      for (final (section, key) in [
        ('recordings', 'settings-min-free'),
        ('backup', 'settings-worldlive'),
      ]) {
        final tile = find.byKey(Key('settings-section-$section'));
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await _wait(tester, 3);
        await tester.ensureVisible(find.byKey(Key(key)));
        await _wait(tester, 3);
        await check('impostazioni ($key)');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }
}
