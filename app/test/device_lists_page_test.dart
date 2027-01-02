// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/device_manager.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/device_lists_page.dart';
import 'package:palinsestra/src/ui/list_import_page.dart';
import 'package:palinsestra/src/ui/list_settings_page.dart';
import 'package:palinsestra/src/ui/tv_scope.dart';

typedef _Json = Map<String, Object?>;

/// The pages that manage a device's playlists: slow networks, quick fingers.
void main() {
  void screen(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(700, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('"Take to the top" chosen during an update', (tester) async {
    screen(tester);
    final sent = <(String, _Json)>[];
    Future<_Json> call(String path, [_Json? data]) async {
      if (path != 'state') sent.add((path, data!));
      return {
        'loading': true, // A playlist is being downloaded.
        'settings': true,
        'lists': [
          for (final id in ['Uno', 'Due', 'Tre'])
            {'id': id, 'name': id, 'type': 'm3u', 'enabled': true, 'count': 1},
        ],
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => TvScope(mode: TvUi.always, child: child!),
        home: DeviceListsPage(call: call, name: 'TV'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.longPress(find.text('Tre'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Porta in cima'), findsOneWidget);
    // Reading the menu takes a few seconds.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await tester.tap(find.text('Porta in cima'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final error = tester.takeException();
    await tester.pumpWidget(const SizedBox());
    expect(error, isNull);
    expect(sent.single.$1, 'move');
    expect(sent.single.$2, containsPair('id', 'Tre'));
  });

  testWidgets('a rule added while the previous one is being saved', (
    tester,
  ) async {
    screen(tester);
    final saved = <List<Object?>>[];
    String? refuse;
    Future<_Json> call(String path, [_Json? data]) async {
      if (path == 'rules') {
        // A device on a slow Wi-Fi.
        await Future<void>.delayed(const Duration(seconds: 8));
        if (refuse case final why?) throw DeviceException(why);
        saved.add(data!['rules']! as List<Object?>);
      }
      if (path == 'settings') {
        return {
          'every': 720,
          'rules': saved.isEmpty ? <Object?>[] : saved.last,
          'guides': <Object?>[],
        };
      }
      return {
        'settings': true,
        'lists': [
          {'id': 'a', 'name': 'Casa', 'type': 'm3u', 'enabled': true},
        ],
      };
    }

    Future<void> add(String pattern) async {
      await tester.tap(find.text('Aggiungi una regola'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.enterText(find.byKey(const Key('rule-pattern')), pattern);
      await tester.pump();
      await tester.tap(find.text('Salva'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.pumpWidget(MaterialApp(home: _Opener(call: call)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Regole'), 100);
    await tester.tap(find.text('Regole'));
    await tester.pumpAndSettle();
    await add('AAA');
    await add('BBB');
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(saved.last, hasLength(2));
    expect(find.textContaining('AAA'), findsOneWidget);
    expect(find.textContaining('BBB'), findsOneWidget);

    // Refused: the page goes back to what the device has, and says why.
    refuse = 'Non raggiungibile';
    await add('CCC');
    expect(find.textContaining('CCC'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('CCC'), findsNothing);
    expect(find.textContaining('BBB'), findsOneWidget);
    expect(find.text('Non raggiungibile'), findsOneWidget);
  });

  testWidgets('a refused link: the form comes back as it was written', (
    tester,
  ) async {
    screen(tester);
    final sent = <_Json>[];
    Future<_Json> call(String path, [_Json? data]) async {
      if (path == 'add') {
        sent.add(data!);
        if (sent.length == 1) throw const DeviceException('HTTP 404');
      }
      return {
        'settings': true,
        'guide': true,
        'lists': <Object?>[
          if (sent.length > 1)
            {'id': 'a', 'name': 'Casa', 'type': 'm3u', 'enabled': true},
        ],
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        home: DeviceListsPage(call: call, name: 'TV'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    const link = 'http://esempio.it/un/link/lungo/lista.m3u';
    await tester.enterText(find.byKey(const Key('device-list-url')), link);
    await tester.enterText(find.byKey(const Key('device-list-name')), 'Casa');
    await tester.tap(find.text('Aggiungi'));
    await tester.pumpAndSettle();
    expect(find.text(link), findsOneWidget);
    expect(find.text('Casa'), findsOneWidget);
    expect(find.text('HTTP 404'), findsWidgets);
    await tester.tap(find.text('Aggiungi'));
    await tester.pumpAndSettle();
    expect(find.text(link), findsNothing);
    expect(sent.last, containsPair('url', link));
  });

  testWidgets('a double tap on "Import"', (tester) async {
    screen(tester);
    final sent = <String>[];
    var busy = false;
    Future<_Json> call(String path, [_Json? data]) async {
      if (path == 'choose') {
        // As `ListManager.run` does.
        if (busy) {
          throw const DeviceException(
            'Sto ancora facendo la modifica di prima',
          );
        }
        busy = true;
        sent.add(path);
        await Future<void>.delayed(const Duration(seconds: 1));
        busy = false;
      }
      return {
        'draft': 'd',
        'selected': 1,
        'all': 1,
        'total': 1,
        'items': [
          {'row': 'g', 'name': 'Gruppo', 'depth': 0, 'on': true, 'count': 1},
        ],
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<int>(
                  builder: (_) => ListImportPage(
                    call: call,
                    list: 'a',
                    name: 'Casa',
                    isNew: true,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('import-save')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byKey(const Key('import-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final refused = find.textContaining('Sto ancora').evaluate().isNotEmpty;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(refused, isFalse);
    expect(sent, ['choose']);
    expect(find.text('open'), findsOneWidget);
  });
}

/// Opens the settings of the only playlist.
class _Opener extends StatelessWidget {
  const _Opener({required this.call});

  final Future<_Json> Function(String path, [_Json? data]) call;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ListSettingsPage(call: call, list: 'a', name: 'Casa'),
        ),
      ),
      child: const Text('open'),
    ),
  );
}
