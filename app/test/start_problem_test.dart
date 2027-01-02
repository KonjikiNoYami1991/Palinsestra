// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:palinsestra/src/ui/start_problem.dart';

void main() {
  testWidgets('a start that fails says why and offers to try again', (t) async {
    var retries = 0, closed = 0;
    await t.pumpWidget(
      StartProblem(
        error: StateError('Library archive from a newer version (99)'),
        folder: '/dati',
        onRetry: () => retries++,
        onClose: () => closed++,
      ),
    );
    expect(find.textContaining('newer version (99)'), findsOneWidget);
    expect(find.text('Cartella dei dati: /dati'), findsOneWidget);
    await t.tap(find.text('Riprova'));
    await t.tap(find.text('Chiudi'));
    expect((retries, closed), (1, 1));
  });
}
