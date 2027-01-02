// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/family_view.dart';
import 'package:palinsestra/src/ui/import_dialog.dart';
import 'package:palinsestra/src/ui/playlist_manager.dart';
import 'package:palinsestra/src/ui/source_history.dart';
import 'package:storage_core/language.dart';

import 'helpers.dart';

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<LibraryController> setUpLibrary(WidgetTester tester) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    await tester.runAsync(() async {
      await lib.addSource(name: 'A', location: t.playlistFile.path);
      await lib.addSource(name: 'B', location: t.playlistFile.path);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    return lib;
  }

  testWidgets('wide screen: list and detail side by side', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);

    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    expect(find.text('Scegli una playlist dall\'elenco.'), findsOneWidget);

    await tester.tap(find.text('A'));
    await settle(tester);
    expect(find.text('Panoramica'), findsOneWidget);
    expect(find.text('Molto simile a "B"'), findsOneWidget);
    expect(find.text('Crea una figlia'), findsOneWidget);

    // Priority with the buttons (from the remote control too).
    await tester.tap(find.byTooltip('Meno priorità').first);
    await settle(tester);
    expect(lib.sources.map((s) => s.name), ['B', 'A']);

    Future<void> openTab(String name) async {
      await tester.ensureVisible(find.text(name));
      await tester.pump();
      await tester.tap(find.text(name));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await settle(tester);
    }

    Future<void> animate() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await settle(tester);
    }

    // Profiles: save the active playlists and find them in the menu.
    await tester.tap(find.byKey(const Key('profile-menu')));
    await animate();
    await tester.tap(find.text('Salva le playlist attive come profilo…'));
    await animate();
    await tester.enterText(find.byKey(const Key('profile-name')), 'Casa');
    await tester.tap(find.text('OK'));
    await animate();
    await tester.tap(find.byKey(const Key('profile-menu')));
    await animate();
    expect(find.text('Casa (2)'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await animate();

    await openTab('Statistiche');
    expect(find.text('Completezza dei dati'), findsOneWidget);
    expect(find.textContaining('in libreria'), findsWidgets);

    await openTab('Impostazioni');
    expect(find.text('Aggiornamento automatico'), findsOneWidget);

    // Automatic rules: new rule from the window.
    await openTab('Regole');
    expect(find.textContaining('Nessuna regola'), findsOneWidget);
    await tester.tap(find.text('Aggiungi regola'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('rule-pattern')), 'zzz');
    await tester.pump();
    expect(find.text('Nessun gruppo corrisponde, per ora'), findsOneWidget);
    await tester.tap(find.text('Salva'));
    await settle(tester);
    expect(
      find.text('Nascondi i gruppi il cui nome contiene "zzz"'),
      findsOneWidget,
    );

    // EPG coverage: no guide loaded here.
    await openTab('Guida');
    expect(find.text('Nessuna guida EPG caricata'), findsOneWidget);
    expect(find.textContaining('canali ha la guida'), findsOneWidget);

    // Stream health: it only starts by hand.
    await openTab('Salute');
    expect(find.text('Controllo lento, solo a mano'), findsOneWidget);
    expect(find.text('Ancora nessun controllo.'), findsOneWidget);
    expect(find.textContaining('Controlla '), findsOneWidget);

    // ... and the previous version is in the history.
    await openTab('Cronologia');
    await tester.tap(find.byKey(const Key('history-settings')));
    await animate();
    expect(find.textContaining('Regole automatiche'), findsWidgets);
    final a = lib.sources.firstWhere((s) => s.name == 'A').id;
    final all = await tester.runAsync(
      () => lib.versions(HistoryScope.playlist, a),
    );
    await tester.tap(find.byKey(Key('version-${all!.last.id}')));
    await animate();
    expect(find.text('regola automatica'), findsOneWidget);
    await tester.tap(find.byKey(const Key('version-restore')));
    await animate();
    expect(find.textContaining('Versione ripristinata'), findsOneWidget);
    expect(await tester.runAsync(() => lib.sourceRules(a)), isEmpty);
    await tester.tap(find.byType(CloseButton));
    await animate();

    // Family: a child mixing A and B appears under both.
    await openTab('Famiglia');
    expect(find.textContaining('Nessuna figlia'), findsOneWidget);
    await tester.tap(find.byKey(const Key('create-child')));
    await animate();
    final b = lib.sources.firstWhere((s) => s.name == 'B');
    await tester.tap(find.byKey(Key('child-parent-${b.id}')));
    await tester.pump();
    expect(find.text('Mix: B + A'), findsOneWidget);
    await tester.tap(find.byKey(const Key('child-create')));
    await animate();
    expect(lib.family, hasLength(1));
    expect(find.text('Mix: B + A'), findsWidgets);
    expect(find.textContaining('anche da: '), findsWidgets);
    expect(find.textContaining('derivata'), findsWidgets);
  });

  test('the rules are described in the language of the app', () {
    String en(MatchMode mode) => withLanguage(
      'en',
      () => describeRule(
        SourceRule(action: RuleAction.hideGroup, pattern: 'x', mode: mode),
      ),
    );
    expect(en(MatchMode.contains), 'Hide the groups whose name contains "x"');
    expect(en(MatchMode.equals), 'Hide the groups whose name is "x"');
  });

  group('settings of a playlist', () {
    Finder field(String label) =>
        find.ancestor(of: find.text(label), matching: find.byType(TextField));

    Future<LibraryController> openSettings(
      WidgetTester tester,
      String name,
    ) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final lib = await setUpLibrary(tester);
      await tester.runAsync(
        () => lib.createDerived(
          name: 'Mia',
          parents: [ParentLink(lib.sources.first.id)],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: PlaylistManagerPage(library: lib)),
      );
      await settle(tester);
      await tester.tap(find.text(name).first);
      await settle(tester);
      await tester.ensureVisible(find.text('Impostazioni'));
      await tester.pump();
      await tester.tap(find.text('Impostazioni'));
      await tester.pumpAndSettle();
      return lib;
    }

    testWidgets('a child can be renamed', (tester) async {
      final lib = await openSettings(tester, 'Mia');
      expect(field('Percorso del file'), findsNothing);
      await tester.enterText(field('Nome'), 'Serate');
      await tester.tap(find.text('Salva'));
      await settle(tester);
      expect(lib.sources.map((s) => s.name), contains('Serate'));
    });

    testWidgets('what is being typed survives a change made elsewhere', (
      tester,
    ) async {
      final lib = await openSettings(tester, 'A');
      await tester.enterText(field('Percorso del file'), '/nuova.m3u');
      await tester.runAsync(
        () => lib.editSource(
          lib.sources.first.copyWith(name: 'Da fuori', priority: 1),
        ),
      );
      await settle(tester);
      expect(find.text('/nuova.m3u'), findsOneWidget);
      // What nobody is typing follows.
      expect(
        tester.widget<TextField>(field('Nome')).controller!.text,
        'Da fuori',
      );
    });

    testWidgets('not saved: it says so and can be tried again', (tester) async {
      final lib = await openSettings(tester, 'A');
      await tester.enterText(field('Percorso del file'), '');
      await tester.tap(find.text('Salva'));
      await tester.pump();
      expect(find.text('Scrivi il percorso del file'), findsOneWidget);
      await tester.enterText(field('Percorso del file'), '/nuova.m3u');
      await tester.runAsync(lib.backend.close);
      await tester.tap(find.text('Salva'));
      await settle(tester);
      expect(find.text('Non salvato: riprova'), findsOneWidget);
      expect(find.text('/nuova.m3u'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Salva'))
            .onPressed,
        isNotNull,
      );
    });
  });

  testWidgets('Contents: two presses, one window; gone meanwhile, no error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);
    Widget page(Widget body) => MaterialApp(home: Scaffold(body: body));
    await tester.pumpWidget(
      page(SourceDetail(library: lib, source: lib.sources.first)),
    );
    await settle(tester);
    await tester.tap(find.text('Contenuto'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester);
    final choose = find.text('Scegli gruppi e canali');
    await tester.tap(choose);
    await tester.tap(choose);
    await settle(tester);
    expect(find.byType(ImportChoiceDialog), findsOneWidget);
    await tester.pumpWidget(page(const Text('deleted elsewhere')));
    await tester.pump();
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turns off and deletes several playlists', (tester) async {
    final lib = await setUpLibrary(tester);
    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    Future<void> act(String button, {bool sure = false}) async {
      await tester.tap(find.byKey(const Key('playlists-several')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleziona tutto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      if (sure) await tester.tap(find.byKey(const Key('several-confirm')));
      await settle(tester);
    }

    await act('Spegni (2)');
    expect(lib.sources.map((s) => s.enabled), [false, false]);
    await act('Elimina (2)', sure: true);
    expect(lib.sources, isEmpty);
  });

  testWidgets('phone: list, then full-page detail', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);

    var managed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistManagerPage(library: lib, onManage: () => managed++),
      ),
    );
    await settle(tester);
    expect(find.text('Panoramica'), findsNothing);
    // On phones there is no File menu: the LCN numbers are reached from here.
    await tester.tap(find.text('Numeri LCN, canali e impostazioni'));
    expect(managed, 1);
    await tester.tap(find.text('B'));
    await settle(tester);
    expect(find.text('Panoramica'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'B'), findsOneWidget);
  });

  testWidgets('phone: child to approve, Family tab', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);
    final a = lib.sources.first;
    await tester.runAsync(
      () => lib.createDerived(
        name: 'Scelta',
        parents: [ParentLink(a.id, newChannels: NewChannels.review)],
      ),
    );
    final n = lib.family.values.single.pending.length;
    expect(n, greaterThan(0));

    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    // The child appears indented under its parent.
    expect(find.text('Scelta'), findsOneWidget);
    await tester.tap(find.text('Scelta'));
    await settle(tester);
    await tester.ensureVisible(find.text('Famiglia'));
    await tester.tap(find.text('Famiglia'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester);
    expect(find.text('Da approvare ($n)'), findsOneWidget);
    expect(find.text('Approva il gruppo'), findsWidgets);
    await tester.tap(find.byKey(const Key('pending-all-approve')));
    await settle(tester);
    expect(lib.family.values.single.pending, isEmpty);
    expect(lib.family.values.single.entries, n);
    expect(find.textContaining('Da approvare'), findsNothing);
  });

  testWidgets('phone: editor of a child', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);
    final a = lib.sources.first;
    await tester.runAsync(
      () => lib.createDerived(name: 'Mia', parents: [ParentLink(a.id)]),
    );
    final id = lib.family.keys.single;
    Future<List<String>> titles() async => [
      for (final r in (await tester.runAsync(() => lib.editorView(id)))!.rows)
        r.title,
    ];
    final before = await titles();
    expect(before.first, 'Uno HD');

    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    // The originals cannot be edited: there is the button to create a child.
    await tester.tap(find.text('A').first);
    await settle(tester);
    await tester.ensureVisible(find.text('Editor'));
    await tester.tap(find.text('Editor'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester);
    expect(find.byKey(const Key('editor-create-child')), findsOneWidget);
    await tester.pageBack();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester);

    await tester.tap(find.text('Mia'));
    await settle(tester);
    await tester.ensureVisible(find.text('Editor'));
    await tester.tap(find.text('Editor'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester);
    expect(
      find.text('${before.length} di ${before.length} canali'),
      findsOneWidget,
    );

    // Case-insensitive search.
    await tester.enterText(find.byKey(const Key('editor-search')), 'radio');
    await settle(tester);
    expect(find.text('1 di ${before.length} canali'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('editor-search')), '');
    await settle(tester);

    // Editing the name from the full-screen dialog.
    await tester.tap(find.byKey(const Key('editor-row-0')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('entry-title')), 'Uno');
    await tester.enterText(find.byKey(const Key('entry-title')), 'Uno Nuovo');
    await tester.tap(find.byKey(const Key('entry-save')));
    await settle(tester);
    expect((await titles()).first, 'Uno Nuovo');
    expect(find.text('Uno Nuovo'), findsOneWidget);

    // Down with the button, then undo twice and redo once.
    await tester.tap(find.byKey(const Key('editor-down-0')));
    await settle(tester);
    expect((await titles()).take(2), [before[1], 'Uno Nuovo']);
    await tester.tap(find.byKey(const Key('editor-undo')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('editor-undo')));
    await settle(tester);
    expect(await titles(), before);
    await tester.tap(find.byKey(const Key('editor-redo')));
    await settle(tester);
    expect((await titles()).first, 'Uno Nuovo');

    // New channel: name and address are mandatory.
    await tester.tap(find.byKey(const Key('editor-add')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('entry-save')));
    await settle(tester);
    expect(find.text('Obbligatorio'), findsNWidgets(2));
    await tester.enterText(find.byKey(const Key('entry-title')), 'Mio');
    await tester.enterText(
      find.byKey(const Key('entry-url')),
      'http://127.0.0.1:9/mio',
    );
    await tester.tap(find.byKey(const Key('entry-save')));
    await settle(tester);
    expect((await titles()).last, 'Mio');
    await tester.ensureVisible(
      find.byKey(const Key('editor-filter-autonomous')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('editor-filter-autonomous')));
    await settle(tester);
    expect(find.text('1 di ${before.length + 1} canali'), findsOneWidget);

    Future<void> tapKey(String k) async {
      if (find.byKey(Key(k)).evaluate().isEmpty) {
        // Outside the built part of the list: back to the top.
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, 3000),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        await settle(tester);
      }
      await tester.ensureVisible(find.byKey(Key(k)));
      await tester.pump();
      await tester.tap(find.byKey(Key(k)));
      await settle(tester);
      // Lets animations finish (a closing dialog covers the list).
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<List<EditorRow>> rows() async =>
        (await tester.runAsync(() => lib.editorView(id)))!.rows;

    // In bulk: group on the two chosen ones.
    await tapKey('editor-filter-all');
    await tapKey('editor-select-0');
    await tapKey('editor-select-1');
    expect(find.textContaining('2 scelti'), findsOneWidget);
    await tapKey('editor-bulk');
    await tapKey('bulk-group');
    await tester.enterText(find.byKey(const Key('bulk-group')), 'Preferiti');
    await tapKey('bulk-ok');
    expect(
      [for (final r in (await rows()).take(3)) r.group],
      ['Preferiti', 'Preferiti', isNot('Preferiti')],
    );

    // Find and replace on all the visible ones, case-insensitive.
    await tapKey('editor-select-0');
    await tapKey('editor-select-1');
    await tapKey('editor-bulk');
    await tapKey('bulk-find');
    await tester.enterText(find.byKey(const Key('bulk-find')), 'UNO');
    await tester.enterText(find.byKey(const Key('bulk-replace')), 'One');
    await tapKey('bulk-ok');
    expect((await titles()).take(2), ['One Nuovo', 'One']);
    // A second time it changes nothing and there is nothing more to undo.
    await tapKey('editor-bulk');
    await tapKey('bulk-find');
    await tester.enterText(find.byKey(const Key('bulk-find')), 'UNO');
    await tapKey('bulk-ok');
    expect(find.text('Nessun canale cambiato'), findsOneWidget);

    // Validator: a duplicated entry is a duplicate.
    await tapKey('editor-menu-0');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Duplica'));
    await settle(tester);
    await tapKey('editor-filter-problems');
    expect(find.textContaining('Doppione: stesso stream'), findsOneWidget);
    expect(find.textContaining('Nessuna guida caricata'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor tools: text, versions, guide, export', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);
    final a = lib.sources.first;
    await tester.runAsync(
      () => lib.createDerived(name: 'Mia', parents: [ParentLink(a.id)]),
    );
    final id = lib.family.keys.single;
    Future<List<String>> titles() async => [
      for (final r in (await tester.runAsync(() => lib.editorView(id)))!.rows)
        r.title,
    ];
    final before = await titles();

    Future<void> animate() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await settle(tester);
    }

    Future<void> tool(String key) async {
      await tester.tap(find.byKey(const Key('editor-tools')));
      await animate();
      await tester.tap(find.byKey(Key(key)));
      await animate();
    }

    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    await tester.tap(find.text('Mia'));
    await settle(tester);
    await tester.tap(find.text('Editor'));
    await animate();

    // Raw view: the text changed by hand becomes the child.
    await tool('tool-raw');
    final field = find.byKey(const Key('raw-text'));
    final text = tester.widget<TextField>(field).controller!.text;
    expect(text, contains(',Due'));
    await tester.enterText(field, text.replaceFirst(',Due', ',Due Mia'));
    await tester.tap(find.byKey(const Key('raw-apply')));
    await animate();
    expect(await titles(), [
      for (final t in before) t == 'Due' ? 'Due Mia' : t,
    ]);

    // Versions: there is the one from before the text; restoring it goes back.
    await tool('tool-versions');
    final versions = await tester.runAsync(
      () => lib.versions(HistoryScope.editor, id),
    );
    expect(versions!.first.title, 'Modifica del testo');
    await tester.tap(find.byKey(Key('version-${versions[1].id}')));
    await animate();
    expect(find.textContaining('Da allora: '), findsOneWidget);
    expect(find.text('nome: «Due» → «Due Mia»'), findsOneWidget);
    await tester.tap(find.byKey(const Key('version-name')));
    await animate();
    await tester.enterText(
      find.byKey(const Key('version-name-field')),
      'Quella buona',
    );
    await tester.tap(find.byKey(const Key('version-name-save')));
    await animate();
    expect(find.text('Quella buona'), findsWidgets);
    await tester.tap(find.byKey(const Key('version-view-channels')));
    await animate();
    expect(find.text('Due'), findsOneWidget);
    await tester.tap(find.byKey(const Key('version-restore')));
    await animate();
    expect(find.textContaining('Ripristinata la versione'), findsWidgets);
    expect(await titles(), before);
    await tester.tap(find.byType(CloseButton));
    await animate();

    // Guide: without a loaded guide there is nothing to suggest.
    await tool('tool-guide');
    expect(find.textContaining('Nessuna proposta'), findsOneWidget);
    await tester.tap(find.text('Chiudi'));
    await animate();

    // Export: without credentials by default, with them only on request.
    await tool('tool-export');
    await animate();
    expect(find.text('Includi le credenziali'), findsOneWidget);
    expect(find.textContaining('metto "xxx"'), findsOneWidget);
    final out = await tester.runAsync(() async {
      final clean = await lib.exportList(id, seen: false);
      final full = await lib.exportList(id, credentials: true);
      expect(clean!.secrets, greaterThan(0));
      return (clean.text, full!.text);
    });
    expect(out!.$1, isNot(contains('password=pw')));
    expect(out.$1, contains('password=xxx'));
    expect(out.$2, contains('password=pw'));
    // Format: menu with an explanation that follows the choice.
    expect(find.textContaining('Con tutto ciò che'), findsOneWidget);
    await tester.tap(find.byKey(const Key('export-format')));
    await animate();
    await tester.tap(find.text('JSON').last);
    await animate();
    expect(find.text('Per script e altri programmi.'), findsOneWidget);
    // With credentials the notice changes.
    await tester.ensureVisible(find.byKey(const Key('export-credentials')));
    await tester.tap(find.byKey(const Key('export-credentials')));
    await animate();
    expect(find.textContaining('tieni il file'), findsOneWidget);
    await tester.tap(find.text('Chiudi'));
    await animate();

    // Quick fix of the duplicates, then Ctrl+Z and Ctrl+Y from the keyboard.
    await tester.runAsync(
      () => lib.editDerived(id, 'Duplica', (s) => s.duplicateEntry(0)),
    );
    await animate();
    expect((await titles()).length, before.length + 1);
    await tester.ensureVisible(find.byKey(const Key('editor-filter-problems')));
    await animate();
    await tester.tap(find.byKey(const Key('editor-filter-problems')));
    await animate();
    await tester.tap(find.byKey(const Key('fix-duplicates')));
    await animate();
    expect(await titles(), before);
    Future<void> keys(List<LogicalKeyboardKey> ks) async {
      for (final k in ks) {
        await tester.sendKeyDownEvent(k);
      }
      for (final k in ks.reversed) {
        await tester.sendKeyUpEvent(k);
      }
      await animate();
    }

    // The focus goes to the view (outside text fields).
    Focus.of(tester.element(find.byKey(const Key('editor-add'))))
        .requestFocus();
    await tester.pump();
    await keys([LogicalKeyboardKey.control, LogicalKeyboardKey.keyZ]);
    expect((await titles()).length, before.length + 1);
    await keys([LogicalKeyboardKey.control, LogicalKeyboardKey.keyY]);
    expect(await titles(), before);
    // Ctrl+F leads to the search.
    await keys([LogicalKeyboardKey.control, LogicalKeyboardKey.keyF]);
    final search = tester.widget<TextField>(
      find.byKey(const Key('editor-search')),
    );
    expect(search.focusNode!.hasFocus, isTrue);

    // An original playlist cannot be edited but can be exported.
    await tester.tap(find.text(a.name).first);
    await animate();
    await tester.tap(find.text('Editor'));
    await animate();
    await tester.tap(find.byKey(const Key('editor-export-original')));
    await animate();
    await animate();
    expect(find.text('Includi le credenziali'), findsOneWidget);
    final orig = await tester.runAsync(() => lib.exportDerived(a.id));
    expect(orig, contains('password=xxx'));
    expect(tester.takeException(), isNull);
  });

  test('family tree: children indented under each parent', () {
    PlaylistSource src(String id, [SourceKind k = SourceKind.file]) =>
        PlaylistSource(id: id, name: id.toUpperCase(), kind: k, location: '');
    final rows = familyTree(
      [
        src('a'),
        src('b'),
        src('m', SourceKind.derived),
        src('n', SourceKind.derived),
        src('o', SourceKind.derived),
      ],
      {
        'm': {'a', 'b'},
        'n': {'m'},
        'o': {'gone'},
      },
    );
    expect(
      [for (final r in rows) '${'  ' * r.depth}${r.source.id}'],
      ['a', '  m', '    n', 'b', '  m', '    n', 'o'],
    );
    expect(rows[1].alsoFrom, ['B']);
    expect(rows[4].alsoFrom, ['A']);
    expect(
      [for (final r in rows) r.first],
      [true, true, true, true, false, false, true],
    );
    expect(defaultChildName(['A', 'B']), 'Mix: A + B');
    expect(defaultChildName(['A']), 'Copia di A');
  });

  test('adaptive update: description and next check', () {
    const h = Duration(hours: 1);
    const s = PlaylistSource(
      id: 'u',
      name: 'U',
      kind: SourceKind.url,
      location: 'http://h/p.m3u',
      refreshInterval: Duration(hours: 12),
    );
    final at = DateTime.utc(2026, 12, 19, 8);
    expect(describeRefresh(s, null), 'ogni 12 ore, adattivo');
    final calm = SourceStatus(
      checkedAt: at,
      nextInterval: const Duration(hours: 27),
      unchanged: 3,
    );
    expect(
      describeRefresh(s, calm),
      'ogni 12 ore, adattivo: ora ogni 27 ore (non cambia da 3 controlli)',
    );
    expect(nextCheckOf(s, calm), at.add(h * 27));
    final busy = SourceStatus(
      checkedAt: at,
      nextInterval: const Duration(hours: 4, minutes: 30),
    );
    expect(
      describeRefresh(s, busy),
      'ogni 12 ore, adattivo: ora ogni circa 5 ore (cambia spesso)',
    );
    final fixed = s.copyWith(adaptive: false);
    expect(describeRefresh(fixed, calm), 'ogni 12 ore');
    expect(nextCheckOf(fixed, calm), at.add(h * 12));
    expect(
      describeRefresh(s.copyWith(kind: SourceKind.file), calm),
      'ogni 12 ore',
    );
  });
}
