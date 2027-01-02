// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/ui/device_lists_page.dart';

typedef _Json = Map<String, Object?>;

/// A fake device: it remembers what it is asked.
class _Device {
  _Device({this.full = true});

  final bool full;

  /// How long saving the rules takes.
  Duration slow = Duration.zero;
  final sent = <(String, _Json)>[];
  _Json settings = {
    'every': 720,
    'adaptive': true,
    'agent': '',
    'login': true,
    'guideSources': true,
    'removeGuides': true,
    'updated': 1700000000000,
    'checked': 1700000000000,
    'fresh': true,
    'rules': <Object?>[],
    'guides': [
      {'name': 'Dalla playlist Casa', 'mine': false},
      {'name': 'Mia', 'mine': true},
      {'name': 'Altra', 'mine': true},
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
    if (path == 'guideSources') {
      return {
        'countries': [
          {
            'code': 'it',
            'name': 'Italia',
            'choices': [
              {'id': 'http://a/1', 'name': 'Base', 'added': false},
              {'id': 'http://a/2', 'name': 'Sport', 'added': false},
              {'id': 'http://a/3', 'name': 'Vecchia', 'added': true},
            ],
          },
        ],
      };
    }
    if (path == 'guideCheck') {
      expect(data!['ids'], hasLength(3));
      return {
        'states': {
          'http://a/1': {'ok': true, 'host': 'a', 'bytes': 1500000},
          'http://a/2': {'ok': false, 'why': 'HTTP 404'},
        },
      };
    }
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
    if (path == 'rules') await Future<void>.delayed(slow);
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
  /// Lets the message at the bottom disappear, brings the row halfway and taps
  /// it.
  Future<void> reachRow(WidgetTester tester, Finder row) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(row, 100);
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
  }

  Future<void> open(WidgetTester tester, _Device device) async {
    // A small phone, with enlarged characters.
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

  testWidgets('chooses the guides by country', (tester) async {
    final device = _Device();
    await open(tester, device);
    await tester.tap(find.byTooltip('Altre impostazioni'));
    await tester.pumpAndSettle();
    await reachRow(tester, find.text('Scegli una guida TV per Paese'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('guide-country')));
    await tester.tap(find.byKey(const Key('guide-country')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Italia').last);
    await tester.pumpAndSettle();
    expect(find.text('a · 1.5 MB'), findsOneWidget);
    expect(find.text('Ora non si può usare: HTTP 404'), findsOneWidget);
    expect(find.text('Già aggiunta'), findsOneWidget);
    // The dead one cannot be ticked.
    for (final name in ['Sport', 'Base']) {
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$1, 'guides');
    expect(device.sent.last.$2['pick'], ['http://a/1']);
  });

  testWidgets('removes several guides together', (tester) async {
    final device = _Device();
    await open(tester, device);
    await tester.tap(find.byTooltip('Altre impostazioni'));
    await tester.pumpAndSettle();
    await reachRow(tester, find.text('Togli più guide'));
    await tester.pumpAndSettle();
    expect(find.text('Dalla playlist Casa'), findsNothing);
    await tester.tap(find.text('Seleziona tutto'));
    await tester.pumpAndSettle();
    expect(find.text('Togli (2)'), findsOneWidget);
    await tester.tap(find.text('Mia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Togli (1)'));
    await tester.pumpAndSettle();
    expect(device.sent.last.$2['remove'], ['Altra']);
  });

  testWidgets('adding to another device: first what to import', (tester) async {
    final sent = <(String, _Json)>[];
    var pending = false, added = false, all = true;
    Future<_Json> call(String path, [_Json? data]) async {
      if (path != 'state') sent.add((path, data!));
      if (path == 'import') {
        if (data!['do'] == 'pick') all = data['on'] == true;
        return {
          'draft': 'd',
          'selected': all ? 300 : 0,
          'all': 300,
          'fresh': 300,
          'present': 0,
          'similar': 0,
          'skip': false,
          'new': true,
          'total': 300,
          'items': [
            for (var n = 0; n < 300 && n < (data['count']! as int); n++)
              {
                'row': 'g$n',
                'name': 'Gruppo $n',
                'depth': 0,
                'on': all,
                'picked': all ? 1 : 0,
                'count': 1,
                'open': false,
              },
          ],
        };
      }
      if (path == 'add') added = pending = true;
      if (path == 'choose') pending = false;
      return {
        'import': true,
        'lists': [
          if (added)
            {
              'id': 'n',
              'name': 'Nuova',
              'type': 'm3u',
              'enabled': true,
              'count': 300,
              if (pending) 'pending': true,
            },
        ],
      };
    }

    tester.view
      ..physicalSize = const Size(360, 720)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        home: DeviceListsPage(call: call, name: 'TV'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('device-list-url')),
      'http://x/l.m3u',
    );
    await tester.tap(find.text('Aggiungi'));
    await tester.pumpAndSettle();
    expect(sent.first.$2['choose'], true);
    expect(find.text('Importa 300 su 300'), findsOneWidget);
    await tester.tap(find.text('Nessuno'));
    await tester.pumpAndSettle();
    expect(find.text('Importa 0 su 300'), findsOneWidget);
    // Going down, the other rows arrive by themselves.
    await tester.scrollUntilVisible(
      find.text('Gruppo 250'),
      2000,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('import-save')));
    await tester.pumpAndSettle();
    expect(sent.last.$1, 'choose');
    expect(sent.last.$2, {'id': 'n', 'draft': 'd'});
    expect(find.text('Fatto, canali importati: 0'), findsOneWidget);
    expect(find.text('300 canali'), findsOneWidget);
  });

  testWidgets('hides groups and removes playlists together', (tester) async {
    final sent = <(String, _Json)>[];
    Future<_Json> call(String path, [_Json? data]) async {
      if (path == 'groups') {
        // Huge lists arrive in pieces.
        final from = data!['from'] as int? ?? 0;
        return {
          'total': 300,
          'of': 300,
          'items': [
            for (var n = from; n < 300 && n < from + 200; n++)
              {'key': 'g$n', 'name': 'Gruppo $n', 'count': 1, 'shown': n != 1},
          ],
        };
      }
      if (path != 'state') sent.add((path, data!));
      return {
        'several': true,
        'lists': [
          for (final id in ['Uno', 'Due', 'Tre'])
            {'id': id, 'name': id, 'type': 'm3u', 'enabled': id != 'Due'},
        ],
      };
    }

    tester.view
      ..physicalSize = const Size(700, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DeviceListsPage(call: call, name: 'TV'),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Finder box(String name) => find.widgetWithText(CheckboxListTile, name);
    final several = find.byKey(const Key('lists-several'));
    await tap(several);
    await tap(box('Seleziona tutto'));
    // Each command counts only the entries it is for.
    expect(find.text('Accendi (1)'), findsOneWidget);
    expect(find.text('Spegni (2)'), findsOneWidget);
    await tap(box('Tre'));
    await tap(find.text('Togli (2)'));
    expect(find.text('Togliere 2 playlist da TV?'), findsOneWidget);
    expect(find.textContaining('loro cronologia'), findsOneWidget);
    expect(sent, isEmpty);
    await tap(find.byKey(const Key('several-confirm')));
    expect(
      [for (final (path, data) in sent) (path, data['id'])],
      [('remove', 'Uno'), ('remove', 'Due')],
    );

    await tap(find.text('Uno'));
    await tap(several);
    await tap(box('Seleziona tutto'));
    expect(find.text('Mostra (1)'), findsOneWidget);
    expect(find.text('Nascondi (299)'), findsOneWidget);
    await tap(box('Seleziona tutto'));
    await tap(box('Gruppo 0'));
    await tap(box('Gruppo 2'));
    await tap(find.text('Nascondi (2)'));
    expect(sent.last.$1, 'show');
    expect(sent.last.$2['keys'], ['g0', 'g2']);
    expect(sent.last.$2['shown'], false);
  });

  testWidgets('exports to file a playlist of another device', (tester) async {
    await open(tester, _Device());
    await tester.tap(find.byTooltip('Altre impostazioni'));
    await tester.pumpAndSettle();
    await reachRow(tester, find.text('Esporta su file'));
    await tester.pumpAndSettle();
    expect(find.text('Esporta «Casa»'), findsOneWidget);
    expect(find.textContaining('metto "xxx"'), findsOneWidget);
    // One's own edits are always there: no choice here.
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

  testWidgets('settings of a playlist of another device', (tester) async {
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

    // An empty password does not erase the saved one.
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

  testWidgets('rules: those arrived from elsewhere stay, and so do those added '
      'while the previous one is being saved', (tester) async {
    final device = _Device()..slow = const Duration(seconds: 8);
    await open(tester, device);
    await tester.tap(find.byTooltip('Altre impostazioni'));
    await tester.pumpAndSettle();
    await reachRow(tester, find.text('Regole'));
    await tester.pumpAndSettle();
    _Json rule(String pattern) => {
      'action': 'hideGroup',
      'pattern': pattern,
      'mode': 'contains',
    };
    // Meanwhile, from the phone.
    device.settings = {
      ...device.settings,
      'rules': [rule('dal telefono')],
    };
    for (final pattern in ['AAA', 'BBB']) {
      await tester.tap(find.text('Aggiungi una regola'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('rule-pattern')), pattern);
      await tester.pump();
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(device.settings['rules'], [
      for (final p in ['dal telefono', 'AAA', 'BBB']) rule(p),
    ]);
    for (final p in ['dal telefono', 'AAA', 'BBB']) {
      expect(find.textContaining('"$p"'), findsOneWidget);
    }
  });

  testWidgets('number and switch of a channel', (tester) async {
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

  testWidgets('an older device does not have the new entries', (tester) async {
    await open(tester, _Device(full: false));
    expect(find.byTooltip('Modifica'), findsOneWidget);
    expect(find.byTooltip('Altre impostazioni'), findsNothing);
    expect(find.byTooltip('Aggiorna adesso'), findsNothing);
  });
}
