// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/channel_link_dialog.dart';

import 'helpers.dart';

void main() {
  test(
    'link finale: segue i rinvii, senza portare i segreti altrove',
    () async {
      // I test dei widget bloccano la rete: qui serve un sito vero, in locale.
      final blocked = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = blocked);
      final seen = <String, String?>{};
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) {
        seen[req.uri.path] = req.headers.value('cookie');
        if (req.uri.path == '/a') {
          req.response
            ..statusCode = 302
            ..headers.set('location', '/b?token=x');
        } else if (req.uri.path == '/b') {
          req.response
            ..statusCode = 302
            ..headers.set('location', 'http://localhost:${server.port}/c');
        }
        unawaited(req.response.close());
      });
      expect(
        await followLink(
          'http://127.0.0.1:${server.port}/a',
          headers: {'Cookie': 'segreto', 'User-Agent': 'prova'},
        ),
        'http://localhost:${server.port}/c',
      );
      expect(seen, {'/a': 'segreto', '/b': 'segreto', '/c': null});
    },
  );

  testWidgets('password coperte finché non si chiede; copia intera', (
    tester,
  ) async {
    const url = 'http://h.example/live/ugo/segreto/7.ts';
    final t = (await tester.runAsync(testBackend))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    t.playlistFile.writeAsStringSync('#EXTM3U\n#EXTINF:-1,Uno\n$url\n');
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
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
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showChannelLink(context, lib.visibleChannels.first),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    expect(find.text(url), findsNothing);
    expect(find.text('http://h.example/live/***/***/7.ts'), findsOneWidget);
    await tester.tap(find.byKey(const Key('link-reveal')));
    await tester.pumpAndSettle();
    expect(find.text(url), findsOneWidget);
    await tester.tap(find.byKey(const Key('link-copy')));
    await tester.pumpAndSettle();
    expect(copied, url);
    expect(find.textContaining('Link copiato intero'), findsOneWidget);
  });
}
