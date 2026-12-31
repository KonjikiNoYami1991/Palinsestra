// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/app_tools.dart';
import 'package:palinsestra/src/backup.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/tools_section.dart';
import 'package:storage_core/storage_core.dart';

import 'helpers.dart';

void main() {
  test('backup e ripristino alla prossima apertura', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    addTearDown(() async {
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    await lib.addSource(name: 'La mia lista', location: t.playlistFile.path);
    final root = '${t.dir.path}/dati';
    Directory(root).createSync();
    File('$root/settings.json').writeAsStringSync('{"a":1}');
    final saved = await AppBackup.save(
      t.backend,
      root: root,
      folder: t.dir.path,
      now: DateTime(2026, 12, 23, 20, 30, 5),
    );
    expect(saved.path, endsWith('Palinsestra-backup-2026.12.23-20.30.05'));

    // Another computer, with its own data.
    final data = DataDir.resolve(
      root: '${t.dir.path}/nuovo',
      environment: const {},
    )..ensure();
    LibraryStore.openIn(data).close();
    File('${data.root}/settings.json').writeAsStringSync('{"b":2}');
    File('${data.root}/reminders.json').writeAsStringSync('[]');
    expect(AppBackup.applyPending(data), isFalse);
    expect(
      () => AppBackup.stage(t.dir.path, data),
      throwsA(isA<FormatException>()),
    );
    AppBackup.stage(saved.path, data);
    // As long as the app is open nothing changes.
    expect(File('${data.root}/settings.json').readAsStringSync(), '{"b":2}');

    expect(AppBackup.applyPending(data), isTrue);
    expect(File('${data.root}/settings.json').readAsStringSync(), '{"a":1}');
    expect(
      File('${data.root}/prima-del-ripristino/settings.json')
          .readAsStringSync(),
      '{"b":2}',
    );
    final store = LibraryStore.openIn(data);
    expect(store.sources().single.name, 'La mia lista');
    store.close();
    expect(AppBackup.applyPending(data), isFalse);

    // Broken file: it says so right away.
    final bad = Directory('${t.dir.path}/rotto')..createSync();
    File('${bad.path}/library.db').writeAsStringSync('non un archivio' * 100);
    expect(
      () => AppBackup.stage(bad.path, data),
      throwsA(isA<FormatException>()),
    );
    expect(AppBackup.applyPending(data), isFalse);
  });

  testWidgets('impostazioni: backup, ripristino, WorldLiveTV', (tester) async {
    var quit = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ToolsSection(
            pickFolder: (_) async => '/scelta',
            tools: AppTools(
              backup: (f) async => '$f/copia',
              restore: (f) async {},
              quit: () async => quit++,
              checkWorldLive: () async => 'Python 3 non trovato',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('settings-backup')));
    await tester.pumpAndSettle();
    expect(find.text('Salvato in /scelta/copia'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-restore')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chiudi Palinsestra adesso'));
    expect(quit, 1);
    await tester.tap(find.byKey(const Key('settings-worldlive')));
    await tester.pumpAndSettle();
    expect(find.text('Python 3 non trovato'), findsOneWidget);
  });
}
