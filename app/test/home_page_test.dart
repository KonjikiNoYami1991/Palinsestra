// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/player_pane.dart';

import 'helpers.dart';

/// The main window in the cases that are easily forgotten: focus lost, keys
/// held down, playlists that fail or go away.
void main() {
  late LibraryController lib;
  late PlaybackController playback;
  late FakeEngine engine;
  late FakeWindow window;
  late AppSettings settings;
  late String source;

  Future<void> start(
    WidgetTester tester, {
    String? m3u,
    String? location,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    if (m3u != null) t.playlistFile.writeAsStringSync(m3u);
    lib = LibraryController(t.backend);
    engine = FakeEngine();
    playback = PlaybackController(engine);
    window = FakeWindow();
    settings = AppSettings();
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: window,
        settings: settings,
      ),
    );
    source = (await tester.runAsync(
      () => lib.addSource(
        name: 'Prova',
        location: location ?? t.playlistFile.path,
      ),
    ))!;
    await tester.pump();
  }

  Finder search() => find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        (w.decoration?.hintText ?? '').startsWith('Cerca canale'),
  );

  Future<void> click(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// What the bar would show for each channel in the list.
  Map<String, String?> numbers(WidgetTester tester) => {
    for (final c in lib.visibleChannels)
      c.name: tester
          .widget<PlayerPane>(find.byType(PlayerPane))
          .guide
          .number(c),
  };

  String many(int n) =>
      '#EXTM3U\n${[for (var i = 0; i < n; i++) '#EXTINF:-1,C$i\nhttp://x/$i\n'].join()}';

  group('the keys work once out of the search', () {
    const desktops = TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    });

    testWidgets('choosing a channel with the mouse', (tester) async {
      await start(tester);
      await click(tester, search());
      await tester.enterText(search(), 'due');
      await tester.pump();
      await click(tester, find.widgetWithText(ListTile, 'Due'));
      expect(engine.opened.last, endsWith('/due'));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(lib.query, 'due');
      expect(window.fullscreen, [true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(window.fullscreen, [true, false]);
    }, variant: desktops);

    testWidgets('hiding the column', (tester) async {
      await start(tester);
      await click(tester, search());
      await click(tester, find.byKey(const Key('hide-channels')));
      expect(search(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(window.fullscreen, [true]);
    }, variant: desktops);

    testWidgets('but while typing the letters go in the search', (
      tester,
    ) async {
      await start(tester);
      await click(tester, search());
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(window.fullscreen, isEmpty);
      expect(
        tester.widget<TextField>(search()).focusNode!.hasPrimaryFocus,
        isTrue,
      );
    }, variant: desktops);
  });

  testWidgets('a key held a moment too long switches once; volume goes on', (
    tester,
  ) async {
    await start(tester);
    Future<List<bool>> hold(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.pump(const Duration(milliseconds: 500));
      final taken = [
        for (var i = 0; i < 3; i++) await tester.sendKeyRepeatEvent(key),
      ];
      await tester.sendKeyUpEvent(key);
      await tester.pump();
      return taken;
    }

    expect(await hold(LogicalKeyboardKey.keyF), [
      true,
      true,
      true,
    ], reason: 'the repeats go no further: no beep, nothing scrolls');
    expect(window.fullscreen, [true]);
    await hold(LogicalKeyboardKey.keyF);
    expect(window.fullscreen, [true, false]);

    final before = playback.volume;
    await hold(LogicalKeyboardKey.minus);
    expect(playback.volume, before - 20);
  });

  testWidgets('a key held down, or the wheel, opens only the first channel and '
      'the last', (tester) async {
    await start(tester, m3u: many(50));
    await playback.play(lib.visibleChannels.first);
    await tester.pump();
    engine.opened.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.pageDown);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 33));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.pageDown);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(engine.opened, ['http://x/1']);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.byKey(const Key('channel-number')),
          matching: find.byType(Column),
        ),
        matching: find.text('C31'),
      ),
      findsOneWidget,
      reason: 'the names go by',
    );
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened, ['http://x/1', 'http://x/31']);
    expect(find.byKey(const Key('channel-number')), findsNothing);

    // One press at a time opens at once.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    expect(engine.opened.last, 'http://x/30');
    await tester.pump(const Duration(seconds: 1));

    settings.wheelZaps = true;
    await tester.pump();
    engine.opened.clear();
    final video = tester.getCenter(find.byType(PlayerPane));
    for (var i = 0; i < 10; i++) {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: video, scrollDelta: const Offset(0, 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened, ['http://x/31', 'http://x/40']);
  });

  testWidgets('going back from a channel that is not in the list opens the '
      'last one', (tester) async {
    await start(tester, m3u: many(5));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened.last, 'http://x/4');
  });

  testWidgets('removing the last playlist stops what was being watched', (
    tester,
  ) async {
    await start(tester);
    await playback.play(lib.library!.allChannels.first);
    engine.ready();
    await tester.pump();
    expect(find.byType(PlayerPane), findsOneWidget);
    await tester.runAsync(() => lib.removeSource(source));
    await tester.pump();
    expect(find.text('Nessuna playlist'), findsOneWidget);
    expect(playback.channel, isNull);
    expect(engine.stops, greaterThan(0));
  });

  testWidgets('the number in the bar is the one to type', (tester) async {
    await start(
      tester,
      m3u:
          '#EXTM3U\n'
          '#EXTINF:-1 tvg-chno="5",Cinque\nhttp://x/5\n'
          '#EXTINF:-1,Senza\nhttp://x/senza\n',
    );
    expect(numbers(tester), {'Cinque': '5', 'Senza': null});
  });

  testWidgets('without numbers in the playlist the place counts, unless the '
      'user gave it to another channel', (tester) async {
    await start(tester, m3u: many(3));
    expect(numbers(tester), {'C0': '1', 'C1': '2', 'C2': '3'});
    // It goes to the top: C0 is now the second, but 2 opens C2.
    lib.setNumber(lib.visibleChannels[2], 2);
    await tester.pump();
    expect(numbers(tester), {'C2': '2', 'C0': null, 'C1': '3'});
  });

  testWidgets(
    'a playlist that does not load says why, and can be tried again',
    (tester) async {
      await start(tester, location: 'http://127.0.0.1:9/lista.m3u');
      expect(lib.visibleChannels, isEmpty);
      expect(find.textContaining(lib.errors.values.single), findsOneWidget);
      expect(find.textContaining('"Prova" non si è caricata'), findsOneWidget);

      await tester.tap(find.byKey(const Key('failed-retry')));
      await tester.pump();
      expect(find.text('Caricamento…'), findsOneWidget);
      for (var i = 0; i < 100 && lib.loading; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byKey(const Key('failed-retry')), findsOneWidget);

      await tester.tap(find.byKey(const Key('failed-playlists')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Gestore playlist'), findsWidgets);
    },
  );

  testWidgets('in a huge library the search waits for the end of the word; not '
      'with Enter, nor when cleared', (tester) async {
    await start(tester, m3u: many(10001));
    await tester.enterText(search(), 'c9999');
    await tester.pump();
    expect(lib.query, isEmpty);
    await tester.pump(const Duration(milliseconds: 150));
    expect(lib.query, 'c9999');

    await tester.enterText(search(), 'c12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(lib.query, 'c12');
    await tester.enterText(search(), '');
    expect(lib.query, isEmpty);
    await tester.pump();
  });
}
