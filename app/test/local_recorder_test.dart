// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/reminders.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:stream_core/stream_core.dart';

import 'helpers.dart';

/// Lascia lavorare rete e isolate finché [done] non è vero.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 150 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(done(), isTrue);
}

void main() {
  setUp(() => HttpOverrides.global = null);

  testWidgets('registra senza server, con un solo collegamento, e rivede', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    // Sorgente: pacchetti TS senza fine; si contano i collegamenti.
    var links = 0;
    final source = (await tester.runAsync(
      () => HttpServer.bind('127.0.0.1', 0),
    ))!;
    await tester.runAsync(() async {
      source.listen((r) async {
        links++;
        r.response.bufferOutput = false;
        final packet = List.filled(188 * 20, 0)..[0] = 0x47;
        for (var i = 0; i < 20; i++) {
          packet[i * 188] = 0x47;
        }
        try {
          while (true) {
            r.response.add(packet);
            await r.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } on Object {
          // Chi ascoltava se n'è andato.
        }
      });
    });
    final base = 'http://127.0.0.1:${source.port}';
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-id="uno.it",Uno\n$base/uno.ts\n'
      '#EXTINF:-1 tvg-id="due.it",Due\n$base/due.ts\n',
    );
    final now = DateTime.now().toUtc();
    await tester.runAsync(
      () => t.backend.run(
        importXmltv(
          xmltv([
            ('uno.it', now.subtract(const Duration(minutes: 5)), 'In corso'),
            ('uno.it', now.add(const Duration(minutes: 50)), 'Film dopo'),
            ('uno.it', now.add(const Duration(minutes: 170)), 'Ancora dopo'),
          ]),
        ),
      ),
    );
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final settings = AppSettings()
      ..recordingsDir = '${t.dir.path}/registrazioni'
      ..infoBarSeconds = 0;
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    int? free = 100 * 1000 * 1000 * 1000;
    final recorder = (await tester.runAsync(
      () => LocalRecorder.start(
        library: lib,
        settings: settings,
        root: t.dir.path,
        directory: '${t.dir.path}/video',
        free: (_) async => free,
        checkEvery: const Duration(milliseconds: 100),
      ),
    ))!;
    addTearDown(
      () => tester.runAsync(() async {
        await recorder.close();
        await source.close(force: true);
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    final reminders = Reminders();
    addTearDown(reminders.dispose);
    await tester.pumpWidget(
      PalinsestraApp(
        reminders: reminders,
        library: lib,
        playback: playback,
        video: (_) => const SizedBox.expand(),
        settings: settings,
        recorder: recorder,
      ),
    );
    await _until(tester, () => find.text('Uno').evaluate().isNotEmpty);
    await tester.tap(find.text('Uno').first);
    await tester.pump();
    engine.ready();
    await tester.pump();
    expect(engine.opened.single, '$base/uno.ts');

    // Poco spazio: lo dice e non registra.
    final button = find.byKey(const Key('player-record'));
    free = 1000;
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('record-60')));
    await _until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(recorder.all, isEmpty);
    free = 100 * 1000 * 1000 * 1000;

    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('record-60')));
    await _until(tester, () => recorder.active);
    // Il player passa dal flusso condiviso.
    await _until(tester, () => engine.opened.length == 2);
    expect(engine.opened.last, startsWith('http://127.0.0.1:'));
    expect(engine.opened.last, isNot(startsWith(base)));
    final r = recorder.all.single;
    await _until(tester, () => recorder.sizeOf(r) > 0);
    // Anche chi guarda riceve dati, senza un secondo collegamento; senza la
    // chiave no.
    await tester.runAsync(() async {
      final client = HttpClient();
      final ok = await (await client.getUrl(Uri.parse(engine.opened.last)))
          .close();
      expect(ok.statusCode, 200);
      expect(await ok.first, isNotEmpty);
      final no = await (await client.getUrl(
        Uri.parse(engine.opened.last.split('?').first),
      )).close();
      expect(no.statusCode, 404);
      client.close(force: true);
    });
    expect(links, 1);

    // Nella zona del test (non in runAsync): lì è partita la registrazione.
    unawaited(recorder.stop(r));
    await _until(tester, () => r.state == RecordingState.done);
    expect(recorder.fileOf(r)!.path, startsWith('${t.dir.path}/registrazioni'));

    // Dalla pagina delle registrazioni la si guarda; non diventa "l'ultimo
    // canale".
    await tester.tap(find.byKey(const Key('open-recordings')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Registrate'), findsOneWidget);
    await tester.tap(find.byTooltip('Guarda ${r.title}'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened.last, recorder.fileOf(r)!.path);
    expect(find.text('Registrazioni'), findsNothing);

    // Dalla guida: programmata con i margini, poi annullata.
    final uno = lib.library!.root.allChannels.first;
    final film = EpgProgramme(
      channelId: 'uno.it',
      start: now.add(const Duration(minutes: 50)),
      stop: now.add(const Duration(minutes: 170)),
      titles: const [EpgText('Film dopo')],
    );
    await tester.runAsync(
      () => recorder.recordProgramme(uno, film, now: DateTime.now()),
    );
    final planned = recorder.find(uno, film)!;
    expect(planned.state, RecordingState.scheduled);
    expect(planned.before, const Duration(minutes: 2));
    expect(planned.after, const Duration(minutes: 10));
    await tester.runAsync(() => recorder.remove(planned));
    expect(recorder.find(uno, film), isNull);

    // Regola automatica: trova il film e lo mette in programma.
    await tester.runAsync(
      () => recorder.saveRule(const RecordRule(id: '1', text: 'film')),
    );
    await _until(tester, () => recorder.find(uno, film) != null);
    expect(recorder.find(uno, film)!.rule, '1');

    // Da un promemoria: "Registra", con l'avviso dei due collegamenti.
    final due = lib.library!.root.allChannels.last;
    final soon = DateTime.now().toUtc().add(const Duration(minutes: 1));
    reminders.add(
      Reminder(
        channelKey: due.key.value,
        channelName: 'Due',
        title: 'Notiziario',
        start: soon,
        stop: soon.add(const Duration(hours: 1)),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('reminder-record')));
    await _until(
      tester,
      () => recorder.all.any((r) => r.title == 'Notiziario'),
    );
    await _until(
      tester,
      () => find.textContaining('due collegamenti').evaluate().isNotEmpty,
    );
    expect(find.byKey(const Key('reminder-banner')), findsNothing);
    // Coi margini è già partita: si toglie nella zona del test, come sopra.
    unawaited(
      recorder.remove(recorder.all.firstWhere((r) => r.title == 'Notiziario')),
    );
    await _until(
      tester,
      () => !recorder.all.any((r) => r.title == 'Notiziario'),
    );

    // Elimina la registrazione, file compreso.
    final path = recorder.fileOf(r)!.path;
    await tester.runAsync(() => recorder.remove(r));
    expect(File(path).existsSync(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('pausa, salti e ritorno in diretta', (tester) async {
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    addTearDown(playback.dispose);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    addTearDown(
      () => tester.runAsync(() async {
        lib.dispose();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    final channel = lib.library!.root.allChannels.first;
    await playback.play(channel);
    engine.ready();
    await playback.setPaused(true);
    expect(engine.paused, isTrue);

    Timeline at(int s) => Timeline(
      position: Duration(seconds: s),
      start: const Duration(seconds: 100),
      end: const Duration(seconds: 200),
      live: true,
    );
    engine.line = at(150);
    await playback.seekBy(const Duration(seconds: -10));
    expect(engine.seeks.last, const Duration(seconds: 140));
    // Mai oltre ciò che c'è in memoria.
    await playback.seekBy(const Duration(seconds: -90));
    expect(engine.seeks.last, const Duration(seconds: 100));
    await playback.seekBy(const Duration(seconds: 80));
    expect(engine.seeks.last, const Duration(seconds: 190));
    expect(engine.paused, isFalse);
    // Già in diretta: niente salto.
    engine
      ..line = at(195)
      ..seeks.clear();
    await playback.goLive();
    expect(engine.seeks, isEmpty);

    // Cambiare canale toglie la pausa.
    await playback.setPaused(true);
    await playback.play(channel);
    expect(playback.paused, isFalse);

    // Una diretta chiusa subito dalla sorgente è un problema della variante.
    engine.ready();
    final opened = engine.opened.length;
    engine.end();
    expect(engine.opened.length, greaterThan(opened));
  });
}
