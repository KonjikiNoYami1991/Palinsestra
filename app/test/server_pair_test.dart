// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/ui/sources_dialog.dart';

import 'helpers.dart';

/// A fake Palinsestra server: it gives a code and, when [approved], the token.
Future<({HttpServer http, void Function() approve})> fakeServer() async {
  final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var approved = false;
  http.listen((req) async {
    final res = req.response;
    void json(Object? body) {
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(body));
    }

    switch (req.uri.path) {
      case '/health':
        json({'ready': true});
      case '/tv/pair':
        json({'code': '042137', 'key': 'chiave'});
      case '/tv/pair/chiave':
        json({'token': approved ? 'guarda' : null});
      case '/playlist.m3u' when req.uri.queryParameters['token'] == 'guarda':
        res.write('#EXTM3U\n#EXTINF:-1,Piazza Uno\nhttp://example.invalid/1\n');
      default:
        res.statusCode = HttpStatus.notFound;
    }
    await res.close();
  });
  return (http: http, approve: () => approved = true);
}

void main() {
  testWidgets('server collegato con il codice, senza scrivere il token', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = (await tester.runAsync(fakeServer))!;
    final t = (await tester.runAsync(testBackend))!;
    final library = LibraryController(t.backend);
    Future<void> settle([int times = 6]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(seconds: 2));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddServerDialog(context, library),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, 'Indirizzo del server'),
      '127.0.0.1:${server.http.port}',
    );
    await tester.tap(find.byKey(const Key('server-pair')));
    await settle();
    expect(find.text('042 137'), findsOneWidget);
    expect(find.textContaining('Collega una TV'), findsOneWidget);
    expect(library.sources, isEmpty);

    server.approve();
    await settle(10);
    expect(find.byKey(const Key('server-pair-code')), findsNothing);
    // The token collected ends up in the keychain, not in the saved address.
    final saved = library.sources.single.location;
    expect(saved, contains(':${server.http.port}/playlist.m3u'));
    expect(saved, isNot(contains('guarda')));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await server.http.close(force: true);
      library.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });
}
