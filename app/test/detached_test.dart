// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/detached.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/parental.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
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

void main() {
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
        start: (env) async => address.complete(env.values.single),
      )..onReturn = (c) => back = c;
      addTearDown(windows.close);
      await windows.open(uno);
      final a = await address.future;
      // Without the right key nothing is obtained.
      await expectLater(
        DetachedLink.connect('${a.split(':').first}:no'),
        throwsA(isA<SocketException>()),
      );
      link = await DetachedLink.connect(a);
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
        start: (env) async => address.complete(env.values.single),
      );
      addTearDown(windows.close);
      addTearDown(() => NetworkOptions.routes = const NetworkRoutes());
      await windows.open(lib.library!.allChannels.first);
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
