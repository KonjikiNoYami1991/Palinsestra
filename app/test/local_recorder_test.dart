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

/// Lets network and isolates work until [done] is true.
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

  test('a protected channel is recorded from the open copy, if there is one', () async {
    final t = await testBackend();
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n'
      '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
      '#KODIPROP:inputstream.adaptive.license_key=https://l.invalid/k\n'
      '#EXTINF:-1 tvg-id="uno.it" group-title="A",Uno\nhttp://x.invalid/u.mpd\n'
      '#EXTINF:-1 tvg-id="uno.it" group-title="B",Uno HD\n'
      'http://x.invalid/u.ts\n',
    );
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'Prova', location: t.playlistFile.path);
    final recorder = await LocalRecorder.start(
      library: lib,
      settings: AppSettings(),
      root: t.dir.path,
      directory: '${t.dir.path}/video',
      free: (_) async => 1 << 50,
    );
    addTearDown(() async {
      await recorder.close();
      lib.dispose();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final all = recorder.index.channels;
    final uno = all.firstWhere((c) => c.node.name == 'Uno').node;
    expect(recorder.canRecord(uno), isTrue);
    // The copy is behind the PIN: it is not used in its place.
    recorder.locked = (c) => c.name == 'Uno HD';
    expect(recorder.canRecord(uno), isFalse);
    expect(recorder.recordingProblem(uno), ServedChannel.notRecordedDrm);
  });

  testWidgets('records without a server, with a single connection, and replays', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    // Source: endless TS packets; connections are counted.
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
          // The listener has gone.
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

    // Little space: it says so and does not record.
    final button = find.byKey(const Key('player-record'));
    free = 1000;
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Lo registra questo dispositivo'), findsOne);
    await tester.tap(find.byKey(const Key('record-60')));
    await _until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(recorder.all, isEmpty);
    free = 100 * 1000 * 1000 * 1000;

    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('record-60')));
    await _until(tester, () => recorder.active);
    // The player moves to the shared stream.
    await _until(tester, () => engine.opened.length == 2);
    expect(engine.opened.last, startsWith('http://127.0.0.1:'));
    expect(engine.opened.last, isNot(startsWith(base)));
    final r = recorder.all.single;
    await _until(tester, () => recorder.sizeOf(r) > 0);
    // The viewer receives data too, without a second connection; without the
    // key, no.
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

    // In the test's zone (not in runAsync): that is where the recording
    // started.
    unawaited(recorder.stop(r));
    await _until(tester, () => r.state == RecordingState.done);
    expect(recorder.fileOf(r)!.path, startsWith('${t.dir.path}/registrazioni'));

    // It can be watched from the recordings page; it does not become "the last
    // channel".
    await tester.tap(find.byKey(const Key('open-recordings')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Registrate'), findsOneWidget);
    final watch = find.byTooltip('Guarda ${r.title}');
    await _until(tester, () => watch.evaluate().isNotEmpty);
    await tester.tap(watch);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened.last, recorder.fileOf(r)!.path);
    expect(find.text('Registrazioni'), findsNothing);

    // From the guide: scheduled with the margins, then cancelled.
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

    // Automatic rule: it finds the film and schedules it.
    await tester.runAsync(
      () => recorder.saveRule(const RecordRule(id: '1', text: 'film')),
    );
    await _until(tester, () => recorder.find(uno, film) != null);
    expect(recorder.find(uno, film)!.rule, '1');

    // From a reminder: "Record", with the notice about two connections.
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
    // With the margins it has already started: remove it in the test's zone, as
    // above.
    unawaited(
      recorder.remove(recorder.all.firstWhere((r) => r.title == 'Notiziario')),
    );
    await _until(
      tester,
      () => !recorder.all.any((r) => r.title == 'Notiziario'),
    );

    // Deletes the recording, file included.
    final path = recorder.fileOf(r)!.path;
    await tester.runAsync(() => recorder.remove(r));
    expect(File(path).existsSync(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('pause, seeks and back to live', (tester) async {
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
    // Never beyond what is in memory.
    await playback.seekBy(const Duration(seconds: -90));
    expect(engine.seeks.last, const Duration(seconds: 100));
    await playback.seekBy(const Duration(seconds: 80));
    expect(engine.seeks.last, const Duration(seconds: 190));
    expect(engine.paused, isFalse);
    // Already live: no jump.
    engine
      ..line = at(195)
      ..seeks.clear();
    await playback.goLive();
    expect(engine.seeks, isEmpty);

    // Changing channel unpauses.
    await playback.setPaused(true);
    await playback.play(channel);
    expect(playback.paused, isFalse);

    // A live stream closed at once by the source is a problem of the variant.
    engine.ready();
    final opened = engine.opened.length;
    engine.end();
    expect(engine.opened.length, greaterThan(opened));
  });
}
