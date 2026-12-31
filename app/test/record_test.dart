// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/guide_page.dart';
import 'package:palinsestra/src/ui/guides_dialog.dart';

import 'helpers.dart';

const _token = 'token-di-amministrazione';
const _channel = '0123456789abcdef0123';

/// Fake server with only the recordings.
class _Server {
  final recordings = <Map<String, Object?>>[];
  late final HttpServer http;

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) async {
      final path = r.uri.path;
      Object? out;
      if (path == '/health') {
        out = {'status': 'ok', 'ready': true};
      } else if (r.headers.value('authorization') != 'Bearer $_token') {
        r.response.statusCode = 401;
        out = {'error': 'unauthorized', 'message': 'no'};
      } else if (path == '/v1/control') {
        r.response.statusCode = 404; // Server of an earlier version.
        out = {'error': 'not_found', 'message': 'no'};
      } else {
        if (r.method == 'POST') {
          final body = jsonDecode(await utf8.decodeStream(r)) as Map;
          recordings.add({
            'id': '1',
            'channelId': body['channel'],
            'title': body['title'],
            'start': body['start'] ?? DateTime.now().toUtc().toIso8601String(),
            'stop': body['stop'],
            'state': body['start'] == null ? 'recording' : 'scheduled',
            'before': body['start'] == null ? 0 : 120,
            'after': 600,
            'error': null,
          });
        } else if (r.method == 'DELETE') {
          recordings.clear();
        }
        out = recordings;
      }
      r.response.write(jsonEncode(out));
      await r.response.close();
    });
  }
}

/// Lets network and isolates work until [done] is true.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
  expect(done(), isTrue);
}

void main() {
  // The real network (127.0.0.1 only): Flutter tests normally block it.
  setUp(() => HttpOverrides.global = null);

  testWidgets('registra dalla guida: token, programma, annulla', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server();
    final t = (await tester.runAsync(testBackend))!;
    await tester.runAsync(server.start);
    final now = DateTime.now().toUtc();
    final base = 'http://127.0.0.1:${server.http.port}';
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-id="uno.it",Uno\n'
      '$base/stream/$_channel?token=soloperguardare\n'
      '#EXTINF:-1 tvg-id="due.it",Due\n'
      'http://flussi.example/due\n',
    );
    await tester.runAsync(
      () => t.backend.run(
        importXmltv(
          xmltv([
            ('uno.it', now.subtract(const Duration(minutes: 5)), 'In corso'),
            ('uno.it', now.add(const Duration(minutes: 40)), 'Film dopo'),
            ('due.it', now.add(const Duration(minutes: 100)), 'Senza server'),
          ]),
        ),
      ),
    );
    final lib = LibraryController(t.backend);
    final playback = PlaybackController(FakeEngine());
    var allowed = false;
    playback.gate = (_) async => allowed;
    await tester.runAsync(
      () => lib.addSource(name: 'Server', location: t.playlistFile.path),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: GuidePage(library: lib, playback: playback),
      ),
    );
    bool shown(String text) => find.text(text).evaluate().isNotEmpty;
    await _until(tester, () => shown('Film dopo') && shown('Senza server'));

    // A channel that does not come from the server cannot be recorded.
    await tester.tap(find.text('Senza server'));
    await tester.pumpAndSettle();
    expect(find.text('Registra'), findsNothing);
    await tester.tap(find.text('Chiudi'));
    await tester.pumpAndSettle();

    final button = find.byKey(const Key('guide-record'));
    bool enabled() =>
        button.evaluate().isNotEmpty &&
        tester.widget<ButtonStyleButton>(button).enabled;
    await tester.tap(find.text('Film dopo'));
    await _until(tester, enabled);
    // Blocked channel: no recording.
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Registrare sul server'), findsNothing);
    allowed = true;

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'soloperguardare');
    await tester.tap(find.text('Continua'));
    await _until(
      tester,
      () => find.textContaining('non accetta il token').evaluate().isNotEmpty,
    );
    await tester.enterText(find.byType(TextField), _token);
    await tester.tap(find.text('Continua'));
    await _until(
      tester,
      () => shown('In programma sul server, più 2 min prima e 10 min dopo'),
    );
    expect(server.recordings.single['channelId'], _channel);
    expect(server.recordings.single['title'], 'Film dopo');

    // Reopened, the card still knows and does not ask for the token again.
    await tester.tap(find.text('Chiudi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Film dopo'));
    await _until(tester, () => shown('Annulla la registrazione') && enabled());
    await tester.tap(button);
    await _until(tester, () => shown('Registrazione annullata'));
    expect(server.recordings, isEmpty);
    await tester.tap(find.text('Chiudi'));
    await tester.pumpAndSettle();

    // Already on air: it starts at once.
    await tester.tap(find.text('In corso'));
    await _until(tester, enabled);
    await tester.tap(button);
    await _until(tester, () => shown('Ferma la registrazione'));

    await tester.pumpWidget(const SizedBox());
    playback.dispose();
    lib.dispose();
    await tester.runAsync(() async {
      await server.http.close(force: true);
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });

  testWidgets('guida TV aggiunta a mano, poi eliminata', (tester) async {
    final t = (await tester.runAsync(testBackend))!;
    final file = File('${t.dir.path}/guida.xml')
      ..writeAsStringSync(xmltv([('uno.it', DateTime.now(), 'Prova')]));
    final lib = LibraryController(t.backend);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showGuidesDialog(context, lib),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    bool shown(String text) => find.textContaining(text).evaluate().isNotEmpty;
    await _until(tester, () => shown('Nessuna guida'));
    final fields = find.byType(TextField);
    final button = find.widgetWithText(FilledButton, 'Aggiungi');
    bool ready() => tester.widget<FilledButton>(button).enabled;
    Future<void> add() async {
      await _until(tester, ready);
      await tester.tap(button);
    }

    await tester.enterText(fields.first, '${t.dir.path}/manca.xml');
    await add();
    await _until(tester, () => shown('File non trovato'));
    await tester.enterText(fields.first, file.path);
    await tester.enterText(fields.last, 'Mia');
    await add();
    await _until(tester, () => shown('Aggiornata il'));
    await tester.enterText(fields.first, file.path);
    await add();
    await _until(tester, () => shown('Questa guida c\'è già'));
    await _until(tester, ready);
    await tester.tap(find.byTooltip('Elimina la guida Mia'));
    await _until(tester, () => shown('Nessuna guida'));

    // The link's credentials do not stay in the database.
    final location = await tester.runAsync(() async {
      await lib.addGuide(
        name: 'Rete',
        location: 'http://127.0.0.1:9/xmltv.php?username=io&password=segreta',
      );
      return (await lib.guides()).single.feed!.location;
    });
    expect(location, isNot(contains('segreta')));

    await tester.pumpWidget(const SizedBox());
    lib.dispose();
    await tester.runAsync(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
  });
}
