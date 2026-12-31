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

import 'helpers.dart';

void main() {
  late LibraryController lib;
  late AppSettings settings;
  late FakeEngine engine;
  late PlaybackController playback;

  Future<void> start(WidgetTester tester) async {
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
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: FakeWindow(),
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
  }

  testWidgets('variants open under the channel and can be watched', (
    tester,
  ) async {
    await start(tester);
    final c = lib.visibleChannels.firstWhere((c) => !c.isFlat);
    expect(find.text('2. ${c.variants[1].title}'), findsNothing);
    await tester.tap(find.byKey(ValueKey('variants-${c.key.value}')));
    await tester.pump();
    expect(find.text('1. ${c.variants[0].title}'), findsOneWidget);
    await tester.tap(find.text('2. ${c.variants[1].title}'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.opened.last, c.variants[1].entry.url);
    expect(find.textContaining('In visione'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('variants-${c.key.value}')));
    await tester.pump();
    expect(find.text('2. ${c.variants[1].title}'), findsNothing);
    await playback.stop();
  });

  testWidgets('several playlists: "All" at the top of the groups of each', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('Tutti'), findsNothing, reason: 'it is "All channels"');
    await tester.runAsync(
      () =>
          lib.addSource(name: 'Seconda', location: lib.sources.first.location),
    );
    await tester.pump();
    final first = lib.topGroups.first;
    final tile = find.byKey(ValueKey('everything-${first.pathKey}'));
    await tester.tap(tile);
    await tester.pump();
    expect(lib.isEverythingOf(first), isTrue);
    expect(tester.widget<ListTile>(tile).selected, isTrue);
    lib.toggleGroup(first);
    await tester.pump();
    expect(tile, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('columns hidden and reopened, with buttons and with keys', (
    tester,
  ) async {
    await start(tester);
    final video = tester.element(find.byType(ColoredBox).last);
    await tester.tap(find.byKey(const Key('hide-groups')));
    await tester.pump();
    expect(find.text('Tutti i canali'), findsNothing);
    await tester.tap(find.byKey(const Key('hide-channels')));
    await tester.pump();
    expect(find.text('Radio Tre'), findsNothing);
    expect(settings.showGroups || settings.showChannels, isFalse);
    expect(video.mounted, isTrue, reason: 'the video is not created again');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump();
    expect(find.text('Radio Tre'), findsOneWidget);
    expect(find.text('Tutti i canali'), findsOneWidget);

    // With the channels hidden, choosing a group brings them back.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    await tester.tap(find.text('Musica'));
    await tester.pump();
    expect(settings.showChannels, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden groups always have a button to come back', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.byKey(const Key('hide-groups')));
    await tester.pump();
    await tester.tap(find.text('Mostra i gruppi (B)'));
    await tester.pump();
    expect(settings.showGroups, isTrue);
    expect(find.text('Tutti i canali'), findsOneWidget);

    // Medium window: the column does not fit, button and key open the drawer;
    // with the channels hidden too.
    tester.view.physicalSize = const Size(900, 700);
    await tester.pump();
    await tester.tap(find.byKey(const Key('hide-channels')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('show-groups')));
    await tester.pumpAndSettle();
    expect(find.text('Tutti i canali'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();
    expect(find.text('Tutti i canali'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();
    expect(find.text('Tutti i canali'), findsOneWidget);
    expect(settings.showGroups, isTrue, reason: 'the choice does not change');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a number given to a channel is typed on the keypad', (
    tester,
  ) async {
    await start(tester);
    final c = lib.visibleChannels.last;
    await tester.tap(
      find.widgetWithText(ListTile, c.name).last,
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-number')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('number-field')), '205');
    await tester.pump();
    await tester.tap(find.byKey(const Key('number-confirm')));
    await tester.pumpAndSettle();
    expect(settings.channelNumbers, {c.key.value: 205});
    expect(find.text('205'), findsOneWidget);

    for (final k in [
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad0,
      LogicalKeyboardKey.numpad5,
      LogicalKeyboardKey.numpadEnter,
    ]) {
      await tester.sendKeyEvent(k);
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(playback.channel?.key, c.key);
    await playback.stop();

    // In bulk: 205 goes to whoever receives it now, one per channel.
    final all = {for (final c in lib.visibleChannels) c.key.value};
    lib.numberInOrder(lib.visibleChannels, 205);
    expect(lib.numbers, hasLength(all.length));
    expect(lib.numbers.values.toSet(), hasLength(all.length));
    expect(lib.channelByNumber(205)?.key, lib.visibleChannels.first.key);
    lib.setNumber(lib.visibleChannels.first, null);
    expect(lib.channelByNumber(205), isNull);
    await tester.pumpAndSettle();
  });
}
