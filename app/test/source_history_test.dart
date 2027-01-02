// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart' show Backend;
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/source_history.dart';
import 'package:palinsestra/src/ui/version_history_page.dart';
import 'package:storage_core/language.dart';

import 'helpers.dart';

/// The "Rules" and "History" tabs of a playlist.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<({LibraryController lib, Directory dir})> setUpLibrary(
    WidgetTester tester, [
    LibraryController Function(Backend backend) library = LibraryController.new,
  ]) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = library(t.backend);
    await tester.runAsync(() async {
      await lib.addSource(name: 'Alfa', location: t.playlistFile.path);
      await lib.addSource(name: 'Beta', location: t.playlistFile.path);
      await lib.createDerived(
        name: 'Mia',
        parents: [ParentLink(lib.sources.first.id)],
      );
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    return (lib: lib, dir: t.dir);
  }

  SourceRule hide(String pattern) =>
      SourceRule(action: RuleAction.hideGroup, pattern: pattern);

  Future<void> openRules(
    WidgetTester tester,
    LibraryController lib,
    String id,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RulesEditor(library: lib, sourceId: id),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('a rule added from another device while the tab is open', (
    tester,
  ) async {
    final s = await setUpLibrary(tester);
    final id = s.lib.sources.first.id;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RulesEditor(library: s.lib, sourceId: id),
        ),
      ),
    );
    await settle(tester);
    // The phone's page, or the synchronisation, adds a rule.
    await tester.runAsync(
      () => s.lib.setSourceRules(id, [
        const SourceRule(action: RuleAction.hideGroup, pattern: 'dal telefono'),
      ]),
    );
    await settle(tester);
    await tester.tap(find.text('Aggiungi regola'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('rule-pattern')), 'da qui');
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await settle(tester);
    final now = (await tester.runAsync(() => s.lib.sourceRules(id)))!;
    expect(now.map((r) => r.pattern), ['dal telefono', 'da qui']);
  });

  testWidgets('quick presses on a rule all count, and one removed elsewhere is '
      'not replaced by another', (tester) async {
    final s = await setUpLibrary(tester);
    final id = s.lib.sources.first.id;
    Future<List<String>> rules() async => [
      for (final r in (await tester.runAsync(() => s.lib.sourceRules(id)))!)
        r.pattern,
    ];
    await tester.runAsync(
      () => s.lib.setSourceRules(id, [hide('a'), hide('b'), hide('c')]),
    );
    await openRules(tester, s.lib, id);
    await tester.tap(find.byTooltip('Su').last);
    await tester.tap(find.byTooltip('Su').last);
    await settle(tester);
    expect(await rules(), ['c', 'a', 'b']);
    // Another device removes the first one while its window is open.
    await tester.tap(find.textContaining('"c"'));
    await settle(tester);
    await tester.runAsync(
      () => s.lib.setSourceRules(id, [hide('a'), hide('b')]),
    );
    await settle(tester);
    await tester.enterText(find.byKey(const Key('rule-pattern')), 'd');
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await settle(tester);
    expect(await rules(), ['a', 'b', 'd']);
  });

  testWidgets('a rule that cannot be saved says so', (tester) async {
    final s = await setUpLibrary(tester);
    final id = s.lib.sources.first.id;
    await openRules(tester, s.lib, id);
    await tester.runAsync(s.lib.backend.close);
    await tester.tap(find.text('Aggiungi regola'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('rule-pattern')), 'x');
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await settle(tester);
    expect(find.textContaining('Regole non salvate'), findsOneWidget);
    expect(find.textContaining('"x"'), findsNothing);
  });

  test('the rules are described in English too', () {
    final was = systemLanguage;
    addTearDown(() => systemLanguage = was);
    systemLanguage = 'en';
    expect(
      describeRule(hide('XXX')),
      'Hide the groups whose name contains "XXX"',
    );
    expect(
      describeRule(hide('XXX').copyWith(mode: MatchMode.equals)),
      'Hide the groups whose name is "XXX"',
    );
  });

  testWidgets('Back during a slow restore closes only the version', (
    tester,
  ) async {
    final s = await setUpLibrary(tester, _SlowRestore.new);
    tester.view.physicalSize = const Size(500, 1000); // A phone.
    final child = s.lib.family.keys.single;
    await tester.runAsync(
      () => s.lib.editDerived(child, 'x', _rename('Altro'), alone: true),
    );
    await settle(tester);
    final source = s.lib.sources.firstWhere((x) => x.id == child);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showVersionHistory(
                context,
                s.lib,
                HistoryScope.editor,
                source,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    final all = (await tester.runAsync(
      () => s.lib.versions(HistoryScope.editor, child),
    ))!;
    await tester.tap(find.byKey(Key('version-${all.last.id}')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('version-restore')));
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(VersionHistoryPage), findsOneWidget);
    (s.lib as _SlowRestore).go.complete();
    await settle(tester);
    await settle(tester);
    expect(find.byType(VersionHistoryPage), findsOneWidget);
  });
}

void Function(DerivedState) _rename(String title) =>
    (s) => s.editEntry(0, {'title': title});

/// A version is restored only after [go].
class _SlowRestore extends LibraryController {
  _SlowRestore(super.backend);

  final go = Completer<void>.sync();

  @override
  Future<String?> restoreVersion(
    HistoryScope scope,
    String? id,
    int version,
  ) async {
    await go.future;
    return super.restoreVersion(scope, id, version);
  }
}
