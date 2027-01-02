// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/sources_dialog.dart';

import 'helpers.dart';

/// Fake component: two invented lists, and it composes the link.
class _FakeCatalog implements WltvCatalog {
  _FakeCatalog(this.base);

  final String base;
  Map<String, Set<String>>? asked;

  @override
  Future<String?> check() async => null;

  @override
  Future<List<WltvList>> lists() async => const [
    WltvList('tv', 'Canali di prova', [
      (id: 'g1', name: 'Piazza'),
      (id: 'g2', name: 'Cortile'),
    ]),
    WltvList('radio', 'Radio di prova', []),
  ];

  @override
  Future<String> listUrl(Map<String, Set<String>> picks) async {
    asked = {
      for (final e in picks.entries) e.key: {...e.value},
    };
    return '$base/lista.m3u';
  }
}

void main() {
  testWidgets('WorldLiveTV: lists and groups ticked, no link to type', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final http = (await tester.runAsync(() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((req) async {
        req.response.write(
          '#EXTM3U\n#EXTINF:-1,Piazza Uno\nhttp://example.invalid/1\n',
        );
        await req.response.close();
      });
      return s;
    }))!;
    final t = (await tester.runAsync(testBackend))!;
    final catalog = _FakeCatalog('http://127.0.0.1:${http.port}');
    final library = LibraryController(t.backend)
      ..worldLiveFile = File('${t.dir.path}/worldlive.json');
    Future<void> settle([int times = 6]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddSourceDialog(context, library),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    // Without the component the entry is not there.
    await tester.tap(find.text('apri'));
    await tester.pump();
    expect(find.byKey(const Key('source-type-worldLive')), findsNothing);
    await tester.tap(find.text('Annulla'));
    await settle(2);

    library.worldLive = catalog;
    await tester.tap(find.text('apri'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('source-type-worldLive')));
    await settle();
    expect(find.text('Canali di prova'), findsOneWidget);
    FilledButton add() => tester.widget(find.byKey(const Key('worldlive-add')));
    expect(add().onPressed, isNull);

    // A single group of the first list, the whole second one.
    await tester.tap(find.text('Canali di prova'));
    await settle(2);
    await tester.tap(find.byKey(const Key('worldlive-group-tv-g2')));
    await tester.pump();
    expect(find.text('1 gruppi su 2'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('worldlive-list-radio')));
    await tester.tap(find.byKey(const Key('worldlive-list-radio')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('worldlive-add')));
    for (
      var i = 0;
      i < 30 && find.byKey(const Key('worldlive-add')).evaluate().isNotEmpty;
      i++
    ) {
      await settle(2);
    }

    expect(catalog.asked, {
      'tv': {'g2'},
      'radio': <String>{},
    });
    expect(find.byKey(const Key('worldlive-add')), findsNothing);
    expect(library.sources.single.name, 'WorldLiveTV');
    expect(library.sources.single.location, endsWith('/lista.m3u'));
    expect(tester.takeException(), isNull);

    // The choices stay and can be reopened to change them: same playlist.
    final id = library.sources.single.id;
    expect(library.worldLivePicks(id), {
      'tv': {'g2'},
      'radio': <String>{},
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showWorldLiveDialog(context, library, id),
            child: const Text('cambia'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('cambia'));
    await settle();
    expect(find.text('1 gruppi su 2'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('worldlive-list-radio')));
    await tester.tap(find.byKey(const Key('worldlive-list-radio')));
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await settle(10);
    expect(catalog.asked, {
      'tv': {'g2'},
    });
    expect(library.sources.single.id, id);
    expect(library.worldLivePicks(id), {
      'tv': {'g2'},
    });
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await http.close(force: true);
      library.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });

  testWidgets('WorldLiveTV: cancelled while it is being added', (tester) async {
    HttpOverrides.global = null;
    final answer = Completer<void>();
    final http = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    http.listen((req) async {
      await answer.future;
      req.response.write('#EXTM3U\n#EXTINF:-1,Uno\nhttp://example.invalid/1\n');
      await req.response.close();
    });
    final t = (await tester.runAsync(testBackend))!;
    final library = LibraryController(t.backend)
      ..worldLive = _FakeCatalog('http://127.0.0.1:${http.port}');
    addTearDown(
      () => tester.runAsync(() async {
        await http.close(force: true);
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddSourceDialog(context, library),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('source-type-worldLive')));
    await settle();
    await tester.tap(find.byKey(const Key('worldlive-list-radio')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('worldlive-add')));
    await settle();
    expect(find.text('Un attimo…'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await settle();
    answer.complete();
    await settle();
    expect(library.sources, isEmpty);
  });

  test('damaged choices: set aside before saving the new ones', () async {
    HttpOverrides.global = null;
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((r) => r.response.close());
    final t = await testBackend();
    final file = File('${t.dir.path}/worldlive.json')
      ..writeAsStringSync('{"vecchia": {"tv": ["g1"');
    final library = LibraryController(t.backend)
      ..worldLive = _FakeCatalog('http://127.0.0.1:${http.port}')
      ..worldLiveFile = file;
    addTearDown(() async {
      await http.close(force: true);
      library.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final id = await library.saveWorldLive({
      'tv': {'g2'},
    });
    expect(library.worldLivePicks(id), {
      'tv': {'g2'},
    });
    expect(File('${file.path}.rotto').readAsStringSync(), contains('vecchia'));
  });
}
