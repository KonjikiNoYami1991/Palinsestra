// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/stream_stats.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

void main() {
  late LibraryController lib;
  late AppSettings settings;
  late FakeEngine engine;
  late PlaybackController playback;

  Future<void> start(WidgetTester tester, {bool two = false}) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    lib = LibraryController(t.backend);
    settings = AppSettings();
    engine = FakeEngine();
    playback = PlaybackController(engine);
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
        settings: settings,
        video: (_) =>
            const ColoredBox(key: Key('video'), color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(() async {
      await lib.addSource(name: 'Prima', location: t.playlistFile.path);
      if (two) {
        final other = File('${t.dir.path}/seconda.m3u')
          ..writeAsStringSync(
            '#EXTM3U\n#EXTINF:-1 group-title="Cinema",Film Uno\n'
            'http://esempio.test/film1\n',
          );
        await lib.addSource(name: 'Seconda', location: other.path);
      }
    });
    await tester.pump();
  }

  Future<void> watch(WidgetTester tester, {bool variants = true}) async {
    final c = lib.visibleChannels.firstWhere((c) => c.isFlat != variants);
    await playback.play(c);
    engine.ready();
    await tester.pump();
  }

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byKey(const Key('player-tracks')),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      )
      .opacity;

  Future<TestGesture> mouse(WidgetTester tester) async {
    final m = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(m.removePointer);
    await m.addPointer(location: const Offset(900, 450));
    return m;
  }

  testWidgets('in the bar: variant written, − and + for channel and variant', (
    tester,
  ) async {
    await start(tester);
    await watch(tester);
    final c = playback.channel!;
    expect(
      find.textContaining('Variante 1 di ${c.variants.length}'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('osd-where')), findsOneWidget);

    await tester.tap(find.byKey(const Key('osd-variant-plus')));
    await tester.pump();
    expect(playback.channel!.key, c.key, reason: 'same channel');
    expect(playback.variantIndex, 1);
    expect(find.textContaining('Variante 2 di'), findsOneWidget);
    await tester.tap(find.byKey(const Key('osd-variant-minus')));
    await tester.pump();
    expect(playback.variantIndex, 0);
    // Going round, from the keyboard too.
    for (var i = 0; i < c.variants.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.pump();
    }
    expect(playback.variantIndex, 0);

    // From the list of variants, without opening the channel list.
    engine.ready();
    await tester.pump();
    await tester.tap(find.byKey(const Key('osd-variants')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2. ').last, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.ready();
    await tester.pumpAndSettle();
    expect(playback.variantIndex, 1);

    final list = lib.visibleChannels;
    final at = list.indexWhere((x) => x.key == c.key);
    await tester.tap(find.byKey(const Key('osd-channel-plus')));
    await tester.pump();
    expect(playback.channel!.key, list[(at + 1) % list.length].key);
    await tester.tap(find.byKey(const Key('osd-channel-minus')));
    // A second step right after the first waits a moment, see ZapDelay.
    await tester.pump(const Duration(milliseconds: 300));
    expect(playback.channel!.key, c.key);

    // Without variants there is nothing to choose.
    await watch(tester, variants: false);
    expect(find.byKey(const Key('osd-variant-plus')), findsNothing);
    expect(find.byKey(const Key('osd-channel-plus')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await playback.stop();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the bar appears near the edges, not before', (tester) async {
    await start(tester);
    await watch(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(opacity(tester), 0);
    final m = await mouse(tester);
    // Before, the bottom quarter was enough.
    for (final y in [700.0, 780.0, 130.0]) {
      await m.moveTo(Offset(900, y));
      await tester.pump();
      expect(opacity(tester), 0, reason: 'at $y it must not appear');
    }
    // Close, but not attached.
    await m.moveTo(const Offset(900, 850));
    await tester.pump();
    expect(opacity(tester), 1);
    await m.moveTo(const Offset(900, 450));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(opacity(tester), 0);
    await playback.stop();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets(
    'in full screen the list enters from the edge and leaves by itself',
    (tester) async {
      await start(tester);
      await watch(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      final video = tester.element(find.byKey(const Key('video')));
      final panel = find.byKey(const Key('edge-panel'));
      final m = await mouse(tester);
      await m.moveTo(const Offset(60, 450));
      await tester.pump(const Duration(milliseconds: 400));
      expect(panel, findsNothing);
      // Just passing by: it does not open.
      await m.moveTo(const Offset(10, 450));
      await tester.pump(const Duration(milliseconds: 50));
      await m.moveTo(const Offset(200, 450));
      await tester.pump(const Duration(milliseconds: 400));
      expect(panel, findsNothing);

      await m.moveTo(const Offset(10, 450));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(find.text('Tutti i canali'), findsOneWidget);
      expect(find.text('Radio Tre'), findsWidgets);

      // Just beyond the panel it stays, further right it goes away.
      await m.moveTo(const Offset(600, 450));
      await tester.pump(const Duration(milliseconds: 600));
      expect(panel, findsOneWidget);
      await m.moveTo(const Offset(700, 450));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(video.mounted, isTrue, reason: 'the video is not created again');

      // From the keyboard, and it waits for the mouse.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pumpAndSettle();
      await m.moveTo(const Offset(900, 460));
      await tester.pump(const Duration(milliseconds: 600));
      expect(panel, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(settings.showChannels, isTrue);
      expect(tester.takeException(), isNull);
      await playback.stop();
      await tester.pump(const Duration(seconds: 6));
    },
  );

  testWidgets('windowed: only with the columns hidden, and it can be pinned', (
    tester,
  ) async {
    await start(tester);
    final panel = find.byKey(const Key('edge-panel'));
    final m = await mouse(tester);
    await m.moveTo(const Offset(10, 450));
    await tester.pump(const Duration(milliseconds: 400));
    expect(panel, findsNothing);
    settings
      ..showGroups = false
      ..showChannels = false;
    await tester.pump();
    await m.moveTo(const Offset(12, 460));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    await tester.tap(find.byKey(const Key('pin-lists')));
    await tester.pump();
    await tester.pump();
    expect(settings.showGroups && settings.showChannels, isTrue);
    expect(panel, findsNothing);
    expect(find.text('Tutti i canali'), findsOneWidget);
  });

  testWidgets('a collapsed playlist leaves the second one right below', (
    tester,
  ) async {
    await start(tester, two: true);
    final first = lib.topGroups.first;
    final second = lib.topGroups.last;
    Finder row(String key) => find.byKey(ValueKey('group-$key'));
    final inside = lib.subgroups(first).first;
    expect(row(inside.pathKey), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('fold-${first.pathKey}')));
    await tester.pump();
    expect(row(inside.pathKey), findsNothing);
    expect(
      tester.getTopLeft(row(second.pathKey)).dy,
      moreOrLessEquals(tester.getBottomLeft(row(first.pathKey)).dy, epsilon: 1),
    );
    // It is remembered, and all the channels stay.
    expect(settings.closedGroups, {first.pathKey});
    expect(AppSettings.fromJson(settings.toJson()).closedGroups, {
      first.pathKey,
    });
    expect(lib.visibleChannels.any((c) => c.name == 'Radio Tre'), isTrue);

    // The chosen group is in there: it shows from outside.
    lib.selectGroup(inside.path);
    expect(lib.isShownAsSelected(first), isTrue);
    expect(lib.isShownAsSelected(second), isFalse);

    await tester.tap(find.byKey(const Key('fold-all')));
    await tester.pump();
    expect(lib.foldableGroups.every(lib.isClosed), isTrue);
    await tester.tap(find.byKey(const Key('fold-all')));
    await tester.pump();
    expect(lib.closedGroups, isEmpty);

    // And from the right click.
    await tester.tap(
      row(first.pathKey),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-fold')));
    await tester.pumpAndSettle();
    expect(lib.isClosed(first), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('right click: on the video and in the list', (tester) async {
    await start(tester);
    await watch(tester);
    await tester.pump(const Duration(seconds: 6));
    Future<void> right(Offset at) async {
      await tester.tapAt(
        at,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    await right(const Offset(1000, 450));
    expect(find.text('Canale successivo'), findsOneWidget);
    expect(find.text('Mostra link…'), findsOneWidget);
    // A submenu opens in place of the menu.
    await tester.tap(find.text('Varianti del canale in visione'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2. ').last, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.ready();
    await tester.pumpAndSettle();
    expect(playback.variantIndex, 1);

    // On a channel only its own menu, not the list's too.
    await right(tester.getCenter(find.text('Radio Tre').first));
    expect(find.text('Informazioni sul canale'), findsOneWidget);
    expect(find.text('Aggiungi playlist…'), findsNothing);
    await tester.tapAt(const Offset(1300, 850));
    await tester.pumpAndSettle();

    await playback.stop();
    await tester.pump();
    await right(const Offset(1000, 200));
    expect(find.text('Aggiungi playlist…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an error that is not retried by itself has its button', (
    tester,
  ) async {
    await start(tester);
    final due = lib.visibleChannels.firstWhere((c) => c.name == 'Due');
    final from = DateTime.now().subtract(const Duration(hours: 2));
    await playback.playReplay(
      due,
      title: 'Notiziario',
      start: from,
      end: from.add(const Duration(minutes: 30)),
    );
    engine.fail();
    await tester.pump();
    await tester.pump();
    expect(playback.retryAt, isNull);
    expect(find.text('Riprova'), findsOneWidget);
    await tester.tap(find.byKey(const Key('player-retry')));
    await tester.pump();
    expect(engine.opened, hasLength(2));
    expect(playback.replayTitle, 'Notiziario');
  });

  testWidgets('miniature and reduced window: single-row bar', (tester) async {
    await start(tester);
    await watch(tester);
    final small = find.byKey(const Key('osd-small'));
    expect(small, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    tester.view.physicalSize = const Size(480, 270);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(small, findsOneWidget);
    expect(tester.getSize(small).height, lessThanOrEqualTo(56));
    for (final k in ['player-tracks', 'osd-variants', 'player-screenshot']) {
      expect(find.byKey(Key(k)), findsNothing);
    }
    expect(find.byKey(const Key('player-mini')), findsOneWidget);
    final before = playback.channel!.key;
    await tester.tap(find.byKey(const Key('osd-channel-plus')));
    await tester.pump();
    expect(playback.channel!.key, isNot(before));
    engine.fail();
    await tester.pump();
    expect(find.byKey(const Key('player-retry')), findsOneWidget);
    tester.view.physicalSize = const Size(200, 120);
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Window large again: the whole bar comes back.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    tester.view.physicalSize = const Size(1400, 900);
    await tester.pump();
    await tester.pump();
    expect(small, findsNothing);
    expect(find.byKey(const Key('player-tracks')), findsOneWidget);
    await playback.stop();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the bar stays for the chosen seconds', (tester) async {
    await start(tester);
    settings.infoBarSeconds = 12;
    expect(
      AppSettings.fromJson(settings.toJson()).infoBarSeconds,
      12,
      reason: 'any number, not only the previous ones',
    );
    await watch(tester);
    await tester.pump(const Duration(seconds: 11));
    expect(opacity(tester), 1);
    await tester.pump(const Duration(seconds: 2));
    expect(opacity(tester), 0);

    // Even with the mouse leaving, if so desired.
    settings.infoBarStays = true;
    final m = await mouse(tester);
    await m.moveTo(const Offset(900, 500));
    await tester.pump();
    await m.moveTo(const Offset(900, 850));
    await tester.pump(const Duration(milliseconds: 300));
    expect(opacity(tester), 1);
    await m.moveTo(const Offset(900, 300));
    await tester.pump(const Duration(seconds: 5));
    expect(opacity(tester), 1);
    await tester.pump(const Duration(seconds: 8));
    expect(opacity(tester), 0);
    await playback.stop();
    await tester.pump(const Duration(seconds: 13));
  });

  test('bar: the labels only say what is known', () {
    expect(const StreamStats().summary, isEmpty);
    expect(
      const StreamStats(
        width: 1920,
        height: 1080,
        fps: 50,
        videoCodec: 'h264',
        audioCodec: 'eac3',
        audioChannels: 6,
        audioLanguage: 'ita',
        videoBitrate: 5.2e6,
        gamma: 'hlg',
      ).summary,
      [
        '1920×1080 Full HD',
        '50 fps',
        'H.264',
        'HDR HLG',
        'Dolby Digital+ 5.1 ITA',
        '5.2 Mbit/s',
      ],
    );
  });
}
