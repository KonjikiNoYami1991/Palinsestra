// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/engine_slot.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/pip.dart';
import 'package:palinsestra/src/pip_layout.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/window.dart';

import 'helpers.dart';

ChannelNode _channel(String name, {String source = 's', String? url}) {
  final v = ChannelVariant(
    source: PlaylistSource(
      id: source,
      name: 'Casa',
      kind: SourceKind.url,
      location: '',
    ),
    entry: M3uEntry.create(title: name, url: url ?? 'http://x/$name'),
    key: VariantKey(source, name, 0),
    order: 0,
    nameKey: name,
    excludedFromFailover: false,
  );
  return ChannelNode(ChannelKey(name), [v]);
}

class _Resolver implements PluginResolver {
  @override
  bool handles(String url) => true;

  @override
  Future<ResolvedStream> resolve(String url) async =>
      ResolvedStream(url: 'http://cdn/${url.split('/').last}');
}

final class _Setup {
  _Setup({int? limit, PluginResolver? resolver}) {
    main = PlaybackController(slot, pluginResolver: resolver);
    pip = PipSession(
      main: main,
      mainSlot: slot,
      createEngine: () {
        final e = FakeEngine();
        engines.add(e);
        return e;
      },
      video: (_, _) => const ColoredBox(color: Color(0xFF000000)),
      settings: settings,
      limit: (_) async => limit,
    );
  }

  final settings = AppSettings();
  final first = FakeEngine();
  final engines = <FakeEngine>[];
  late final slot = EngineSlot(first);
  late final PlaybackController main;
  late final PipSession pip;

  Future<void> watch(String name, [String? url]) async {
    await main.play(_channel(name, url: url));
    (slot.engine.value as FakeEngine).ready();
  }

  void dispose() {
    pip.dispose();
    main.dispose();
  }
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  test(
    'shrinks, swaps without reopening, and audio follows the main one',
    () async {
      final s = _Setup();
      await s.watch('Uno');
      expect(await s.pip.shrink(), isNull);
      expect(s.main.channel, isNull);
      expect(s.pip.tiles.single.channel?.name, 'Uno');
      await _settle();
      expect(s.first.volume, 0);
      expect(s.first.qualityLimit, 0);

      await s.watch('Due');
      final second = s.slot.engine.value as FakeEngine;
      expect(second.volume, 100);
      expect(await s.pip.swap(0), isNull);
      await _settle();
      expect(s.main.channel?.name, 'Uno');
      expect(s.main.state, PlaybackState.playing);
      expect(s.pip.tiles.single.channel?.name, 'Due');
      expect((s.first.volume, second.volume), (100, 0));
      expect((s.first.qualityLimit, second.qualityLimit), (null, 0));
      // Neither of the two streams reconnected.
      expect(s.first.opened, ['http://x/Uno']);
      expect(second.opened, ['http://x/Due']);

      // Choosing a channel that is in a tile swaps.
      await s.main.play(_channel('Due'));
      expect(s.main.channel?.name, 'Due');
      expect(s.pip.tiles.single.channel?.name, 'Uno');
      expect(second.opened, hasLength(1));

      // Errors go to whoever has the engine now.
      second.fail();
      expect(s.main.state, PlaybackState.failed);
      expect(s.pip.tiles.single.playback.state, PlaybackState.playing);
      s.dispose();
    },
  );

  test('up to four tiles, and the timer stops them all', () async {
    final s = _Setup();
    await s.watch('Zero');
    for (final n in ['a', 'b', 'c', 'd']) {
      expect(await s.pip.add(_channel(n)), isNull);
    }
    expect(await s.pip.add(_channel('e')), contains('quattro'));
    expect(await s.pip.add(_channel('a')), isNotNull);
    await s.pip.swapNext();
    await s.pip.swapNext();
    expect(s.main.channel?.name, 'b');
    await s.main.stopAll();
    expect(s.pip.tiles, isEmpty);
    expect(s.main.state, PlaybackState.idle);
    s.dispose();
  });

  test('declared limit: the tile does not even try', () async {
    final s = _Setup(limit: 1);
    await s.watch('Uno');
    await s.pip.add(_channel('Due'));
    final tile = s.pip.tiles.single;
    expect(s.engines.single.opened, isEmpty);
    expect(tile.playback.message, contains('permette un solo flusso'));
    expect(s.main.state, PlaybackState.playing);
    // Another playlist has nothing to do with the limit.
    await s.pip.add(_channel('Tre', source: 'altra'));
    expect(s.engines.last.opened, hasLength(1));
    await s.pip.retry(tile);
    expect(s.engines.first.opened, hasLength(1));
    s.dispose();
  });

