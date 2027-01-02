// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/stats_view.dart';

/// It fails the first time, then it has no playlist.
class _Library implements LibraryController {
  var asked = 0;

  @override
  Future<PlaylistStats?> sourceStats(String id) async =>
      asked++ == 0 ? throw StateError('database is locked') : null;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('an error is not "not loaded yet", and can be tried again', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatsView(library: _Library(), sourceId: 'a'),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Non riesco a leggere le statistiche'), findsOneWidget);
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(
      find.text('La playlist non è ancora stata caricata'),
      findsOneWidget,
    );
  });
}
