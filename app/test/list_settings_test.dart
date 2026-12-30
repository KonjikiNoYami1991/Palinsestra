// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/ui/device_lists_page.dart';

typedef _Json = Map<String, Object?>;

/// Un dispositivo finto: ricorda che cosa gli si chiede.
class _Device {
  _Device({this.full = true});

  final bool full;
  final sent = <(String, _Json)>[];
  _Json settings = {
    'every': 720,
    'adaptive': true,
    'agent': '',
    'login': true,
    'updated': 1700000000000,
    'checked': 1700000000000,
    'fresh': true,
    'rules': <Object?>[],
    'guides': [
      {'name': 'Dalla playlist Casa', 'mine': false},
      {'name': 'Mia', 'mine': true},
    ],
  };

  Future<_Json> call(String path, [_Json? data]) async {
    if (path == 'export') {
      final full = data!['credentials'] == true;
      return {
        'name': 'Casa',
        'count': 1,
        'secrets': 1,
        'text': '#EXTM3U\n#EXTINF:-1,Uno\nhttp://h/${full ? 'pw' : 'xxx'}/1\n',
      };
    }
    if (path == 'settings') return settings;
    if (path == 'groups') {
      return {
        'total': 1,
        'of': 1,
        'items': [
          {'key': 'Italia', 'name': 'Italia', 'count': 1, 'shown': true},
        ],
      };
    }
    if (path == 'channels') {
      return {
        'total': 1,
        'of': 1,
        'items': [
          {'key': 'rai1', 'name': 'Rai 1', 'number': 1, 'shown': true},
        ],
      };
    }
    if (path != 'state') sent.add((path, data!));
    if (path == 'edit') settings = {...settings, ...data!};
    if (path == 'rules') settings = {...settings, 'rules': data!['rules']};
    return {
      'loading': false,
      if (full) ...{'settings': true, 'export': true},
      'lists': [
        {
          'id': 'a',
          'name': 'Casa',
          'type': 'm3u',
          'enabled': true,
          'count': 1,
          'sort': 'list',
        },
      ],
    };
  }
}

void main() {
  /// Lascia sparire il messaggio in basso, porta la riga a metà e la tocca.
  Future<void> reachRow(WidgetTester tester, Finder row) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(row, 100);
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
  }

  Future<void> open(WidgetTester tester, _Device device) async {
    // Un telefono piccolo, coi caratteri ingranditi.
    tester.view
      ..physicalSize = const Size(360, 720)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        home: DeviceListsPage(call: device.call, name: 'TV'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casa'));
    await tester.pumpAndSettle();
  }

  testWidgets('esporta su file una playlist di un altro dispositivo', (
    tester,
  ) async {
    await open(tester, _Device());
    await tester.tap(find.byTooltip('Altre impostazioni'));
    await tester.pumpAndSettle();
    await reachRow(tester, find.text('Esporta su file'));
    await tester.pumpAndSettle();
    expect(find.text('Esporta «Casa»'), findsOneWidget);
    expect(find.textContaining('metto "xxx"'), findsOneWidget);
    // Le proprie modifiche ci sono sempre: qui non si sceglie.
    expect(find.byKey(const Key('export-seen')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('export-credentials')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('export-credentials')));
    await tester.pumpAndSettle();
    expect(find.textContaining('tieni il file'), findsOneWidget);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.tap(find.byKey(const Key('export-copy')));
    await tester.pumpAndSettle();
    expect(copied, contains('http://h/pw/1'));
  });

  testWidgets('impostazioni di una playlist di un altro dispositivo', (
    tester,
  ) async {
    final device = _Device();
    await open(tester, device);
    await tester.tap(find.byTooltip('Aggiorna adesso'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$1, 'refresh');
    expect(device.sent.last.$2['id'], 'a');

    await tester.tap(find.byTooltip('Altre impostazioni'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ogni 12 ore'), findsOneWidget);
    await tester.tap(find.text('Aggiornamento automatico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ogni 6 ore'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$2, {'id': 'a', 'every': 360});
    expect(find.textContaining('Ogni 6 ore'), findsOneWidget);

    await tester.tap(find.text('Mostra da soli i gruppi nuovi'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$2, {'id': 'a', 'fresh': false});

    await reachRow(tester, find.text('User-Agent'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ask-text')), 'Prova/1');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$2, {'id': 'a', 'agent': 'Prova/1'});

    // Una password vuota non cancella quella salvata.
    final before = device.sent.length;
    await reachRow(tester, find.text('Accesso: Password'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(device.sent, hasLength(before));

    await reachRow(tester, find.text('Regole'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi una regola'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rule-pattern')), 'XXX');
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$1, 'rules');
    expect((device.sent.last.$2['rules']! as List).single, {
      'action': 'hideGroup',
      'mode': 'contains',
      'pattern': 'XXX',
    });
    await tester.tap(find.textContaining('XXX'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spegni'));
    await tester.pumpAndSettle();
    expect(find.text('Spenta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('numero e interruttore di un canale', (tester) async {
    final device = _Device();
    await open(tester, device);
    await tester.tap(find.text('Italia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sposta e altre scelte: Rai 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Numero…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ask-text')), '501');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(device.sent.last.$1, 'number');
    expect(
      device.sent.last.$2,

      isA<_Json>()
          .having((d) => d['number'], 'numero', 501)
          .having((d) => d['key'], 'canale', 'rai1')
          .having((d) => d['group'], 'gruppo', 'Italia'),
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(device.sent.last.$1, 'show');
    expect(device.sent.last.$2['shown'], isFalse);
  });

  testWidgets('un dispositivo più vecchio non ha le voci nuove', (
    tester,
  ) async {
    await open(tester, _Device(full: false));
    expect(find.byTooltip('Modifica'), findsOneWidget);
    expect(find.byTooltip('Altre impostazioni'), findsNothing);
    expect(find.byTooltip('Aggiorna adesso'), findsNothing);
  });
}
