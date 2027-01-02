// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/tracks.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  test('names of the tracks and language codes', () {
    const a = MediaTrack(kind: TrackKind.audio, id: '1', language: 'ITA');
    expect(a.label(0), 'Italiano');
    const b = MediaTrack(
      kind: TrackKind.audio,
      id: '2',
      language: 'eng',
      title: 'Audiodescrizione',
      codec: 'ac3',
    );
    expect(b.label(1), 'Inglese · Audiodescrizione (ac3)');
    expect(
      const MediaTrack(kind: TrackKind.subtitle, id: '3').label(2),
      'Traccia 3',
    );
    expect(languageName('xyz'), 'xyz');
    expect(languageName(' '), isNull);
    expect(languageCodes('fra'), ['fra', 'fr', 'fre']);
    expect(languageCodes(null), isEmpty);
  });

  test('picture fit in rotation', () {
    final p = PlaybackController(FakeEngine());
    for (final expected in [...VideoAspect.values.skip(1), VideoAspect.auto]) {
      p.cycleAspect();
      expect(p.aspect.value, expected);
    }
    p.dispose();
  });

  testWidgets('audio and subtitles window, T and R keys', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine()
      ..trackList = const [
        MediaTrack(
          kind: TrackKind.audio,
          id: '1',
          language: 'ita',
          selected: true,
        ),
        MediaTrack(kind: TrackKind.audio, id: '2', language: 'eng'),
        MediaTrack(kind: TrackKind.subtitle, id: '3', language: 'ita'),
      ];
    final playback = PlaybackController(engine);
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 500));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Audio, sottotitoli e immagine'), findsOneWidget);
    await tester.tap(find.byKey(const Key('track-audio-2')));
    await tester.tap(find.byKey(const Key('track-subtitle-3')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('track-subtitle-none')));
    await tester.pump();
    expect(engine.selectedTracks, [
      (TrackKind.audio, '2'),
      (TrackKind.subtitle, '3'),
      (TrackKind.subtitle, null),
    ]);
    await tester.tap(find.text('Chiudi'));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    expect(playback.aspect.value, VideoAspect.wide);
    expect(find.text('Immagine: 16:9'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    engine.ready(); // no wait for the source left behind
    await tester.pump();
  });
}
