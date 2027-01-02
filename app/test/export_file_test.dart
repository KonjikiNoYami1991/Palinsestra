// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/export_dialog.dart';
import 'package:palinsestra/src/ui/pick_file.dart';

import 'helpers.dart';

/// "Save as…" of an exported playlist: what was already there is not lost.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  /// What the user chooses in the system's window, and the name suggested.
  late String chosen;
  String? suggested;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('esporta');
    suggested = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/file_selector'),
          (call) async {
            suggested = (call.arguments as Map)['suggestedName'] as String?;
            return chosen;
          },
        );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> files() => [
    for (final f in dir.listSync()) f.uri.pathSegments.last,
  ];

  test('a name typed without extension: asked before replacing', () async {
    final old = File('${dir.path}/lista.m3u')..writeAsStringSync('old');
    chosen = '${dir.path}/lista';
    final asked = <String>[];
    Future<String?> save({required bool replace}) => saveTextFile(
      'Casa',
      'm3u',
      'new',
      replace: (name) async {
        asked.add(name);
        return replace;
      },
    );
    expect(await save(replace: false), isNull);
    expect(old.readAsStringSync(), 'old');
    expect(await save(replace: true), old.path);
    expect(old.readAsStringSync(), 'new');
    expect(asked, ['lista.m3u', 'lista.m3u']);
    expect(files(), ['lista.m3u']);
    // Nobody to ask: nothing is replaced.
    expect(await saveTextFile('Casa', 'm3u', 'newer'), isNull);
    expect(old.readAsStringSync(), 'new');
  });

  test('not saved: nothing is left half written', () async {
    chosen = '${dir.path}/lista.m3u';
    Directory('$chosen/x').createSync(recursive: true); // In the way.
    await expectLater(
      saveTextFile('Casa', 'm3u', 'new', replace: (_) async => true),
      throwsA(isA<FileSystemException>()),
    );
    expect(dir.listSync().single.path, chosen);
  });

  test('the suggested name has one extension', () async {
    chosen = '${dir.path}/a.m3u';
    await saveTextFile('lista.M3U', 'm3u', 'x');
    expect(suggested, 'lista.m3u');
    await saveTextFile('Rai 1.2', 'csv', 'x', replace: (_) async => true);
    expect(suggested, 'Rai 1.2.csv');
  });

  testWidgets('the file a playlist is read from is never replaced', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    final original = t.playlistFile.readAsStringSync();
    await tester.runAsync(
      () => lib.addSource(name: '', location: t.playlistFile.path),
    );
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    // The same file by another road.
    Link('${dir.path}/altra').createSync(t.dir.path);
    chosen = '${dir.path}/altra/lista.m3u';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showExportDialog(context, lib, lib.sources.single),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle();
    await tester.tap(find.byKey(const Key('export-save')));
    await settle();
    expect(find.textContaining('scegli un altro nome'), findsOneWidget);
    expect(t.playlistFile.readAsStringSync(), original);

    // Another file that is there already: it asks.
    chosen = (File('${dir.path}/mia.m3u')..writeAsStringSync('old')).path;
    await tester.tap(find.byKey(const Key('export-save')));
    await settle();
    await tester.tap(find.text('Sostituisci'));
    await settle();
    expect(File(chosen).readAsStringSync(), startsWith('#EXTM3U'));
    expect(find.byType(ExportDialog), findsNothing);
  });
}
