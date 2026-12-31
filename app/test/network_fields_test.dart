// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/network_fields.dart';

void main() {
  testWidgets('network: proxy and User-Agent are saved only if valid', (
    tester,
  ) async {
    final settings = AppSettings();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: NetworkFields(settings: settings)),
        ),
      ),
    );
    final proxy = find.byKey(const Key('settings-proxy'));
    await tester.enterText(proxy, 'http://casa.example:3128/');
    expect(settings.proxy, 'casa.example:3128');
    await tester.enterText(proxy, 'casa.example');
    await tester.pump();
    expect(find.textContaining('Scrivi indirizzo e porta'), findsOneWidget);
    expect(settings.proxy, 'casa.example:3128', reason: 'the valid one stays');
    await tester.enterText(proxy, '');
    expect(settings.proxy, isNull);
    final agent = find.byKey(const Key('settings-user-agent'));
    await tester.enterText(agent, 'Televisione/1.0');
    expect(settings.network.userAgent, 'Televisione/1.0');
    await tester.enterText(agent, 'perché');
    await tester.pump();
    expect(settings.userAgent, 'Televisione/1.0');
    await tester.enterText(agent, ' ');
    expect(settings.network.userAgent, 'Palinsestra');
    expect(AppSettings.fromJson(settings.shared()).network.proxy, isNull);
  });
}
