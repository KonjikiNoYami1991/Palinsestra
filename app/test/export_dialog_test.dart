// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/export_dialog.dart';

import 'helpers.dart';

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  test('the list prepared among the archives is the one seen here', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final id = await lib.addSource(name: 'A', location: t.playlistFile.path);
    await lib.addSource(name: 'B', location: t.playlistFile.path);
    final groups = await lib.sourceGroups(id);
    await lib.setSourceRules(id, [
      SourceRule(
        action: RuleAction.renameGroup,
        pattern: groups.first,
        target: 'Mio',
      ),
    ]);
    final top = lib.library!.root.groups;
    lib.setGroupOrder({
      '': [for (final g in top.reversed) g.key],
    });
    for (final credentials in [false, true]) {
      final here = documentAsSeen(
        lib.library!,
        id,
        groupOrder: lib.groupOrder,
        numbers: lib.numbers,
      );
      final out = (await lib.exportList(id, credentials: credentials))!;
      expect(out.text, contains('group-title="Mio"'));
      expect(out.text, exportText(here, withCredentials: credentials));
      expect(out.count, here.entries.length);
      expect(out.secrets, withoutCredentials(here).secrets);
    }
    expect(await lib.exportList('gone', seen: false), isNull);
  });

  testWidgets('a choice already made is not prepared again, and the text '
      'copied has the format chosen', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    final asked = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            name: 'Mia',
            read: ({required seen, required credentials}) async {
              asked.add(credentials);
              return (
                text: '#EXTM3U\n#EXTINF:-1,Uno\nhttp://a/$credentials\n',
                count: 1,
                secrets: 1,
              );
            },
          ),
        ),
      ),
    );
    await settle(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('export-credentials')));
      await settle(tester);
    }
    expect(asked, [false, true]);
    await tester.tap(find.byKey(const Key('export-format')));
    await settle(tester);
    await tester.tap(find.text('JSON').last);
    await settle(tester);
    await tester.tap(find.byKey(const Key('export-copy')));
    await settle(tester);
    expect(jsonDecode(copied.single).toString(), contains('http://a/true'));
  });

  testWidgets('a list that cannot be prepared says so', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            name: 'Mia',
            read: ({required seen, required credentials}) async =>
                throw StateError('disk'),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.textContaining('Non si riesce a preparare'), findsOneWidget);
  });
}
