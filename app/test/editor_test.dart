// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart' show Backend;
// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/duplicates_page.dart';
import 'package:palinsestra/src/ui/editor_rows.dart';
import 'package:palinsestra/src/ui/editor_tools.dart';
import 'package:palinsestra/src/ui/editor_view.dart';
import 'package:palinsestra/src/ui/playlist_manager.dart';
import 'package:palinsestra/src/ui/source_history.dart';
import 'package:palinsestra/src/ui/version_history_page.dart';
import 'package:storage_core/language.dart';

import 'helpers.dart';

/// The editor of a child playlist, also while its parents are updated.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  String m3u(List<String> names) => [
    '#EXTM3U',
    for (final n in names) '#EXTINF:-1 group-title="G",$n\nhttp://f.example/$n',
    '',
  ].join('\n');

  /// Two parents (A1 A2 A3, B1 B2 B3) and a child that follows both.
  Future<({LibraryController lib, String id, File a, String sourceA})>
  setUpChild(
    WidgetTester tester, {
    LibraryController Function(Backend backend) library = LibraryController.new,
  }) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = library(t.backend);
    final a = File('${t.dir.path}/a.m3u')
      ..writeAsStringSync(m3u(['A1', 'A2', 'A3']));
    final b = File('${t.dir.path}/b.m3u')
      ..writeAsStringSync(m3u(['B1', 'B2', 'B3']));
    late String sourceA;
    await tester.runAsync(() async {
      sourceA = await lib.addSource(name: 'Alfa', location: a.path);
      final sourceB = await lib.addSource(name: 'Beta', location: b.path);
      await lib.createDerived(
        name: 'Mia',
        parents: [ParentLink(sourceA), ParentLink(sourceB)],
      );
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    return (lib: lib, id: lib.family.keys.single, a: a, sourceA: sourceA);
  }

  Future<List<String>> titles(
    WidgetTester tester,
    LibraryController lib,
    String id,
  ) async => [
    for (final r in (await tester.runAsync(() => lib.editorView(id)))!.rows)
      r.title,
  ];

  Future<void> openEditor(WidgetTester tester, LibraryController lib) async {
    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    await tester.tap(find.text('Mia').first);
    await settle(tester);
    await tester.tap(find.text('Editor'));
    await settle(tester);
  }

  PlaylistSource childOf(LibraryController lib, String id) =>
      lib.sources.firstWhere((s) => s.id == id);

  /// [page] above another one, where Back leads.
  Future<void> openPage(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => page),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  testWidgets('English: "Delete" in the row menu deletes the channel', (
    tester,
  ) async {
    final was = systemLanguage;
    addTearDown(() => systemLanguage = was);
    systemLanguage = 'en';
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    await tester.tap(find.byKey(const Key('editor-menu-0')));
    await settle(tester);
    await tester.tap(find.text('Delete').last);
    await settle(tester);
    expect(await titles(tester, s.lib, s.id), isNot(contains('A1')));
  });

  testWidgets('a parent update must not move the choice to other channels', (
    tester,
  ) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    final before = await titles(tester, s.lib, s.id);
    final b1 = before.indexOf('B1'), b2 = before.indexOf('B2');
    await tester.tap(find.byKey(Key('editor-select-$b1')));
    await settle(tester);
    await tester.tap(find.byKey(Key('editor-select-$b2')));
    await settle(tester);
    // The provider of the first parent adds two channels: normal update.
    s.a.writeAsStringSync(m3u(['A1', 'A2', 'A3', 'A4', 'A5']));
    await tester.runAsync(() => s.lib.refreshNow(sourceId: s.sourceA));
    await settle(tester);
    await tester.tap(find.byKey(const Key('editor-bulk')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('bulk-delete')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('bulk-delete-confirm')));
    await settle(tester);
    expect(await titles(tester, s.lib, s.id), [
      'A1',
      'A2',
      'A3',
      'A4',
      'A5',
      'B3',
    ]);
  });

  testWidgets('an update while the channel dialog is open', (tester) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    final before = await titles(tester, s.lib, s.id);
    await tester.tap(find.byKey(Key('editor-row-${before.indexOf('B1')}')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('entry-title')), 'Mio canale');
    s.a.writeAsStringSync(m3u(['A1', 'A2', 'A3', 'A4', 'A5']));
    await tester.runAsync(() => s.lib.refreshNow(sourceId: s.sourceA));
    await settle(tester);
    await tester.tap(find.byKey(const Key('entry-save')));
    await settle(tester);
    expect(await titles(tester, s.lib, s.id), [
      ...['A1', 'A2', 'A3', 'A4', 'A5'],
      ...['Mio canale', 'B2', 'B3'],
    ]);
  });

  testWidgets('two quick presses on "down" move the channel by two', (
    tester,
  ) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    await tester.tap(find.byKey(const Key('editor-down-0')));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.byKey(const Key('editor-down-0')));
    await settle(tester);
    final now = await titles(tester, s.lib, s.id);
    expect(now.take(3), ['A2', 'A3', 'A1']);
  });

  testWidgets('an update while the menu of a channel is open', (tester) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    final before = await titles(tester, s.lib, s.id);
    await tester.tap(find.byKey(Key('editor-menu-${before.indexOf('B1')}')));
    await settle(tester);
    s.a.writeAsStringSync(m3u(['A1', 'A2', 'A3', 'A4', 'A5']));
    await tester.runAsync(() => s.lib.refreshNow(sourceId: s.sourceA));
    await settle(tester);
    await tester.tap(find.text('Elimina').last);
    await settle(tester);
    expect(await titles(tester, s.lib, s.id), [
      ...['A1', 'A2', 'A3', 'A4', 'A5'],
      ...['B2', 'B3'],
    ]);
  });

  testWidgets('the edited channels stay ticked, and a second Delete on a '
      'channel already gone says so', (tester) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    await tester.tap(find.byKey(const Key('editor-select-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('editor-down-1')));
    await settle(tester);
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('editor-select-2'))).value,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('editor-menu-0')));
    await settle(tester);
    // Gone meanwhile, for example from the history.
    await tester.runAsync(
      () => s.lib.editDerived(s.id, 'x', (d) => d.removeEntries({0})),
    );
    await settle(tester);
    await tester.tap(find.text('Elimina').last);
    await settle(tester);
    expect(await titles(tester, s.lib, s.id), ['A3', 'A2', 'B1', 'B2', 'B3']);
    expect(find.textContaining('Non è cambiato niente'), findsOneWidget);
  });

  testWidgets('"Delete" shows at once, also while a silent server keeps the '
      'round of downloads open', (tester) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    final open = <Socket>[];
    final silent = (await tester.runAsync(() async {
      final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final asked = Completer<void>();
      silent.listen((c) {
        open.add(c);
        c.listen((_) {
          if (!asked.isCompleted) asked.complete();
        }, onError: (Object _) {});
      });
      unawaited(
        s.lib
            .addSource(
              name: 'Muta',
              location: 'http://127.0.0.1:${silent.port}/lista.m3u',
            )
            .catchError((Object _) => ''),
      );
      await asked.future;
      return silent;
    }))!;
    addTearDown(
      () => tester.runAsync(() async {
        for (final c in open) {
          c.destroy();
        }
        await silent.close();
      }),
    );
    for (final gone in ['A1', 'A2']) {
      await tester.tap(find.byKey(const Key('editor-menu-0')));
      await settle(tester);
      await tester.tap(find.text('Elimina').last);
      await settle(tester);
      expect(find.text(gone), findsNothing);
    }
    expect(await titles(tester, s.lib, s.id), ['A3', 'B1', 'B2', 'B3']);
  });

  EditorRow row(int i, String title, String url, [String? parent = 'p']) =>
      EditorRow(
        index: i,
        title: title,
        url: url,
        fields: const {},
        parentId: parent,
      );

  test('rows are followed by parent, name and address', () {
    final old = [row(0, 'A', 'u1'), row(1, 'B', 'u2'), row(2, 'B', 'u2')];
    // Another one in between, and the address of B changed.
    final now = [
      row(0, 'N', 'u0'),
      row(1, 'A', 'u9'),
      row(2, 'A', 'u1', 'q'),
      row(3, 'B', 'u2'),
    ];
    final at = followRows(old, now);
    expect([at(0), at(1), at(2)], [1, 3, null]);
    // The names changed here: everything in its place.
    final renamed = [
      row(0, 'X A', 'u1'),
      row(1, 'X B', 'u2'),
      row(2, 'X B', 'u2'),
    ];
    final same = followRows(old, renamed);
    expect([same(0), same(1), same(2)], [0, 1, 2]);
  });

  testWidgets('raw text applied after an update keeps the new channels', (
    tester,
  ) async {
    final s = await setUpChild(tester);
    await openPage(tester, RawTextPage(s.lib, childOf(s.lib, s.id)));
    final field = find.byKey(const Key('raw-text'));
    final text = tester.widget<TextField>(field).controller!.text;
    await tester.enterText(field, text.replaceFirst(',B1', ',B1 mio'));
    s.a.writeAsStringSync(m3u(['A1', 'A2', 'A3', 'A4', 'A5']));
    await tester.runAsync(() => s.lib.refreshNow(sourceId: s.sourceA));
    await settle(tester);
    expect(await titles(tester, s.lib, s.id), contains('A4'));
    await tester.tap(find.byKey(const Key('raw-apply')));
    await settle(tester);
    // Nothing is thrown away without asking.
    expect(find.textContaining('la playlist è cambiata'), findsOneWidget);
    expect(await titles(tester, s.lib, s.id), containsAll(['A4', 'B1']));
    await tester.tap(find.byKey(const Key('raw-anyway')));
    await settle(tester);
    expect(find.byType(RawTextPage), findsNothing);
    await tester.runAsync(() => s.lib.refreshNow());
    await settle(tester);
    expect(
      await titles(tester, s.lib, s.id),
      containsAll(['A4', 'A5', 'B1 mio']),
    );
  });

  testWidgets('Back asks before throwing away the text, if it changed', (
    tester,
  ) async {
    final s = await setUpChild(tester);
    final page = RawTextPage(s.lib, childOf(s.lib, s.id));
    await openPage(tester, page);
    await back(tester);
    expect(find.byType(RawTextPage), findsNothing);
    await openPage(tester, page);
    await tester.enterText(find.byKey(const Key('raw-text')), 'mio');
    await back(tester);
    await tester.tap(find.text('Continua a scrivere'));
    await settle(tester);
    expect(find.text('mio'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await settle(tester);
    await tester.tap(find.byKey(const Key('leave-anyway')));
    await settle(tester);
    expect(find.byType(RawTextPage), findsNothing);
  });

  testWidgets('a click outside asks before throwing away a new channel, if '
      'something was typed', (tester) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    await tester.tap(find.byKey(const Key('editor-add')));
    await settle(tester);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    expect(find.byKey(const Key('entry-title')), findsNothing);
    await tester.tap(find.byKey(const Key('editor-add')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('entry-title')), 'Mio');
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    await tester.tap(find.text('Continua a scrivere'));
    await settle(tester);
    expect(find.text('Mio'), findsOneWidget);
    await back(tester);
    await tester.tap(find.byKey(const Key('leave-anyway')));
    await settle(tester);
    expect(find.byKey(const Key('entry-title')), findsNothing);
  });

  testWidgets('a long text is changed through a file', (tester) async {
    final windows = _Windows();
    final was = FileSelectorPlatform.instance;
    addTearDown(() => FileSelectorPlatform.instance = was);
    FileSelectorPlatform.instance = windows;
    final s = await setUpChild(tester);
    final long = 'x' * 1000;
    s.a.writeAsStringSync(
      m3u(['A1', for (var i = 0; i < 300; i++) 'L$i$long']),
    );
    await tester.runAsync(() => s.lib.refreshNow(sourceId: s.sourceA));
    await openPage(tester, RawTextPage(s.lib, childOf(s.lib, s.id)));
    expect(find.byType(TextField), findsNothing);
    final file = File('${s.a.parent.path}/testo.m3u');
    windows.path = file.path;
    await tester.tap(find.byKey(const Key('raw-to-file')));
    await settle(tester);
    final text = file.readAsStringSync();
    expect(text, contains('http://f.example/B3'));
    file.writeAsStringSync('#EXTM3U\n');
    await tester.tap(find.byKey(const Key('raw-from-file')));
    await settle(tester);
    expect(find.textContaining('non ci sono canali'), findsOneWidget);
    file.writeAsStringSync(text.replaceFirst(',B1', ',B1 mio'));
    await tester.tap(find.byKey(const Key('raw-from-file')));
    await settle(tester);
    final page = find.byType(RawTextPage);
    await tester.tap(find.byKey(const Key('raw-file-confirm')));
    await settle(tester);
    for (var i = 0; i < 10 && page.evaluate().isNotEmpty; i++) {
      await settle(tester);
    }
    expect(page, findsNothing);
    expect(await titles(tester, s.lib, s.id), contains('B1 mio'));
  });

  testWidgets('the guide match falls on the channels seen, and a double click '
      'closes only its window', (tester) async {
    final s = await setUpChild(tester, library: _WithGuide.new);
    await openPage(tester, PlaylistManagerPage(library: s.lib));
    await tester.tap(find.text('Mia').first);
    await settle(tester);
    await tester.tap(find.text('Editor'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('editor-tools')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('tool-guide')));
    await settle(tester);
    s.a.writeAsStringSync(m3u(['A1', 'A2', 'A3', 'A4', 'A5']));
    await tester.runAsync(() => s.lib.refreshNow(sourceId: s.sourceA));
    await settle(tester);
    await tester.tap(find.byKey(const Key('guide-apply')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('guide-apply')), warnIfMissed: false);
    await settle(tester);
    expect(find.byKey(const Key('guide-apply')), findsNothing);
    expect(find.byType(PlaylistManagerPage), findsOneWidget);
    final rows = (await tester.runAsync(() => s.lib.editorView(s.id)))!.rows;
    expect(
      [
        for (final r in rows)
          if (r.fields['attr:tvg-id'] == 'B1.it') r.title,
      ],
      ['B1'],
    );
  });

  testWidgets('archives that do not answer: the pages say so and try again', (
    tester,
  ) async {
    final s = await setUpChild(tester);
    final child = childOf(s.lib, s.id);
    await tester.runAsync(s.lib.backend.close);
    for (final page in <Widget>[
      Scaffold(
        body: EditorView(library: s.lib, source: child),
      ),
      RawTextPage(s.lib, child),
      Scaffold(
        body: RulesEditor(library: s.lib, sourceId: s.sourceA),
      ),
      DuplicatesPage(library: s.lib),
      Scaffold(body: HiddenList(library: s.lib)),
      VersionHistoryPage(
        library: s.lib,
        scope: HistoryScope.editor,
        source: child,
      ),
    ]) {
      await openPage(tester, page);
      expect(find.textContaining('Lettura non riuscita'), findsOneWidget);
      await tester.tap(find.text('Riprova'));
      await settle(tester);
      expect(find.textContaining('Lettura non riuscita'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a double click on "Apply" closes only the text page', (
    tester,
  ) async {
    final s = await setUpChild(tester);
    await openEditor(tester, s.lib);
    // The manager is normally above the home page.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistManagerPage(library: s.lib),
                ),
              ),
              child: const Text('home'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('home'));
    await settle(tester);
    await tester.tap(find.text('Mia').first);
    await settle(tester);
    await tester.tap(find.text('Editor'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('editor-tools')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('tool-raw')));
    await settle(tester);
    final field = find.byKey(const Key('raw-text'));
    final text = tester.widget<TextField>(field).controller!.text;
    await tester.enterText(field, text.replaceFirst(',B1', ',B1 mio'));
    await tester.tap(find.byKey(const Key('raw-apply')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('raw-apply')));
    await settle(tester);
    expect(find.byType(RawTextPage), findsNothing);
    expect(find.byType(PlaylistManagerPage), findsOneWidget);
  });
}

/// The system's windows: they answer with [path].
class _Windows extends FileSelectorPlatform {
  String path = '';

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation(path);

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile(path);
}

/// With a guide that knows B1.
class _WithGuide extends LibraryController {
  _WithGuide(super.backend);

  @override
  Future<List<TvgSuggestion>> tvgSuggestions(String id) async => [
    for (final r in (await editorView(id))!.rows)
      if (r.title == 'B1')
        TvgSuggestion(
          index: r.index,
          title: r.title,
          current: null,
          id: 'B1.it',
          name: 'B1',
          score: 1,
        ),
  ];
}
