// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/folders.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/guides_dialog.dart';
import 'package:palinsestra/src/ui/import_dialog.dart';
import 'package:palinsestra/src/ui/playlist_manager.dart';
import 'package:palinsestra/src/ui/sources_dialog.dart';

import 'helpers.dart';

/// The system's window, which gives the files in [next] one after the other.
class _Files extends FileSelectorPlatform {
  final next = <String>[];

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile(next.removeAt(0));
}

/// Adding a playlist: cancelled, refused, left half way.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<({LibraryController lib, Directory dir, File file})> open(
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    return (
      lib: LibraryController(t.backend),
      dir: t.dir,
      file: t.playlistFile,
    );
  }

  Future<String> serve(
    WidgetTester tester,
    Future<void> Function(HttpRequest r) answer,
  ) async {
    final server = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(() => tester.runAsync(() => server.close(force: true)));
    server.listen((r) async {
      await answer(r);
      await r.response.close();
    });
    return 'http://127.0.0.1:${server.port}/un/link/lungo/lista.m3u';
  }

  Future<void> show(
    WidgetTester tester,
    Future<void> Function(BuildContext) window,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => window(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Future<void> addLink(
    WidgetTester tester,
    LibraryController lib,
    String link,
  ) async {
    await show(tester, (context) => showAddSourceDialog(context, lib));
    await tester.tap(find.byKey(const Key('source-type-link')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('source-location')), link);
    await tester.pump();
    await tester.tap(find.text('Aggiungi'));
    await settle(tester);
  }

  const list = '#EXTM3U\n#EXTINF:-1 group-title="G",Uno\nhttp://s/1.ts\n';

  testWidgets('"Cancel" while the server is slow: nothing is added', (
    tester,
  ) async {
    final s = await open(tester);
    final answer = Completer<void>();
    final link = await serve(tester, (r) async {
      await answer.future;
      r.response.write(list);
    });
    await addLink(tester, s.lib, link);
    expect(find.text('Un attimo…'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await settle(tester);
    answer.complete();
    await settle(tester);
    await settle(tester);
    expect(s.lib.sources, isEmpty);
  });

  testWidgets('wrong link: the form stays open and asks for the login', (
    tester,
  ) async {
    final s = await open(tester);
    final link = await serve(tester, (r) async {
      if (r.headers.value('authorization') == null) {
        r.response.statusCode = HttpStatus.unauthorized;
      } else {
        r.response.write(list);
      }
    });
    await addLink(tester, s.lib, link);
    expect(find.text(link), findsOneWidget);
    expect(find.textContaining('rifiuta l\'accesso'), findsOneWidget);
    expect(s.lib.sources, isEmpty);

    await tester.enterText(find.byKey(const Key('source-username')), 'io');
    await tester.enterText(find.byKey(const Key('source-password')), 'pw');
    await tester.tap(find.text('Aggiungi'));
    await settle(tester);
    expect(find.text('Importa 1'), findsOneWidget);
    await tester.tap(find.text('Importa 1'));
    await settle(tester);
    expect(s.lib.visibleChannels.map((c) => c.name), ['Uno']);
  });

  testWidgets('a page instead of a list: the form stays open', (tester) async {
    final s = await open(tester);
    final link = await serve(tester, (r) async {
      r.response.write('<!DOCTYPE html><html><body>No</body></html>');
    });
    await addLink(tester, s.lib, link);
    expect(find.text(link), findsOneWidget);
    expect(find.byKey(const Key('add-source-error')), findsOneWidget);
    expect(find.byKey(const Key('source-username')), findsNothing);
    expect(s.lib.sources, isEmpty);
  });

  testWidgets(
    'left without choosing: the manager says so and opens the choice',
    (tester) async {
      final s = await open(tester);
      await tester.runAsync(
        () =>
            s.lib.addSource(name: 'Alfa', location: s.file.path, choose: true),
      );
      await tester.pumpWidget(
        MaterialApp(home: PlaylistManagerPage(library: s.lib)),
      );
      await settle(tester);
      expect(find.textContaining('scegli che cosa importare'), findsOneWidget);
      // Two taps, one window.
      await tester.tap(find.text('Alfa'));
      await tester.tap(find.text('Alfa'));
      await settle(tester);
      expect(find.byType(ImportChoiceDialog), findsOneWidget);
      await tester.tap(find.textContaining(RegExp(r'^Importa \d')));
      await settle(tester);
      expect(find.textContaining('scegli che cosa importare'), findsNothing);
      expect(s.lib.visibleChannels, isNotEmpty);
    },
  );

  group('on a phone the chosen file is a copy', () {
    final files = _Files();
    late FileSelectorPlatform was;
    setUp(() {
      was = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = files;
      AppFolders.pretendMobile = true;
    });
    tearDown(() {
      FileSelectorPlatform.instance = was;
      AppFolders.pretendMobile = null;
    });

    List<String> copies(Directory dir) => [
      for (final f in Directory('${dir.path}/dati/file').listSync())
        f.uri.pathSegments.last,
    ];

    Future<({LibraryController lib, Directory dir, File file})> phone(
      WidgetTester tester,
    ) async {
      final s = await open(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('palinsestra/window'),
        (call) async => call.method == 'folders'
            ? {'data': '${s.dir.path}/dati', 'cache': '${s.dir.path}/cache2'}
            : null,
      );
      File('${s.dir.path}/sbagliata.m3u').writeAsStringSync(list);
      File('${s.dir.path}/giusta.m3u').writeAsStringSync(list);
      return s;
    }

    Future<void> browse(WidgetTester tester, String path) async {
      files.next.add(path);
      await tester.tap(find.byTooltip('Scegli un file'));
      await settle(tester);
    }

    testWidgets('it goes away if it is not added, and with its playlist', (
      tester,
    ) async {
      final s = await phone(tester);
      await show(tester, (context) => showAddSourceDialog(context, s.lib));
      await tester.tap(find.byKey(const Key('source-type-file')));
      await settle(tester);
      await browse(tester, '${s.dir.path}/sbagliata.m3u');
      await browse(tester, '${s.dir.path}/giusta.m3u');
      expect(copies(s.dir), unorderedEquals(['sbagliata.m3u', 'giusta.m3u']));
      await tester.tap(find.text('Aggiungi'));
      await settle(tester);
      expect(copies(s.dir), ['giusta.m3u']);
      await tester.tap(find.text('Importa 1'));
      await settle(tester);
      expect(s.lib.visibleChannels, isNotEmpty);
      expect(copies(s.dir), ['giusta.m3u']);

      await tester.runAsync(() => s.lib.removeSource(s.lib.sources.single.id));
      expect(copies(s.dir), isEmpty);
      // The user's own files are never touched.
      expect(File('${s.dir.path}/giusta.m3u').existsSync(), isTrue);
    });

    testWidgets('the same for a guide', (tester) async {
      final s = await phone(tester);
      await show(tester, (context) => showGuidesDialog(context, s.lib));
      await browse(tester, '${s.dir.path}/sbagliata.m3u');
      expect(copies(s.dir), ['sbagliata.m3u']);
      await tester.tap(find.text('Chiudi'));
      await settle(tester);
      expect(copies(s.dir), isEmpty);
    });
  });
}
