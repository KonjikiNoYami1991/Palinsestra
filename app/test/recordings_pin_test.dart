// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/local_recorder.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/server_recorder.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  setUp(() => HttpOverrides.global = null);

  test('two recordings with the same title: the PIN for each', () async {
    ChannelNode film(String id) => ServerRecorder.asChannel(
      ServerRecording(
        id: id,
        channelId: '0' * 20,
        title: 'Vietato',
        start: DateTime.utc(2026, 12, 19, 21),
        stop: DateTime.utc(2026, 12, 19, 23),
        state: 'done',
        url: 'http://192.168.1.5:8750/recordings/$id?token=t',
      ),
    );
    final asked = <String>[];
    final p = PlaybackController(FakeEngine())
      ..gate = (c) async {
        asked.add(c.key.value);
        return true;
      };
    addTearDown(p.dispose);
    await p.play(film('1'));
    await p.play(film('2'));
    expect(asked, hasLength(2));
    expect(p.channel!.name, 'Vietato');
  });

  testWidgets('recording of a blocked channel: the PIN, also when the channel '
      'has left the playlists, and again after locking', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'P', location: t.playlistFile.path),
    );
    final parental = ParentalControl();
    await tester.runAsync(() => parental.setPin('2468'));
    parental.setChannelLocked(
      lib.visibleChannels.firstWhere((c) => c.name == 'Due'),
      true,
    );
    // The index of the recordings, with one of "Due".
    final id = (await tester.runAsync(() async {
      final r = await LocalRecorder.start(
        library: lib,
        settings: AppSettings(),
        root: t.dir.path,
        directory: '${t.dir.path}/video',
        free: (_) async => 1 << 50,
      );
      final id = r
          .channelOf(lib.visibleChannels.firstWhere((c) => c.name == 'Due'))!
          .id;
      await r.close();
      return id;
    }))!;
    Directory('${t.dir.path}/video').createSync(recursive: true);
    File('${t.dir.path}/video/a.ts').writeAsBytesSync(List.filled(1880, 71));
    final end = DateTime.now().toUtc().subtract(const Duration(hours: 1));
    File('${t.dir.path}/recordings.json').writeAsStringSync(
      jsonEncode([
        {
          'id': '1',
          'channelId': id,
          'channel': 'Due',
          'title': 'Vietato',
          'start': end.subtract(const Duration(hours: 1)).toIso8601String(),
          'stop': end.toIso8601String(),
          'state': 'done',
          'file': 'a.ts',
        },
      ]),
    );
    final recorder = (await tester.runAsync(
      () => LocalRecorder.start(
        library: lib,
        settings: AppSettings(),
        root: t.dir.path,
        directory: '${t.dir.path}/video',
        free: (_) async => 1 << 50,
      ),
    ))!;
    addTearDown(
      () => tester.runAsync(() async {
        await recorder.close();
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const SizedBox(),
        parental: parental,
        recorder: recorder,
      ),
    );
    Future<void> settle([int n = 5]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    Future<void> watch() async {
      await tester.tap(find.byTooltip('Registrazioni (H)').first);
      await settle();
      await tester.tap(find.byTooltip('Guarda Vietato'));
      await settle();
    }

    final pin = find.byKey(const Key('parental-pin'));
    Future<void> typePin() async {
      await tester.enterText(pin, '2468');
      await tester.tap(find.byKey(const Key('parental-unlock')));
      // The PIN is slow to check on purpose.
      for (var i = 0; i < 200 && pin.evaluate().isNotEmpty; i++) {
        await settle(1);
      }
      await settle();
    }

    // In the playlists: the PIN is asked for.
    await watch();
    expect(pin, findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await settle();
    expect(engine.opened, isEmpty);
    await tester.tap(find.byTooltip('Guarda Vietato'));
    await settle();
    await typePin();
    expect(engine.opened, hasLength(1));
    expect(find.byTooltip('Guarda Vietato'), findsNothing, reason: 'closed');

    // Locked again: it does not go on, nor can it be taken up again.
    parental.lockNow();
    await settle();
    expect(playback.channel, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle();
    expect(engine.opened, hasLength(1));
    expect(pin, findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await settle();

    // The provider no longer gives that channel.
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n#EXTINF:-1 tvg-id="uno.it",Uno\nhttp://flussi.example/uno\n',
    );
    await tester.runAsync(() => lib.refreshNow(sourceId: lib.sources.first.id));
    await settle();
    expect(lib.visibleChannels.map((c) => c.name), ['Uno']);
    await watch();
    expect(engine.opened, hasLength(1), reason: 'blocked, and no PIN typed');
    expect(pin, findsOneWidget);
    await typePin();
    expect(engine.opened, hasLength(2));
    parental.lockNow();
  });
}
