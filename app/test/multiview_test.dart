// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/engine_slot.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/multiview.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/pip.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/app_menu.dart';
import 'package:palinsestra/src/ui/home_page.dart' show UnlessTyping;
import 'package:palinsestra/src/ui/multiview_page.dart';

import 'helpers.dart';

/// A WorldLiveTV component that takes as long as the test wants.
class _SlowResolver implements PluginResolver {
  final ready = Completer<void>();

  @override
  bool handles(String url) => true;

  @override
  Future<ResolvedStream> resolve(String url) async {
    await ready.future;
    return const ResolvedStream(url: 'http://cdn/slow');
  }
}

void main() {
  tearDown(() => ServerLocks.shared.lock());

  late LibraryController lib;
  late FakeEngine engine;
  late PlaybackController playback;
  late List<FakeEngine> tiles;
  late PipSession pip;

  /// The app with four channels; [V] opens the multiview.
  Future<void> start(
    WidgetTester tester, {
    AppSettings? settings,
    ParentalControl? parental,
    PluginResolver? resolver,
    String? m3u,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    if (m3u != null) t.playlistFile.writeAsStringSync(m3u);
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    lib = LibraryController(t.backend);
    final slot = EngineSlot(engine = FakeEngine());
    playback = PlaybackController(slot);
    tiles = [];
    pip = PipSession(
      main: playback,
      mainSlot: slot,
      createEngine: FakeEngine.new,
      video: (_, _) => const SizedBox(),
      settings: settings ?? AppSettings(),
    );
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
        settings: settings,
        parental: parental,
        pip: pip,
        multiview: MultiviewSupport(
          createEngine: () {
            final e = FakeEngine();
            tiles.add(e);
            return e;
          },
          pluginResolver: resolver,
          video: (_, _) => const ColoredBox(color: Color(0xFF101010)),
        ),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  bool selected(WidgetTester tester, int tile) => tester
      .widget<Semantics>(find.byKey(Key('multiview-tile-$tile')))
      .properties
      .selected!;

  testWidgets('it opens at once and only once, even with slow channels', (
    tester,
  ) async {
    final resolver = _SlowResolver();
    await start(tester, resolver: resolver);
    final slow = lib.visibleChannels.firstWhere((c) => c.name == 'Plugin');
    unawaited(playback.play(slow));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Multiview'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tiles, hasLength(4));

    // Closed while the channel is still on its way: it opens nothing more.
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Multiview'), findsNothing);
    resolver.ready.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(tiles.first.opened, isEmpty);
    expect(playback.channel?.key, slow.key);
  });

  testWidgets('the tiles follow the preferences', (tester) async {
    await start(
      tester,
      settings: AppSettings(hardwareDecoding: false, qualityLimit: 480)
        ..audioLanguage = 'ita',
    );
    await playback.play(lib.visibleChannels.first);
    await press(tester, LogicalKeyboardKey.keyV);
    expect(engine.hardwareDecoding, isFalse);
    for (final e in tiles) {
      expect(e.hardwareDecoding, isFalse);
      expect(e.qualityLimit, 480);
      expect(e.languages?.$1, contains('it'));
      e.ready();
    }
    await tester.pump();
  });

  testWidgets('arrows, OK and buttons, with a remote control without digits', (
    tester,
  ) async {
    await start(tester);
    await press(tester, LogicalKeyboardKey.keyV);
    expect(selected(tester, 0), isTrue);

    // Two arrows: the tile at the bottom right, and its channel.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(selected(tester, 3), isTrue);
    expect([for (final e in tiles) e.volume], [0, 0, 0, 100]);
    await press(tester, LogicalKeyboardKey.select);
    expect(UnlessTyping.typing, isTrue, reason: 'the cursor is in the search');
    await tester.tap(find.widgetWithText(ListTile, 'Due'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tiles[3].opened, ['http://flussi.example/due']);
    expect(tiles[0].opened, isEmpty);

    // With the mouse too, and back to the same tile.
    await tester.tap(find.text('Scegli un canale').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(UnlessTyping.typing, isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    expect(selected(tester, 2), isTrue);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(selected(tester, 3), isTrue);

    // OK on a button is that button; after the choice the arrows go on.
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    final layout = find.byKey(const Key('multiview-layout'));
    expect(
      Focus.of(tester.element(find.byIcon(Icons.dashboard_outlined))).hasFocus,
      isTrue,
      reason: '${FocusManager.instance.primaryFocus}',
    );
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byKey(const Key('multiview-search')), findsNothing);
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<MultiviewLayout>,
        'Due affiancati',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(layout, findsOneWidget);
    expect(tiles.where((e) => e.stops > 0), hasLength(2));
    await press(tester, LogicalKeyboardKey.digit1);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(selected(tester, 1), isTrue);

    // F held down enlarges once.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('multiview-tile-0')), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(selected(tester, 0), isTrue);
  });

  testWidgets('PgDn held down does not open every channel it passes', (
    tester,
  ) async {
    await start(
      tester,
      m3u:
          '#EXTM3U\n'
          '${[for (var i = 0; i < 50; i++) '#EXTINF:-1,C$i\nhttp://x/$i\n'].join()}',
    );
    await press(tester, LogicalKeyboardKey.keyV);
    // An empty tile going back starts from the last channel.
    await press(tester, LogicalKeyboardKey.pageUp);
    expect(tiles.first.opened, ['http://x/49']);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.pageDown);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 33));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.pageDown);
    }
    await tester.pump();
    expect(find.text('C9'), findsOneWidget, reason: 'the name goes by');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.pageDown);
    // It opens in that tile even if another one is chosen right away.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump(const Duration(seconds: 1));
    expect(tiles.first.opened.skip(1), ['http://x/0', 'http://x/9']);
    expect(tiles[1].opened, isEmpty);
  });

  testWidgets('blocked channels: one PIN at a time, and closed with the lock', (
    tester,
  ) async {
    final parental = ParentalControl();
    final settings = AppSettings();
    await start(tester, parental: parental, settings: settings);
    final [a, b, ...] = lib.visibleChannels;
    settings.saveMultiview('two', [a.key.value, b.key.value]);
    await tester.runAsync(() => parental.setPin('1234'));
    parental
      ..setChannelLocked(a, true)
      ..setChannelLocked(b, true);
    await press(tester, LogicalKeyboardKey.keyV);
    expect(find.textContaining('è bloccato'), findsOneWidget);
    await tester.runAsync(() => parental.unlock('1234'));
    await tester.tap(find.text('Annulla'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('è bloccato'), findsNothing);
    expect([for (final e in tiles) e.opened.length], [0, 1]);

    parental.lockNow(); // the unlock has expired
    await tester.pump();
    expect(tiles[1].stops, 1);
    expect(find.text('Scegli un canale'), findsNWidgets(2));
    await press(tester, LogicalKeyboardKey.escape);
  });

  testWidgets('"Block right away" closes those blocked by their server too', (
    tester,
  ) async {
    final parental = ParentalControl();
    String server(int n, String mark) =>
        '#EXTINF:-1$mark,S$n\n'
        'http://127.0.0.1:9/stream/${'$n'.padLeft(20, '0')}?token=t\n';
    const pin = ' ${ParentalView.attribute}="1"';
    await start(
      tester,
      parental: parental,
      m3u: '#EXTM3U\n${server(1, pin)}${server(2, pin)}${server(3, '')}',
    );
    await tester.runAsync(() => parental.setPin('1234'));
    Future<void> lock() async {
      await tester.runAsync(() => parental.unlock('1234'));
      await tester.pump();
      MenuCommand? command(List<MenuEntry> menus) {
        for (final m in menus) {
          if (m is MenuCommand && m.label == 'Blocca subito con il PIN') {
            return m;
          }
          if (m is MenuGroup) {
            if (command(m.entries) case final c?) return c;
          }
        }
        return null;
      }

      // On a Mac the menus stay at hand with the multiview open.
      final bar = tester.widget<AppMenuBar>(
        find.byType(AppMenuBar, skipOffstage: false),
      );
      command(bar.menus)!.onSelected!();
      await tester.pump();
    }

    final [a, b, c] = lib.visibleChannels;
    await playback.play(c);
    await pip.add(a);
    await pip.add(b);
    await tester.pump();
    expect(pip.tiles, hasLength(2));
    await lock();
    expect(pip.tiles, isEmpty);
    expect(playback.channel?.key, c.key, reason: 'not blocked');

    await playback.play(a);
    await press(tester, LogicalKeyboardKey.keyV);
    expect(tiles.first.opened, hasLength(1));
    await lock();
    expect(tiles.first.stops, 1);
    await press(tester, LogicalKeyboardKey.escape);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  test('tiles, audio from only one, layouts', () async {
    final engines = <FakeEngine>[];
    final session = MultiviewSession(
      MultiviewSupport(
        createEngine: () {
          final e = FakeEngine();
          engines.add(e);
          return e;
        },
        video: (_, _) => const SizedBox(),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(session.tiles, hasLength(4));
    expect([for (final e in engines) e.volume], [100, 0, 0, 0]);

    session.select(2);
    await Future<void>.delayed(Duration.zero);
    expect([for (final e in engines) e.volume], [0, 0, 100, 0]);
    session.select(1, audio: false);
    expect(session.audioTile, 2);
    expect(session.selected, 1);

    session.layout = MultiviewLayout.two;
    expect(session.tiles, hasLength(2));
    expect(session.audioTile, 0, reason: 'tile 3 no longer exists');
    session.toggleMaximized();
    expect(session.maximized, 1);
    session.dispose();
  });

  testWidgets('from the player to multiview and back', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    final playback = PlaybackController(engine);
    final tiles = <FakeEngine>[];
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
        multiview: MultiviewSupport(
          createEngine: () {
            final e = FakeEngine();
            tiles.add(e);
            return e;
          },
          video: (_, _) => const ColoredBox(color: Color(0xFF101010)),
        ),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(engine.opened.last, 'http://flussi.example/tre');

    await tester.tap(find.byKey(const Key('open-multiview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Multiview'), findsOneWidget);
    expect(playback.channel, isNull, reason: 'the main player stops');
    expect(tiles.first.opened.single, 'http://flussi.example/tre');
    expect(find.text('Scegli un canale'), findsNWidgets(3));

    // Tile 2, then Enter: list with search.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byKey(const Key('multiview-search')), 'due');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tiles[1].opened.single, 'http://flussi.example/due');
    expect(tiles[1].volume, 100);
    expect(tiles[0].volume, 0);

    // PgDn changes channel only in the chosen tile.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(tiles[1].opened, hasLength(2));
    expect(tiles[0].opened, hasLength(1));

    // Esc: back to the player with the channel of the tile with the audio.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Multiview'), findsNothing);
    expect(engine.opened.last, tiles[1].opened.last);

    // Configuration remembered: on reopening the same channels come back.
    tiles.clear();
    await tester.tap(find.byKey(const Key('open-multiview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tiles[1].opened.single, engine.opened.last);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });

  group('what stops playback by itself stops the tiles too', () {
    late PlaybackController playback;
    late AppSettings settings;
    late List<FakeEngine> tiles;

    // Not pumpAndSettle: a tile that is opening turns its wheel for ever.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = (await tester.runAsync(testBackend))!;
      final lib = LibraryController(t.backend);
      addTearDown(() async {
        await tester.runAsync(() async {
          await t.backend.close();
          t.dir.deleteSync(recursive: true);
        });
      });
      await tester.runAsync(
        () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
      );
      playback = PlaybackController(FakeEngine());
      addTearDown(playback.dispose);
      settings = AppSettings();
      tiles = [];
      late BuildContext home;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              home = context;
              return const Text('Casa');
            },
          ),
        ),
      );
      await playback.play(
        lib.visibleChannels.firstWhere((c) => c.name == 'Due'),
      );
      showMultiview(
        home,
        library: lib,
        playback: playback,
        settings: settings,
        support: MultiviewSupport(
          createEngine: () {
            tiles.add(FakeEngine());
            return tiles.last;
          },
          video: (_, _) => const SizedBox(),
        ),
      ).ignore();
      await settle(tester);
      expect(find.text('Multiview'), findsOneWidget);
      expect(tiles.first.opened.single, 'http://flussi.example/due');
      // A window on top of the page does not stay behind.
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.byKey(const Key('multiview-search')), findsOneWidget);
    }

    Future<void> stopped(WidgetTester tester) async {
      await settle(tester);
      expect(find.text('Multiview'), findsNothing);
      expect(find.text('Casa'), findsOneWidget);
      expect(tiles.first.stops, greaterThan(0));
      expect(playback.channel, isNull, reason: 'nothing starts again');
      // The next time it starts from the same channels.
      expect(settings.multiviewChannels.first, isNotNull);
      expect(tester.takeException(), isNull);
    }

    testWidgets('sleep timer', (tester) async {
      await open(tester);
      playback.sleepTimer.start(const Duration(seconds: 50));
      await tester.pump();
      expect(find.byIcon(Icons.bedtime), findsOneWidget);
      playback.sleepTimer.start(Duration.zero);
      await stopped(tester);
    });

    testWidgets('"Are you still watching?"', (tester) async {
      await open(tester);
      playback.idleCheck.after = const Duration(milliseconds: 1);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('still-watching')), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await stopped(tester);
    });
  });
}
