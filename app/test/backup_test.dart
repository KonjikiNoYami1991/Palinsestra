// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/app_tools.dart';
import 'package:palinsestra/src/backup.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/remote_lists.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/tools_section.dart';
import 'package:storage_core/storage_core.dart';

import 'helpers.dart';

/// A file that exists but cannot be copied: the disk has become full.
class _FullDisk extends Fake implements File {
  _FullDisk(this.path);

  @override
  final String path;

  @override
  bool existsSync() => true;

  @override
  File copySync(String newPath) => throw FileSystemException(
    'Cannot copy file',
    newPath,
    const OSError('No space left on device', 28),
  );
}

void main() {
  test('backup and restore at the next opening', () async {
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
      File('${data.root}/before-restore/settings.json').readAsStringSync(),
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

  group('a restore that fails', () {
    late Directory dir;
    late DataDir data;
    late String backup;

    List<String> lists(String library) {
      final store = LibraryStore.open(library);
      try {
        return [for (final l in store.favoriteLists()) l.name];
      } finally {
        store.close();
      }
    }

    String file(String name) => File('${data.root}/$name').readAsStringSync();

    setUp(() {
      dir = Directory.systemTemp.createTempSync('palinsestra_restore');
      data = DataDir.resolve(root: '${dir.path}/data', environment: const {})
        ..ensure();
      LibraryStore.openIn(data)
        ..createFavoriteList('Mine')
        ..close();
      File('${data.root}/settings.json').writeAsStringSync('"mine"');
      backup = '${dir.path}/backup';
      Directory(backup).createSync();
      LibraryStore.open('$backup/library.db')
        ..createFavoriteList('Backup')
        ..close();
      File('$backup/settings.json').writeAsStringSync('"backup"');
      File('$backup/viewing.json').writeAsStringSync('{}');
      AppBackup.stage(backup, data);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    void unchanged() {
      expect(file('settings.json'), '"mine"');
      expect(lists(data.databasePath('library.db')), ['Mine']);
      expect(
        Directory(data.root)
            .listSync(recursive: true)
            .where((f) => f.path.endsWith('.new') || f.path.endsWith('.part')),
        isEmpty,
      );
    }

    void succeeds() {
      expect(AppBackup.restoreAtStart(data), contains('è stato ripristinato'));
      expect(file('settings.json'), '"backup"');
      expect(lists(data.databasePath('library.db')), ['Backup']);
      expect(file('before-restore/settings.json'), '"mine"');
      expect(lists('${data.root}/before-restore/library.db'), ['Mine']);
      expect(AppBackup.restoreAtStart(data), isNull);
    }

    test('for a full disk changes nothing, says so and tries again', () {
      final full = '${data.root}/ripristino/library.db';
      final said = IOOverrides.runZoned(
        () => AppBackup.restoreAtStart(data),
        createFile: (path) =>
            path == full ? _FullDisk(path) : Zone.root.run(() => File(path)),
      );
      expect(said, contains('non è cambiato niente'));
      expect(said, contains(data.root));
      unchanged();
      succeeds();
    });

    test('for a file in use puts back what it had already replaced', () {
      final held = Directory('${data.root}/viewing.json')..createSync();
      expect(AppBackup.restoreAtStart(data), contains('non è cambiato niente'));
      unchanged();
      held.deleteSync();
      succeeds();
    });

    test('because the app is killed is finished at the next start', () {
      // As it is in the middle of the swap.
      Directory('${data.root}/before-restore').createSync();
      for (final f in ['settings.json', 'db/library.db']) {
        File('${data.root}/$f')
            .copySync('${data.root}/before-restore/${f.split('/').last}');
      }
      File('${data.root}/before-restore/half-done').createSync();
      File('$backup/settings.json').copySync('${data.root}/settings.json');
      succeeds();
      expect(
        File('${data.root}/before-restore/half-done').existsSync(),
        isFalse,
      );
    });

    test('leaves the data from before ready to be restored', () {
      succeeds();
      AppBackup.stage('${data.root}/before-restore', data);
      expect(AppBackup.applyPending(data), isTrue);
      unchanged();
    });
  });

  test('the journal of an app that was killed is part of what was there', () {
    final dir = Directory.systemTemp.createTempSync('palinsestra_restore');
    addTearDown(() => dir.deleteSync(recursive: true));
    final data = DataDir.resolve(
      root: '${dir.path}/data',
      environment: const {},
    )..ensure();
    final open = LibraryStore.openIn(data)..createFavoriteList('Mine');
    final killed = Directory('${dir.path}/killed')..createSync();
    for (final f in Directory(data.databases).listSync().whereType<File>()) {
      f.copySync('${killed.path}/${f.uri.pathSegments.last}');
    }
    open.close();
    expect(File('${killed.path}/library.db-wal').existsSync(), isTrue);
    AppBackup.stage(killed.path, data);
    expect(AppBackup.applyPending(data), isTrue);
    final store = LibraryStore.openIn(data);
    addTearDown(store.close);
    expect(store.favoriteLists().map((l) => l.name), ['Mine']);
  });

  testWidgets('how the restore went is said when the app opens', (
    tester,
  ) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final playback = PlaybackController(FakeEngine());
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const SizedBox(),
        restored: 'I dati di prima sono in /dati/before-restore',
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ripristino del backup'), findsOneWidget);
    expect(
      find.text('I dati di prima sono in /dati/before-restore'),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Ripristino del backup'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      playback.dispose();
      lib.dispose();
      await t.backend.close();
    });
    t.dir.deleteSync(recursive: true);
  });

  test('the choices of WorldLiveTV and of the TV numbers travel with the '
      'backup, the linked devices do not', () async {
    final t = await testBackend();
    final lib = LibraryController(t.backend);
    final root = '${t.dir.path}/dati';
    Directory(root).createSync();
    final remote = await RemoteLists.load(
      File('$root/remote.json'),
      library: lib,
    );
    addTearDown(() async {
      remote.dispose();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final id = await lib.addSource(name: 'Casa', location: t.playlistFile.path);
    remote.view.lists[id] = (sort: 'lcn:it', manual: {});
    await remote.records.save();
    final there = jsonDecode(File('$root/remote.json').readAsStringSync());
    File('$root/remote.json').writeAsStringSync(
      jsonEncode({
        ...there as Map,
        'devices': ['key of the phone'],
      }),
    );
    File('$root/worldlive.json').writeAsStringSync('{"$id":{"it":["Rai"]}}');
    final saved = await AppBackup.save(
      t.backend,
      root: root,
      folder: t.dir.path,
    );
    for (final f in saved.listSync().whereType<File>()) {
      if (f.path.endsWith('.json')) {
        expect(f.readAsStringSync(), isNot(contains('phone')));
      }
    }

    final data = DataDir.resolve(
      root: '${t.dir.path}/nuovo',
      environment: const {},
    )..ensure();
    LibraryStore.openIn(data).close();
    final mine = File('${data.root}/remote.json')
      ..writeAsStringSync('{"devices":["key of the tablet"],"lists":{}}');
    AppBackup.stage(saved.path, data);
    expect(AppBackup.applyPending(data), isTrue);
    expect(jsonDecode(mine.readAsStringSync()), {
      'devices': ['key of the tablet'],
      'lists': {
        id: {'sort': 'lcn:it', 'manual': <Object>[]},
      },
    });
    final worldLive = File('${data.root}/worldlive.json');
    expect(worldLive.readAsStringSync(), contains('Rai'));

    // A backup made before these were saved leaves those in use.
    File('${saved.path}/worldlive.json').deleteSync();
    File('${saved.path}/lists.json').deleteSync();
    AppBackup.stage(saved.path, data);
    expect(AppBackup.applyPending(data), isTrue);
    expect(mine.readAsStringSync(), contains('lcn:it'));
    expect(worldLive.existsSync(), isTrue);
  });

  test('the TV guides of the backup come back', () async {
    final dir = Directory.systemTemp.createTempSync('palinsestra_restore');
    addTearDown(() => dir.deleteSync(recursive: true));
    final data = DataDir.resolve(root: dir.path, environment: const {});
    EpgFeed feed(String name) => EpgFeed(
      name: name,
      kind: EpgFeedKind.url,
      location: 'http://guide.example/$name.xml',
    );
    final before = AppServices.open(MemoryCredentialVault(), dir: data);
    before.epg
      ..saveFeed(feed('One'))
      ..saveFeed(feed('Two'));
    before.rememberGuides();
    final saved = Directory('${dir.path}/copy')..createSync();
    before.library.backup('${saved.path}/library.db');
    before.epg.removeSource('Two');
    before.rememberGuides();
    await before.close();
    AppBackup.stage(saved.path, data);
    expect(AppBackup.applyPending(data), isTrue);
    final after = AppServices.open(MemoryCredentialVault(), dir: data);
    addTearDown(after.close);
    expect({for (final f in after.epg.feeds()) f.name}, {'One', 'Two'});
  });

  test('a backup of a newer version is not called damaged', () {
    final dir = Directory.systemTemp.createTempSync('palinsestra_restore');
    addTearDown(() => dir.deleteSync(recursive: true));
    final from = Directory('${dir.path}/backup')..createSync();
    LibraryStore.open('${from.path}/library.db').close();
    openDatabase('${from.path}/library.db')
      ..execute('PRAGMA user_version = 999')
      ..close();
    final data = DataDir.resolve(
      root: '${dir.path}/data',
      environment: const {},
    )..ensure();
    expect(
      () => AppBackup.stage(from.path, data),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('versione più recente'),
        ),
      ),
    );
  });

  testWidgets('settings: backup, restore, WorldLiveTV', (tester) async {
    var quit = 0;
    final saves = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ToolsSection(
            pickFolder: (_) async => '/scelta',
            tools: AppTools(
              backup: (f) async {
                saves.add(f);
                return '$f/copia';
              },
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
    expect(saves, ['/scelta']);
    await tester.tap(find.byKey(const Key('settings-restore')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chiudi Palinsestra adesso'));
    expect(quit, 1);
    await tester.tap(find.byKey(const Key('settings-worldlive')));
    await tester.pumpAndSettle();
    expect(find.text('Python 3 non trovato'), findsOneWidget);
  });
}
