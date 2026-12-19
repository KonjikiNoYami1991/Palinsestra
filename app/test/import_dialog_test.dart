// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/ui/import_dialog.dart';

void main() {
  testWidgets('scelta dei gruppi: esclusione e conferma', (tester) async {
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

    // Esclude "Italia", poi riaccende solo "Italia › Sport".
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
}
