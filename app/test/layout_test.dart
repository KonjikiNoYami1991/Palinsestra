// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  for (final (label, size) in [
    ('telefono', const Size(400, 860)),
    ('mezzo schermo', const Size(800, 700)),
  ]) {
    testWidgets('finestra stretta ($label): gruppi nel cassetto', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = (await tester.runAsync(testBackend))!;
      final lib = LibraryController(t.backend);
      final playback = PlaybackController(FakeEngine());
      addTearDown(() async {
        await tester.runAsync(() async {
          await t.backend.close();
          t.dir.deleteSync(recursive: true);
        });
      });
      await tester.pumpWidget(
        PalinsestraApp(
          library: lib,
          playback: playback,
          video: (_) => const ColoredBox(color: Color(0xFF000000)),
          window: FakeWindow(),
        ),
      );
      await tester.runAsync(
        () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'niente sbordamenti');
      expect(find.text('Scegli un canale'), findsOneWidget);
      expect(find.text('Radio Tre'), findsOneWidget);
      expect(find.text('Musica'), findsNothing, reason: 'gruppi nascosti');

      await tester.tap(find.byKey(const Key('open-groups')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Musica'));
      await tester.pumpAndSettle();
      expect(lib.groupPath, ['Musica']);
      expect(find.byType(Drawer), findsNothing, reason: 'cassetto chiuso');
      expect(find.text('Due'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