  test('refused stream: only that one stops, without retrying', () async {
    final s = _Setup();
    await s.watch('Uno');
    await s.pip.add(_channel('Due'));
    s.engines.single.fail();
    final p = s.pip.tiles.single.playback;
    expect(p.state, PlaybackState.failed);
    expect(p.message, contains('limite di collegamenti'));
    expect(p.retryAt, isNull);
    expect(s.main.state, PlaybackState.playing);
    s.dispose();
  });

  test('if the tile makes the main one drop, the main one wins', () async {
    final s = _Setup();
    await s.watch('Uno');
    await s.pip.add(_channel('Due'));
    s.engines.single.ready();
    s.first.fail();
    final p = s.pip.tiles.single.playback;
    expect(p.state, PlaybackState.failed);
    expect(p.message, contains('ha chiuso il canale grande'));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(s.first.opened, hasLength(2));
    expect(s.engines.single.opened, hasLength(1));
    s.dispose();
  });

  test('after that, a channel chosen meanwhile is left alone', () async {
    final s = _Setup();
    await s.watch('Uno');
    await s.pip.add(_channel('Due'));
    s.engines.single.ready();
    s.first.fail();
    await s.watch('Tre');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(s.first.opened, ['http://x/Uno', 'http://x/Tre']);
    s.dispose();
  });

  test('after a swap the resolved address follows its channel', () async {
    final s = _Setup(resolver: _Resolver());
    await s.watch('Uno', 'plugin://wltv/uno');
    expect(s.main.resolvedUrl, 'http://cdn/uno');
    await s.pip.shrink();
    await s.watch('Due', 'plugin://wltv/due');
    await s.pip.swap(0);
    expect(s.main.channel?.name, 'Uno');
    expect(s.main.resolvedUrl, 'http://cdn/uno');
    expect(s.pip.tiles.single.playback.resolvedUrl, 'http://cdn/due');
    s.dispose();
  });

  test('sizes: the tiles always all fit', () {
    for (final size in PipSize.values) {
      for (var n = 1; n <= 4; n++) {
        final t = pipTileSize(960, 540, n, size);
        expect(t.height * n + pipGap * (n + 1), lessThanOrEqualTo(540.01));
      }
    }
    expect(
      PipCorner.nearest(const Offset(10, 500), const Size(960, 540)),
      PipCorner.bottomLeft,
    );
  });

  testWidgets('in the app: keys, clicks, menus and accessibility', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    final lib = LibraryController(t.backend);
    final s = _Setup();
    final window = FakeWindow();
    addTearDown(() async {
      await tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      });
    });
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: s.main,
        video: (_) => const ColoredBox(color: Color(0xFF000000)),
        window: window,
        settings: s.settings,
        pip: s.pip,
      ),
    );
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    final all = lib.visibleChannels;
    await s.main.play(all[0]);
    s.first.ready();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('pip-0')), findsOneWidget);
    expect(find.text('Scegli il canale grande'), findsOneWidget);

    await tester.tap(find.text(all[1].name).first);
    await tester.pump();
    (s.slot.engine.value as FakeEngine).ready();
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.main.channel?.key, all[1].key);
    for (final g in [
      androidTapTargetGuideline,
      labeledTapTargetGuideline,
      textContrastGuideline,
    ]) {
      await expectLater(tester, meetsGuideline(g));
    }
    await tester.tap(find.byKey(const Key('pip-0')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.main.channel?.key, all[0].key);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.main.channel?.key, all[1].key);

    // Dragged to the bottom left.
    await tester.drag(
      find.byKey(const Key('pip-0')),
      const Offset(-600, 600),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.settings.pipCorner, PipCorner.bottomLeft);

    // Stopping the main one does not touch the tile.
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.pump();
    expect(s.main.channel, isNull);
    expect(s.pip.tiles, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.pump();
    expect(s.pip.tiles, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(window.onTop, [true, false]);

    // A desktop that does not allow it: the app says so, and the check mark
    // comes off.
    window.mayStayOnTop = false;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(onTopHelp), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(window.onTop, [true, false, true, true]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    s.dispose();
  });
}
