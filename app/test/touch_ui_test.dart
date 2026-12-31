// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/parental_dialog.dart';
import 'package:palinsestra/src/ui/player_pane.dart';
import 'package:palinsestra/src/ui/touch_scope.dart';

import 'helpers.dart';

const _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

void main() {
  late LibraryController lib;
  late AppSettings settings;
  late PlaybackController playback;
  late FakeEngine engine;
  late FakeWindow window;

  Future<void> start(
    WidgetTester tester, {
    TouchUi mode = TouchUi.auto,
    Size size = const Size(1366, 768),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    lib = LibraryController(t.backend);
    settings = AppSettings(touchUi: mode);
    playback = PlaybackController(engine = FakeEngine());
    window = FakeWindow();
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
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: window,
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
  }

  bool touch(WidgetTester tester) =>
      TouchScope.of(tester.element(find.byType(PlayerPane)));

  double barOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byKey(const Key('osd-close')),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      )
      .opacity;

  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 400));

  testWidgets(
    'automatic: follows finger and mouse, changes only on finger up',
    (tester) async {
      await start(tester);
      expect(touch(tester), isFalse);
      final menu = find.byKey(const Key('menu-bar'));
      final low = tester.getSize(menu).height;

      final finger = await tester.startGesture(
        tester.getCenter(find.byType(PlayerPane)),
      );
      await tester.pump();
      expect(touch(tester), isFalse, reason: 'nothing moves under the finger');
      await finger.up();
      await settle(tester);
      expect(touch(tester), isTrue);
      expect(tester.getSize(menu).height, greaterThan(low));
      expect(tester.getSize(menu).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);

      // The fake mouse movement that follows a touch does not count, nor does a
      // bump; a real movement does.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(600, 400));
      await mouse.moveTo(const Offset(700, 400));
      await tester.pump();
      expect(touch(tester), isTrue, reason: 'echo of the touch');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 750)),
      );
      await mouse.moveTo(const Offset(705, 400));
      await tester.pump();
      expect(touch(tester), isTrue, reason: 'tap');
      await mouse.moveTo(const Offset(760, 400));
      await tester.pump();
      expect(touch(tester), isFalse);
      expect(tester.getSize(menu).height, low);
      await settle(tester);
    },
    variant: _desktop,
  );

  testWidgets('always and never do not depend on what is being used', (
    tester,
  ) async {
    await start(tester, mode: TouchUi.never);
    await tester.tap(find.byType(PlayerPane));
    await settle(tester);
    expect(touch(tester), isFalse);
    settings.touchUi = TouchUi.always;
    await settle(tester);
    expect(touch(tester), isTrue);
    expect(
      tester.getSize(find.byTooltip('Impostazioni')).shortestSide,
      greaterThanOrEqualTo(56),
    );
    expect(tester.takeException(), isNull);
    final saved = AppSettings.fromJson(settings.shared());
    expect(saved.touchUi, TouchUi.always, reason: 'detached windows too');
  }, variant: _desktop);

  testWidgets('menu: the mode can be chosen from there too, with a finger', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Vista'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Modalità touch'));
    await tester.tap(find.text('Modalità touch'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSize(
            find.ancestor(
              of: find.text('Sempre'),
              matching: find.byType(MenuItemButton),
            ),
          )
          .height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(find.text('Sempre'));
    await tester.pumpAndSettle();
    expect(settings.touchUi, TouchUi.always);
  }, variant: _desktop);

  testWidgets('full screen: channels, number and lock without a keyboard', (
    tester,
  ) async {
    await start(tester, mode: TouchUi.always);
    final channels = lib.visibleChannels;
    await playback.play(channels.first);
    engine.ready();
    await settle(tester);
    await tester.tap(find.byKey(const Key('player-fullscreen')));
    await settle(tester);
    expect(window.fullscreen, [true]);

    await tester.tap(find.byKey(const Key('osd-channel-plus')));
    await settle(tester);
    expect(playback.channel!.key, channels[1].key);
    await tester.tap(find.byKey(const Key('osd-channel-minus')));
    await settle(tester);
    expect(playback.channel!.key, channels.first.key);

    lib.setNumber(channels[2], 41);
    await tester.tap(find.byKey(const Key('touch-number')));
    await settle(tester);
    await settle(tester);
    FilledButton go() => tester.widget(find.byKey(const Key('number-confirm')));
    await tester.tap(find.byKey(const Key('pad-4')));
    await tester.tap(find.byKey(const Key('pad-7')));
    await tester.pump();
    expect(go().onPressed, isNull, reason: '47 belongs to nobody');
    await tester.tap(find.byKey(const Key('pad-erase')));
    await tester.tap(find.byKey(const Key('pad-1')));
    await tester.pump();
    expect(find.text(channels[2].name), findsOneWidget);
    await tester.tap(find.byKey(const Key('number-confirm')));
    await settle(tester);
    await settle(tester);
    expect(playback.channel!.key, channels[2].key);

    await tester.tap(find.byKey(const Key('player-lock')));
    await settle(tester);
    expect(find.byKey(const Key('player-unlock')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  }, variant: _desktop);

  testWidgets('the bar does not vanish under the finger, and can be closed', (
    tester,
  ) async {
    await start(tester, mode: TouchUi.always);
    await playback.play(lib.visibleChannels.first);
    engine.ready();
    await settle(tester);
    expect(barOpacity(tester), 1);

    await tester.pump(const Duration(seconds: 4));
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('player-tracks'))),
    );
    await tester.pump(const Duration(seconds: 20));
    expect(barOpacity(tester), 1, reason: 'it is being touched');
    await finger.cancel();
    await tester.pump(const Duration(seconds: 4));
    expect(barOpacity(tester), 1, reason: 'the time starts again');
    await tester.pump(const Duration(seconds: 2));
    expect(barOpacity(tester), 0);

    // A touch calls it back, the X closes it and it stays closed.
    await tester.tapAt(tester.getCenter(find.byType(PlayerPane)));
    await settle(tester);
    expect(barOpacity(tester), 1);
    await tester.tap(find.byKey(const Key('osd-close')));
    await settle(tester);
    expect(barOpacity(tester), 0);
  });

  testWidgets('lists: tall rows, they scroll, long press = menu', (
    tester,
  ) async {
    await start(tester, mode: TouchUi.always, size: const Size(1366, 420));
    final list = find.descendant(
      of: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_ChannelList'),
      matching: find.byType(ListView),
    );
    expect(tester.widget<ListView>(list).itemExtent, 72);
    final scroll = tester.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    await tester.drag(list, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(0));
    await tester.drag(list, const Offset(0, 200));
    await tester.pumpAndSettle();
    await tester.longPress(find.text(lib.visibleChannels.first.name));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-number')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: _desktop);

  for (final size in const [Size(800, 1280), Size(1000, 600), Size(560, 900)]) {
    testWidgets('no overflows at ${size.width.round()} px', (tester) async {
      await start(tester, mode: TouchUi.always, size: size);
      await playback.play(lib.visibleChannels.first);
      engine.ready();
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Impostazioni'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The section, not the button with the same name elsewhere.
      await tester.tap(find.text('Comandi').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-touch-ui')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: _desktop);
  }

  testWidgets('PIN with the keypad', (tester) async {
    final parental = ParentalControl();
    await tester.runAsync(() => parental.setPin('1234'));
    parental.lockNow();
    bool? ok;
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => TouchScope(mode: TouchUi.always, child: child!),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                ok = await askUnlock(context, parental, reason: 'Prova'),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    for (final d in '1234'.split('')) {
      await tester.tap(find.byKey(Key('pad-$d')));
      await tester.pump();
    }
    // The PIN check runs in another isolate.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('parental-unlock')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(ok, isTrue);
    parental.lockNow();
  });
}
