// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart' show TitleMatch;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/rule_dialog.dart';

import 'helpers.dart';

/// Lets network and isolates work until [done] is true.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 150 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(done(), isTrue);
}

void main() {
  setUp(() => HttpOverrides.global = null);

  testWidgets('rule window: hidden groups are named neither among the channels '
      'nor in the preview', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-id="uno.it" group-title="Italia",Uno\nhttp://127.0.0.1:9/1.ts\n'
      '#EXTINF:-1 tvg-id="due.it" group-title="Adulti",Notte\nhttp://127.0.0.1:9/2.ts\n',
    );
    final now = DateTime.now().toUtc();
    await tester.runAsync(
      () => t.backend.run(
        importXmltv(
          xmltv([
            ('uno.it', now.add(const Duration(hours: 2)), 'Tg 1'),
            ('due.it', now.add(const Duration(hours: 3)), 'Tg di notte'),
          ]),
        ),
      ),
    );
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    final parental = ParentalControl();
    await tester.runAsync(() => parental.setPin('2468'));
    lib.setVisibilityFilter(
      channel: parental.hides,
      group: parental.hidesGroup,
    );
    final recorder = (await tester.runAsync(
      () => LocalRecorder.start(
        library: lib,
        settings: AppSettings(),
        root: t.dir.path,
        directory: '${t.dir.path}/video',
        free: (_) async => 1 << 50,
      ),
    ))!;
    addTearDown(
      () => tester.runAsync(() async {
        await recorder.close();
        parental.dispose();
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showRuleDialog(context, recorder),
              child: const Text('apri'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rule-text')), 'tg');
    await tester.ensureVisible(find.byKey(const Key('rule-preview')));
    await tester.tap(find.byKey(const Key('rule-preview')));
    await _until(
      tester,
      () => find.textContaining('Tg 1').evaluate().isNotEmpty,
    );
    expect(find.textContaining('Tg di notte'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('rule-places')));
    await tester.tap(find.byKey(const Key('rule-places')));
    await tester.pumpAndSettle();
    expect(find.text('Gruppo: Italia'), findsOneWidget);
    expect(find.text('Gruppo: Adulti'), findsNothing);
    expect(find.text('Notte'), findsNothing);

    // The chosen one goes on top; while searching the order stays.
    await tester.tap(find.text('Uno'));
    await tester.pump();
    List<String> names() => [
      for (final w in tester.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      ))
        if (w.secondary != null) (w.title! as Text).data!,
    ];
    expect(names(), ['Uno', 'Gruppo: Italia']);
    await tester.enterText(find.byKey(const Key('places-search')), 'a');
    await tester.pump();
    expect(names(), ['Gruppo: Italia']);
    await tester.enterText(find.byKey(const Key('places-search')), '');
    await tester.pump();
    expect(names(), ['Uno', 'Gruppo: Italia']);
  });

  testWidgets('rule window: the few things first, the rest opens; rules '
      'travel in a file', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-id="uno.it" group-title="Italia",Uno\nhttp://127.0.0.1:9/1.ts\n'
      '#EXTINF:-1 tvg-id="due.it" group-title="Sport",Due\nhttp://127.0.0.1:9/2.ts\n',
    );
    final now = DateTime.now().toUtc();
    DateTime at(int h) => now.add(Duration(hours: h));
    await tester.runAsync(
      () => t.backend.run(
        importXmltv(
          xmltv([
            ('uno.it', at(2), 'Tg 1'),
            ('uno.it', at(3), 'Tg sport'),
            ('uno.it', at(4), 'Altro'),
            ('due.it', at(2), 'Tg 2'),
            ('due.it', at(3), 'Fine'),
          ]),
        ),
      ),
    );
    final lib = LibraryController(t.backend);
    final settings = AppSettings()..recordingsDir = '${t.dir.path}/rec';
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    final recorder = (await tester.runAsync(
      () => LocalRecorder.start(
        library: lib,
        settings: settings,
        root: t.dir.path,
        directory: '${t.dir.path}/video',
        free: (_) async => 100 * 1000 * 1000 * 1000,
      ),
    ))!;
    addTearDown(
      () => tester.runAsync(() async {
        await recorder.close();
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showRuleDialog(context, recorder),
              child: const Text('apri'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    // The advanced part is closed: no folder field in sight.
    expect(find.text('Opzioni avanzate'), findsOneWidget);
    expect(find.byKey(const Key('rule-folder')).hitTestable(), findsNothing);
    expect(find.text('Su tutti i canali'), findsOneWidget);

    // An expression that cannot be read is explained, nothing is saved.
    await tester.enterText(find.byKey(const Key('rule-text')), '(tg');
    await tester.tap(find.byType(DropdownMenu<TitleMatch>));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Corrisponde a un'espressione regolare").last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rule-save')));
    await tester.pump();
    expect(find.textContaining('parentesi'), findsOneWidget);
    expect(recorder.rules, isEmpty);
    await tester.enterText(find.byKey(const Key('rule-text')), r'^tg \d$');

    // Only the group Italia.
    await tester.tap(find.byKey(const Key('rule-places')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('places-search')), 'ital');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gruppo: Italia'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('places-done')));
    await tester.pumpAndSettle();
    expect(find.text('Gruppo: Italia'), findsOneWidget);

    await tester.ensureVisible(find.text('Opzioni avanzate'));
    await tester.tap(find.text('Opzioni avanzate'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rule-folder')), 'Tg: sera?');
    await tester.enterText(find.byKey(const Key('rule-file')), '{title}');
    await tester.enterText(find.byKey(const Key('rule-after')), '3');
    await tester.ensureVisible(find.byKey(const Key('rule-save')));
    await tester.tap(find.byKey(const Key('rule-save')));
    await _until(tester, () => recorder.rules.isNotEmpty);
    await _until(tester, () => recorder.all.isNotEmpty);

    final rule = recorder.rules.single;
    expect(rule.match, TitleMatch.regex);
    expect(rule.groups, [
      ['Italia'],
    ]);
    expect(rule.folder, 'Tg sera');
    expect(rule.after, 3);
    // "Tg 2" is on the other group, "Tg sport" does not match.
    final planned = recorder.all.single;
    expect(planned.title, 'Tg 1');
    expect(planned.subfolder, 'Tg sera');
    expect(planned.after, const Duration(minutes: 3));
    // The channel is off: it is known straight away, not at its hour.
    await _until(tester, () => planned.checked != null);
    expect(planned.notice, contains('non si apre'));

    // Out to a file and back.
    final text = recorder.exportRules();
    await tester.runAsync(() => recorder.removeRule(rule.id));
    expect(recorder.all, isEmpty);
    expect(await tester.runAsync(() => recorder.importRules(text)), 1);
    expect(recorder.rules.single.toJson(), rule.toJson());
    final refused = await tester.runAsync(() async {
      try {
        await recorder.importRules('{"rules": 3}');
        return false;
      } on FormatException {
        return true;
      }
    });
    expect(refused, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
