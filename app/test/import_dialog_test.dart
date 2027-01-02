// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/ui/import_dialog.dart';

void main() {
  void large(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('choice of groups: exclusion and confirmation', (tester) async {
    large(tester);
    final playlist = LoadedPlaylist(
      const PlaylistSource(
        id: 'a',
        name: 'A',
        kind: SourceKind.url,
        location: 'http://a',
      ),
      M3uDocument.parseString(
        '#EXTM3U\n'
        '#EXTINF:-1 group-title="Italia | Sport",Sport 1\nhttp://a/1\n'
        '#EXTINF:-1 group-title="Italia | News",News 1\nhttp://a/2\n'
        '#EXTINF:-1 group-title="Musica",Radio\nhttp://a/3\n',
      ),
    );
    final preview = ImportPreview.of(
      playlist,
      const LibraryBuilder().build(const []),
    );
    SourceFilter? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportChoiceDialog(
            preview: preview,
            isNew: true,
            onConfirm: (f) async => chosen = f,
          ),
        ),
      ),
    );
    expect(find.text('Importa 3'), findsOneWidget);

    // Excludes "Italia", then turns only "Italia › Sport" back on.
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('Importa 1'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await tester.pump();
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    expect(find.text('Importa 2'), findsOneWidget);

    await tester.tap(find.text('Importa 2'));
    await tester.pump();
    const sep = GroupNode.pathKeySeparator;
    expect(chosen!.excludedGroups, {'italia${sep}news'});
    expect(chosen!.knownGroups, hasLength(4));
  });

  testWidgets('not saved: it says so and can be closed', (tester) async {
    final playlist = LoadedPlaylist(
      const PlaylistSource(
        id: 'a',
        name: 'A',
        kind: SourceKind.url,
        location: 'http://a',
      ),
      M3uDocument.parseString(
        '#EXTM3U\n#EXTINF:-1 group-title="Musica",Radio\nhttp://a/3\n',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportChoiceDialog(
            preview: ImportPreview.of(
              playlist,
              const LibraryBuilder().build(const []),
            ),
            isNew: true,
            onConfirm: (f) async => throw StateError('disk full'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Importa 1'));
    await tester.pumpAndSettle();
    expect(find.text('Non salvato: riprova'), findsOneWidget);
    final cancel = find.widgetWithText(TextButton, 'Non importare');
    expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
  });

  testWidgets('huge list: search, only these, range with Shift', (
    tester,
  ) async {
    large(tester);
    final playlist = LoadedPlaylist(
      const PlaylistSource(
        id: 'a',
        name: 'A',
        kind: SourceKind.url,
        location: 'http://a',
      ),
      M3uDocument.parseString(
        [
          '#EXTM3U',
          for (var i = 0; i < 3000; i++)
            '#EXTINF:-1 group-title="${i.isEven ? 'IT' : 'FR'} '
                'Gruppo $i",Canale $i\nhttp://a/$i',
          '',
        ].join('\n'),
      ),
    );
    SourceFilter? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportChoiceDialog(
            preview: ImportPreview.of(
              playlist,
              const LibraryBuilder().build(const []),
            ),
            onConfirm: (f) async => chosen = f,
          ),
        ),
      ),
    );
    expect(find.text('Importa 3000'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('import-search')), 'it grup');
    await tester.pump();
    await tester.tap(find.byKey(const Key('import-only')));
    await tester.pump();
    expect(find.text('Importa 1500'), findsOneWidget);

    await tester.tap(find.byTooltip('Svuota la ricerca'));
    await tester.tap(find.byKey(const Key('import-none')));
    await tester.pump();
    expect(find.text('Importa 0'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).at(0));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.byType(Checkbox).at(4));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.text('Importa 5'), findsOneWidget);

    await tester.tap(find.byKey(const Key('import-invert')));
    await tester.pump();
    await tester.tap(find.text('Importa 2995'));
    await tester.pump();
    expect(chosen!.excludedGroups, hasLength(5));
    expect(tester.takeException(), isNull);
  });
}
