// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/playlist_manager.dart';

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

  testWidgets('schermo largo: elenco e dettaglio affiancati', (tester) async {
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
    expect(find.textContaining('separata'), findsOneWidget);

    // Priorità con i pulsanti (anche da telecomando).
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

    await openTab('Impostazioni');
    expect(find.text('Aggiornamento automatico'), findsOneWidget);

    // Regole automatiche: nuova regola dalla finestra.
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

    // Copertura EPG: qui nessuna guida caricata.
    await openTab('Guida');
    expect(find.text('Nessuna guida EPG caricata'), findsOneWidget);
    expect(find.textContaining('canali ha la guida'), findsOneWidget);

    // Salute degli stream: si avvia solo a mano.
    await openTab('Salute');
    expect(find.text('Controllo lento, solo a mano'), findsOneWidget);
    expect(find.text('Ancora nessun controllo.'), findsOneWidget);
    expect(find.textContaining('Controlla '), findsOneWidget);

    // ... e la versione precedente è in cronologia.
    await openTab('Cronologia');
    expect(find.text('Prima di: Regole automatiche'), findsOneWidget);
    await tester.tap(find.text('Ripristina'));
    await settle(tester);
    expect(find.textContaining('Scelte riportate'), findsOneWidget);
  });

  testWidgets('telefono: elenco, poi dettaglio a tutta pagina', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = await setUpLibrary(tester);

    await tester.pumpWidget(
      MaterialApp(home: PlaylistManagerPage(library: lib)),
    );
    await settle(tester);
    expect(find.text('Panoramica'), findsNothing);
    await tester.tap(find.text('B'));
    await settle(tester);
    expect(find.text('Panoramica'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'B'), findsOneWidget);
  });
}
