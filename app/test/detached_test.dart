// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/detached.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';
import 'package:palinsestra/src/ui/detached_page.dart';
import 'package:storage_core/storage_core.dart';

import 'helpers.dart';

class _Resolver implements PluginResolver {
  @override
  bool handles(String url) => url.contains('wltv');

  @override
  Future<ResolvedStream> resolve(String url) async => url.endsWith('no')
      ? throw const WltvException('internal', 'Non va')
      : const ResolvedStream(url: 'http://x/ok', headers: {'Referer': 'r'});
}

/// A library of [m3u] and the windows it opens; [address] is where the last one
/// started connects.
final class _Main {
  _Main(this.lib, this.parental, {Duration? patience}) {
    windows = DetachedWindows(
      library: lib,
      settings: AppSettings(),
      parental: parental,
      patience: patience ?? const Duration(seconds: 30),
      start: (env, ended) async {
        address.complete(env.values.single);
        this.ended = ended;
      },
    );
  }

  static Future<_Main> start(String m3u, {Duration? patience}) async {
    final t = await testBackend();
    t.playlistFile.writeAsStringSync(m3u);
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'Casa', location: t.playlistFile.path);
    final main = _Main(lib, ParentalControl(), patience: patience);
    addTearDown(() async {
      await main.windows.close();
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    return main;
  }

  final LibraryController lib;
  final ParentalControl parental;
  late final DetachedWindows windows;
  var address = Completer<String>();
  void Function()? ended;

  Future<DetachedLink> open(ChannelNode c) async {
    address = Completer();
    final opened = windows.open(c);
    final link = await DetachedLink.connect(await address.future);
    await opened;
    addTearDown(link.close);
    return link;
  }
}

const _three =
    '#EXTM3U\n'
    '#EXTINF:-1,Uno\nhttp://x/uno\n'
    '#EXTINF:-1,Due\nhttp://x/due\n'
    '#EXTINF:-1,Segreto\nhttp://x/segreto\n';

void main() {
  late FakeEngine engine;
  late FakeWindow window;
  late PlaybackController player;

  /// The window of [link] on screen. What goes through the socket needs real
  /// time: [settle].
  Future<void> show(WidgetTester tester, DetachedLink link) async {
    player = PlaybackController(engine = FakeEngine(), pluginResolver: link);
    await tester.pumpWidget(
      DetachedApp(
        link: link,
        playback: player,
        video: (_) => const SizedBox.expand(),
        window: window = FakeWindow(),
        onClose: () async {},
      ),
    );
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> leave(WidgetTester tester) async {
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    player.dispose();
  }

  testWidgets('blocked channels close with the unlock, in the window too', (
    tester,
  ) async {
    late _Main main;
    late ChannelNode secret;
    late DetachedLink link;
    await tester.runAsync(() async {
      main = await _Main.start(_three);
      secret = main.lib.library!.allChannels.last;
      await main.parental.setPin('1234');
      main.parental.setChannelLocked(secret, true);
      await main.parental.unlock('1234');
      link = await main.open(secret);
    });
    await show(tester, link);
    expect(engine.opened, ['http://x/segreto']);
    await tester.tap(find.byKey(const Key('detached-list')));
    await tester.pump();
    expect(find.widgetWithText(ListTile, 'Segreto'), findsOneWidget);

    main.parental.lockNow(); // the unlock has expired
    await settle(tester);
    expect(player.channel, isNull);
    expect(engine.stops, 1);
    expect(find.widgetWithText(ListTile, 'Segreto'), findsNothing);
    expect(find.textContaining('scrivi il PIN nella'), findsOneWidget);
    // Nor with "last channel", nor going round the list.
    await player.play(player.previous!);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened, ['http://x/segreto', 'http://x/due']);

    await tester.runAsync(() => main.parental.unlock('1234'));
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'Segreto'), findsOneWidget);
    await player.play(link.channels.last);
    expect(engine.opened.last, 'http://x/segreto');
    await leave(tester);
  });

  testWidgets('the keys go to the search while it is open, then to the page', (
    tester,
  ) async {
    late DetachedLink link;
    await tester.runAsync(() async {
      final main = await _Main.start(_three);
      link = await main.open(main.lib.library!.allChannels.first);
    });
    await show(tester, link);
    bool typing() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('detached-search')),
            matching: find.byType(EditableText),
          ),
        )
        .focusNode
        .hasFocus;
    Future<void> click(Finder what) async {
      await tester.tap(what, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await click(find.byKey(const Key('detached-list')));
    expect(typing(), isTrue, reason: 'the cursor is in the search');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(window.fullscreen, isEmpty, reason: 'a letter, not a command');

    await tester.enterText(find.byKey(const Key('detached-search')), 'du');
    await tester.pump();
    await click(find.widgetWithText(ListTile, 'Due'));
    expect(engine.opened.last, 'http://x/due');
    // Held a moment too long: it does not go on and off.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(window.fullscreen, [true]);

    await click(find.byKey(const Key('detached-search')));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); // closes the list
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(window.fullscreen, [true, false]);
    await leave(tester);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('PgDn held down opens the first and the last, not all of them', (
    tester,
  ) async {
    late DetachedLink link;
    await tester.runAsync(() async {
      final main = await _Main.start(
        '#EXTM3U\n'
        '${[for (var i = 0; i < 50; i++) '#EXTINF:-1,C$i\nhttp://x/$i\n'].join()}',
      );
      link = await main.open(main.lib.library!.allChannels.first);
    });
    await show(tester, link);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.pageDown);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 33));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.pageDown);
    }
    await tester.pump();
    expect(find.text('C10'), findsOneWidget, reason: 'the name goes by');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.pageDown);
    await tester.pump(const Duration(seconds: 1));
    expect(engine.opened, ['http://x/0', 'http://x/1', 'http://x/10']);
    expect(find.byKey(const Key('detached-next')), findsNothing);
    await leave(tester);
  });

  test('a window that does not arrive is told', () async {
    final main = await _Main.start(
      _three,
      patience: const Duration(milliseconds: 300),
    );
    final c = main.lib.library!.allChannels.first;
    // It starts and closes at once.
    final closed = expectLater(main.windows.open(c), throwsStateError);
    await main.address.future;
    await Future<void>.delayed(Duration.zero);
    main.ended!();
    await closed;
    // It never connects.
    main.address = Completer();
    await expectLater(main.windows.open(c), throwsA(isA<TimeoutException>()));
    // Too late: nobody is waiting for it any more.
    await expectLater(
      DetachedLink.connect(await main.address.future),
      throwsA(isA<SocketException>()),
    );
    expect(main.windows.count, 0);
  });

  test(
    'a playlist updated while the window starts does not close it',
    () async {
      final main = await _Main.start(_three);
      final c = main.lib.library!.allChannels.first;
      main.address = Completer();
      final opened = main.windows.open(c);
      final address = await main.address.future;
      await main.lib.removeSource(main.lib.sources.single.id);
      final link = await DetachedLink.connect(address);
      addTearDown(link.close);
      await opened;
      expect(link.first.key, c.key);
      // And it can go back.
      final back = Completer<ChannelNode>();
      main.windows.onReturn = back.complete;
      await link.giveBack(link.first);
      expect((await back.future).key, c.key);
    },
  );

  testWidgets(
    'no window: the channel resumes here, unless another was chosen',
    (tester) async {
      late _Main main;
      await tester.runAsync(() async => main = await _Main.start(_three));
      final playback = PlaybackController(engine = FakeEngine());
      await tester.pumpWidget(
        PalinsestraApp(
          library: main.lib,
          playback: playback,
          video: (_) => const SizedBox(),
          window: FakeWindow(),
          windows: main.windows,
        ),
      );
      final [uno, due, ...] = main.lib.library!.allChannels.toList();
      for (final meanwhile in [null, due]) {
        await playback.play(uno);
        await tester.pump();
        main.address = Completer();
        await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
        await tester.runAsync(() => main.address.future);
        await tester.pump();
        expect(playback.channel, isNull);
        if (meanwhile != null) await playback.play(meanwhile);
        main.ended!();
        await settle(tester);
        expect(find.textContaining('aprire una finestra'), findsOneWidget);
        expect(playback.channel?.key, (meanwhile ?? uno).key);
        await tester.pump(const Duration(seconds: 5));
      }
    },
  );

  testWidgets('detached window: channels, zapping, resolver, return', (
    tester,
  ) async {
    final t = (await tester.runAsync(testBackend))!;
    t.playlistFile.writeAsStringSync(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-id="a",Uno HD\n'
      '#EXTVLCOPT:http-user-agent=Tizio\n'
      'http://x/uno-hd\n'
      '#EXTINF:-1 tvg-id="a",Uno SD\nhttp://x/uno-sd\n'
      '#EXTINF:-1 tvg-id="b",Due\nplugin://wltv/due\n'
      '#EXTINF:-1 tvg-id="c",Segreto\nhttp://x/segreto\n',
    );
    final lib = LibraryController(t.backend);
    await tester.runAsync(
      () => lib.addSource(name: 'Casa', location: t.playlistFile.path),
    );
    lib.setVisibilityFilter(channel: (c, _) => c.name == 'Segreto');

    final ChannelNode uno = lib.library!.allChannels.first;
    ChannelNode? back;
    late DetachedLink link;
    final parental = ParentalControl();
    final engine = FakeEngine();
    await tester.runAsync(() async {
      final address = Completer<String>();
      final windows = DetachedWindows(
        library: lib,
        settings: AppSettings(themeMode: ThemeMode.light, bufferSeconds: 15),
        resolver: _Resolver(),
        parental: parental,
        start: (env, _) async => address.complete(env.values.single),
      )..onReturn = (c) => back = c;
      addTearDown(windows.close);
      final opened = windows.open(uno);
      final a = await address.future;
      // Without the right key nothing is obtained.
      await expectLater(
        DetachedLink.connect('${a.split(':').first}:no'),
        throwsA(isA<SocketException>()),
      );
      link = await DetachedLink.connect(a);
      await opened;
      await expectLater(
        DetachedLink.connect(a),
        throwsA(isA<SocketException>()),
      );
      expect(windows.count, 1);
      await expectLater(
        link.resolve('plugin://wltv/no'),
        throwsA(isA<WltvException>().having((e) => e.message, 'm', 'Non va')),
      );
      await link.settings.applyTo(engine);
    });
    expect(engine.buffer, const Duration(seconds: 15));
    expect([for (final c in link.channels) c.name], ['Uno HD', 'Due']);

    final playback = PlaybackController(engine, pluginResolver: link);
    var closed = false;
    await tester.pumpWidget(
      DetachedApp(
        link: link,
        playback: playback,
        video: (_) => const SizedBox.expand(),
        window: FakeWindow(),
        onClose: () async => closed = true,
      ),
    );
    await tester.pump();
    expect(engine.opened, ['http://x/uno-hd']);
    expect(engine.headers.last, {'User-Agent': 'Tizio'});
    // Failover only on the same channel, here too.
    engine.fail();
    await tester.pump();
    expect(engine.opened.last, 'http://x/uno-sd');

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(engine.opened.last, 'http://x/ok');
    expect(engine.headers.last, containsPair('Referer', 'r'));

    await tester.tap(find.byKey(const Key('detached-list')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('detached-search')), 'uno');
    await tester.pump();
    expect(find.widgetWithText(ListTile, 'Due'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Uno HD'));
    await tester.pump();
    expect(playback.channel?.name, 'Uno HD');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // The link is here too; not with parental control active.
    Future<void> askLink() async {
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('detached-link')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await askLink();
    expect(find.text('http://x/uno-hd'), findsOneWidget);
    await tester.tap(find.text('Chiudi'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() => parental.setPin('1234'));
    parental.lockNow();
    await askLink();
    expect(find.text('http://x/uno-hd'), findsNothing);
    expect(find.textContaining('con il PIN'), findsOneWidget);
    // The notice covers the bar: wait for it to go away, and call the bar
    // again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    playback.showInfo();
    await tester.pump(const Duration(seconds: 1));

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('detached-back')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(back?.key, uno.key);
    expect(closed, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    playback.dispose();
    link.close();
  });

  test(
    'the VPN that is on reaches the windows, even when it changes',
    () async {
      final t = await testBackend();
      t.playlistFile.writeAsStringSync('#EXTM3U\n#EXTINF:-1,Uno\nhttp://x/1\n');
      final lib = LibraryController(t.backend);
      await lib.addSource(name: 'Casa', location: t.playlistFile.path);
      final address = Completer<String>();
      final windows = DetachedWindows(
        library: lib,
        settings: AppSettings(),
        start: (env, _) async => address.complete(env.values.single),
      );
      addTearDown(windows.close);
      addTearDown(() => NetworkOptions.routes = const NetworkRoutes());
      unawaited(windows.open(lib.library!.allChannels.first));
      final [port, key] = (await address.future).split(':');
      const down = NetworkRoutes(
        tunnels: {'ch': NetworkTunnel(block: true)},
        rules: {'c:x': 'ch'},
      );
      NetworkOptions.routes = down;
      final socket = await Socket.connect('127.0.0.1', int.parse(port));
      addTearDown(socket.destroy);
      socket.writeln('{"key":"$key"}');
      final messages = StreamIterator(messagesOf(socket));
      await messages.moveNext();
      // The window knows which way to go before opening the channel.
      expect(NetworkRoutes.fromJson(messages.current['routes']), down);
      final first = lib.library!.allChannels.first;
      expect(
        channelFromJson(jsonDecode(jsonEncode(channelToJson(first))))!
            .primary
            .route,
        first.primary.route,
      );
      NetworkOptions.routes = const NetworkRoutes();
      await messages.moveNext();
      expect(messages.current.keys, ['routes']);
      expect(
        NetworkRoutes.fromJson(messages.current['routes']),
        const NetworkRoutes(),
      );
    },
  );
}
