// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/screenshot.dart';

import 'helpers.dart';

void main() {
  test('nome del file senza caratteri vietati', () {
    final at = DateTime(2026, 12, 19, 21, 5, 9);
    expect(
      screenshotName('Rai 1 HD / "Prova"?', at),
      'palinsestra-Rai-1-HD-Prova-20261219-210509.png',
    );
    expect(screenshotName(':::', at), 'palinsestra-video-20261219-210509.png');
  });

  testWidgets('fotogramma salvato e percorso scritto', (tester) async {
    final dir = Directory.systemTemp.createTempSync('shots');
    addTearDown(() => dir.deleteSync(recursive: true));
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final channel = LibraryBuilder()
        .build([
          LoadedPlaylist(
            const PlaylistSource(
              id: 'a',
              name: 'A',
              kind: SourceKind.url,
              location: 'http://a',
            ),
            M3uDocument.parseString('#EXTINF:-1,Canale\nhttp://s/1\n'),
          ),
        ])
        .root
        .allChannels
        .single;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  takeScreenshot(context, playback, folder: () async => dir),
              child: const Text('scatta'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => playback.play(channel));
    await tester.runAsync(() async {
      await tester.tap(find.text('scatta'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    final files = dir.listSync().whereType<File>().toList();
    expect(files, hasLength(1));
    expect(files.single.readAsBytesSync(), engine.frame);
    expect(find.textContaining('Immagine salvata in'), findsOneWidget);

    engine.frame = null;
    await tester.runAsync(() async {
      await tester.tap(find.text('scatta'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('Nessun fotogramma da salvare'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    playback.dispose();
  });
}
