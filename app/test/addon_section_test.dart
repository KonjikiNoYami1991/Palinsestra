// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/ui/addon_section.dart';

class _Addon implements WltvAddon {
  WltvAddonStatus status = WltvAddonStatus(
    installed: '1.2.14, hotfix 8',
    previous: '1.2.14, hotfix 7',
    checkedAt: DateTime(2027, 1, 1, 18, 5),
  );
  WltvException? broken;
  final calls = <String>[];

  @override
  Future<WltvAddonStatus> addonStatus() async => status;

  @override
  Future<WltvAddonStatus> updateAddon() async {
    calls.add('update');
    if (broken case final e?) throw e;
    return status = WltvAddonStatus(
      installed: '1.2.14, hotfix 8',
      previous: '1.2.14, hotfix 7',
      checkedAt: DateTime(2027, 1, 1, 18, 5),
    );
  }

  @override
  Future<WltvAddonStatus> rollbackAddon() async {
    calls.add('rollback');
    return status = WltvAddonStatus(
      installed: status.previous,
      skipped: status.installed,
      checkedAt: status.checkedAt,
    );
  }
}

void main() {
  Future<_Addon> open(WidgetTester tester) async {
    final addon = _Addon();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: AddonSection(addon: addon)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return addon;
  }

  testWidgets('version, last check, back and forth', (tester) async {
    final addon = await open(tester);
    expect(find.text('Versione installata: 1.2.14, hotfix 8'), findsOneWidget);
    expect(
      find.text('Ultimo controllo: 01/01/2027, 18:05, riuscito'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('addon-rollback')));
    await tester.pumpAndSettle();
    expect(addon.calls, isEmpty); // it asks first
    await tester.tap(find.byKey(const Key('addon-rollback-yes')));
    await tester.pumpAndSettle();
    expect(find.text('Versione installata: 1.2.14, hotfix 7'), findsOneWidget);
    expect(find.byKey(const Key('addon-skipped')), findsOneWidget);
    expect(find.byKey(const Key('addon-rollback')), findsNothing);

    await tester.tap(find.byKey(const Key('addon-update')));
    await tester.pumpAndSettle();
    expect(addon.calls, ['rollback', 'update']);
    expect(find.text('✓ Aggiornato: 1.2.14, hotfix 8.'), findsOneWidget);
    expect(find.byKey(const Key('addon-skipped')), findsNothing);
  });

  testWidgets('failed check', (tester) async {
    final addon = await open(tester);
    addon
      ..broken = const WltvException('update_failed', 'Non si è scaricato')
      ..status = WltvAddonStatus(
        installed: '1.2.14, hotfix 8',
        checkedAt: DateTime(2027, 1, 1, 19),
        error: 'MD5',
      );
    await tester.tap(find.byKey(const Key('addon-update')));
    await tester.pumpAndSettle();
    expect(find.text('Non si è scaricato'), findsOneWidget);
    expect(find.textContaining('19:00, non riuscito (MD5)'), findsOneWidget);
    expect(find.text('Versione installata: 1.2.14, hotfix 8'), findsOneWidget);
  });
}
