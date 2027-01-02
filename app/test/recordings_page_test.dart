// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/recordings_page.dart';
import 'package:stream_core/stream_core.dart';

import 'helpers.dart';

/// A folder on a NAS that is off: whoever asks for it, or for its files, waits
/// until [back].
final class _Nas extends IOOverrides {
  final back = Completer<void>();

  /// Asked without leaving the thread of the window.
  final held = <String>[];

  @override
  Directory createDirectory(String path) => path.startsWith('/nas')
      ? _Silent(this, path)
      : super.createDirectory(path);

  @override
  File createFile(String path) => path.startsWith('/nas')
      ? _SilentFile(this, path)
      : super.createFile(path);
}

class _Silent implements Directory {
  _Silent(this.nas, this.path);

  final _Nas nas;
  @override
  final String path;

  @override
  Future<Directory> create({bool recursive = false}) async {
    await nas.back.future;
    return this;
  }

  @override
  void createSync({bool recursive = false}) => nas.held.add(path);

  @override
  Object? noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class _SilentFile implements File {
  _SilentFile(this.nas, this.path);

  final _Nas nas;
  @override
  final String path;

  @override
  Directory get parent => Directory(path.substring(0, path.lastIndexOf('/')));

  @override
  Future<FileStat> stat() async {
    await nas.back.future;
    return FileStat.stat(Platform.resolvedExecutable);
  }

  @override
  Future<bool> exists() => nas.back.future.then((_) => true);

  @override
  Future<int> length() => nas.back.future.then((_) => 1000000);

  @override
  bool existsSync() {
    nas.held.add(path);
    return true;
  }

  @override
  int lengthSync() => 1000000;

  @override
  Object? noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

void main() {
  late Directory root;
  setUp(() {
    HttpOverrides.global = null;
    root = Directory.systemTemp.createTempSync('recordings');
  });
  tearDown(() {
    IOOverrides.global = null;
    root.deleteSync(recursive: true);
  });

  /// The page, with the two recordings of [folder].
  Future<LocalRecorder> open(WidgetTester tester, String folder) async {
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final end = DateTime.now().toUtc().subtract(const Duration(hours: 1));
    File('${root.path}/recordings.json').writeAsStringSync(
      jsonEncode([
        for (final id in ['1', '2'])
          {
            'id': id,
            'channelId': 'x',
            'channel': 'Due',
            'title': 'Film $id',
            'start': end.subtract(const Duration(hours: 1)).toIso8601String(),
            'stop': end.toIso8601String(),
            'state': 'done',
            'directory': folder,
            'file': '$id.ts',
          },
      ]),
    );
    final recorder = (await tester.runAsync(
      () => LocalRecorder.start(
        library: lib,
        settings: AppSettings()..recordingsDir = folder,
        root: root.path,
        directory: '${root.path}/video',
        free: (_) async => 1 << 50,
      ),
    ))!;
    await tester.runAsync(
      () => recorder.saveRule(const RecordRule(id: 'r', text: 'film')),
    );
    final playback = PlaybackController(FakeEngine());
    addTearDown(
      () => tester.runAsync(() async {
        playback.dispose();
        await recorder.close();
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RecordingsPage(recorder: recorder, playback: playback),
      ),
    );
    return recorder;
  }

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  testWidgets('folder that does not answer: the app starts, and the page says '
      'so without stopping the window', (tester) async {
    final nas = _Nas();
    IOOverrides.global = nas;
    final recorder = await open(tester, '/nas/video');
    expect(recorder.directory, '/nas/video');
    await wait(tester);
    expect(find.text('Film 1'), findsOneWidget);
    expect(find.textContaining('non risponde'), findsNothing);
    await tester.pump(const Duration(seconds: 6));
    expect(
      find.textContaining('la sua cartella non risponde'),
      findsNWidgets(2),
    );
    expect(find.byTooltip('Guarda Film 1'), findsNothing);
    expect(nas.held, isEmpty);

    // Switched on again: they can be watched.
    nas.back.complete();
    await wait(tester);
    expect(find.byTooltip('Guarda Film 1'), findsOneWidget);
    expect(find.byTooltip('Guarda Film 2'), findsOneWidget);
    expect(find.textContaining('non risponde'), findsNothing);
  });

  testWidgets('record now with the folder off: it says so without stopping the '
      'window', (tester) async {
    final nas = _Nas();
    IOOverrides.global = nas;
    final recorder = await open(tester, '/nas/now');
    await wait(tester);
    await tester.pump(const Duration(seconds: 6));
    String? said;
    unawaited(recorder.spaceProblem().then((t) => said = t));
    await tester.pump(const Duration(seconds: 6));
    expect(nas.held, isEmpty);
    expect(said, 'Il disco non risponde · /nas/now');
    nas.back.complete();
    await wait(tester);
  });

  testWidgets('a file that was deleted is said to be', (tester) async {
    final folder = Directory('${root.path}/video')..createSync();
    File('${folder.path}/1.ts').writeAsBytesSync(List.filled(2000000, 71));
    await open(tester, folder.path);
    await wait(tester);
    expect(find.byTooltip('Guarda Film 1'), findsOneWidget);
    expect(find.textContaining('2 MB'), findsOneWidget);
    expect(find.byTooltip('Guarda Film 2'), findsNothing);
    expect(find.textContaining('il file non c\'è più'), findsOneWidget);
  });

  // In the tests, as on phones, there is no window to choose a file.
  testWidgets('rules to and from a file: what goes wrong is said', (
    tester,
  ) async {
    await open(tester, '${root.path}/video');
    await wait(tester);
    for (final (entry, said) in [
      ('Esporta le regole su un file…', 'Salvataggio non riuscito'),
      ('Importa le regole da un file…', 'File illeggibile'),
    ]) {
      await tester.tap(find.byKey(const Key('rules-file-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry));
      await tester.pumpAndSettle();
      await wait(tester);
      expect(find.textContaining(said), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(ListView)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }
  });
}
