// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/ui/recording_health_view.dart';
import 'package:palinsestra/src/ui/theme.dart';
import 'package:stream_core/stream_core.dart';

void main() {
  testWidgets('salute di una registrazione: scritta, anche col testo grande', (
    tester,
  ) async {
    final start = DateTime.now().subtract(const Duration(minutes: 10));
    final r = Recording(
      id: '1',
      channelId: 'c',
      channel: 'Uno',
      title: 'Film',
      start: start,
      stop: start.add(const Duration(hours: 1)),
      state: RecordingState.recording,
    );
    for (var i = 0; i <= 300; i += 2) {
      r.health.received(1000000, start.add(Duration(seconds: i)));
    }
    r.health.received(1, start.add(const Duration(seconds: 345)), broken: true);
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        theme: palinsestraTheme(Brightness.dark),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SizedBox(
              width: 320,
              child: RecordingHealthView(recording: r, free: 3600 * 500000),
            ),
          ),
        ),
      ),
    );
    await show();
    final text = tester.widget<Text>(find.byType(Text)).data!;
    expect(text, startsWith('Molti problemi · media 4,0 Mbit/s'));
    expect(text, contains('1 interruzione, 45 s persi'));
    expect(text, contains('spazio per circa'));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    r.paused = true;
    await show();
    expect(find.textContaining('In pausa'), findsOneWidget);
  });
}
