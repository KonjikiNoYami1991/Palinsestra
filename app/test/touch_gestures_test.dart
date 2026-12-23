// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/tracks.dart';
import 'package:palinsestra/src/ui/touch_gestures.dart';

import 'helpers.dart';

ChannelNode _channel() => LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,X\nhttp://s/x\n'),
      ),
    ])
    .root
    .allChannels
    .first;

void main() {
  testWidgets('gesti col dito: volume, luminosità, tempo, canali, pizzico', (
    tester,
  ) async {
    final player = PlaybackController(FakeEngine());
    addTearDown(player.dispose);
    final window = FakeWindow()..light = 0.5;
    final zaps = <int>[];
    var taps = 0, full = 0;
    Future<void> show({bool enabled = true}) => tester.pumpWidget(
      MaterialApp(
        home: TouchGestures(
          playback: player,
          window: window,
          enabled: enabled,
          onTap: () => taps++,
          onDoubleTap: () => full++,
          onZap: zaps.add,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await player.play(_channel());
    await show();
    await tester.pump();

    Future<void> drag(Offset from, Offset by) async {
      final g = await tester.startGesture(from);
      for (var i = 0; i < 10; i++) {
        await g.moveBy(by / 10);
      }
      await g.up();
      await tester.pump();
    }

    // 800×600: a destra il volume, a sinistra la luminosità.
    await drag(const Offset(700, 200), const Offset(0, 200));
    expect(player.volume, inExclusiveRange(60, 80));
    expect(find.textContaining('Volume'), findsOneWidget);
    await drag(const Offset(100, 300), const Offset(0, -150));
    expect(window.light, inExclusiveRange(0.6, 0.8));
    await drag(const Offset(300, 300), const Offset(300, 0));
    expect(find.textContaining('+'), findsOneWidget);

    // Due dita in su: canale dopo, una volta sola.
    final a = await tester.startGesture(const Offset(300, 500), pointer: 11);
    final b = await tester.startGesture(const Offset(500, 500), pointer: 12);
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(0, -20));
      await b.moveBy(const Offset(0, -20));
    }
    await a.up();
    await b.up();
    expect(zaps, [1]);

    // Pizzico in fuori: l'immagine riempie.
    final c = await tester.startGesture(const Offset(350, 300), pointer: 13);
    final d = await tester.startGesture(const Offset(450, 300), pointer: 14);
    for (var i = 0; i < 10; i++) {
      await c.moveBy(const Offset(-15, 0));
      await d.moveBy(const Offset(15, 0));
    }
    await c.up();
    await d.up();
    expect(player.aspect.value, VideoAspect.fill);
    await tester.pump(const Duration(seconds: 1));

    Future<void> twice(Offset at, {PointerDeviceKind? kind}) async {
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(at, kind: kind ?? PointerDeviceKind.touch);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 400));
    }

    await twice(const Offset(50, 300));
    expect(find.text('−10 s'), findsOneWidget);
    expect(full, 0);
    await twice(const Offset(400, 300));
    await twice(const Offset(50, 300), kind: PointerDeviceKind.mouse);
    expect(full, 2);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 1);

    // Spenti: niente trascinamenti.
    await show(enabled: false);
    final before = player.volume;
    await drag(const Offset(700, 200), const Offset(0, 200));
    expect(player.volume, before);
    await tester.pump(const Duration(seconds: 1));
  });
}
