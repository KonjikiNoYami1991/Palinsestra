// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Protected channels shown by the browser: windows and tabs that open, close and
// are used from the browser's side too.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/drm_engine.dart';
import 'package:palinsestra/src/hybrid_engine.dart';
import 'package:palinsestra/src/keep_awake.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/ui/drm_surface.dart';

import 'helpers.dart';

String _entry(String name, {String id = ''}) =>
    '#EXTINF:-1${id.isEmpty ? '' : ' tvg-id="$id"'},$name\n'
    '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
    '#KODIPROP:inputstream.adaptive.license_key=https://lic.example/w\n'
    'https://cdn.example/${name.replaceAll(' ', '-')}.mpd\n';

List<ChannelNode> _nodes(String m3u) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 's',
          name: 'Prova',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString('#EXTM3U\n$m3u'),
      ),
    ])
    .allChannels
    .toList();

final _protected = _nodes(_entry('Uno')).single;
final _free = _nodes('#EXTINF:-1,Libero\nhttp://s/libero\n').single;

/// The clear engine takes a while to close its stream: with the network down
/// libmpv does.
class _SlowStop extends FakeEngine {
  Completer<void>? closing;

  @override
  Future<void> stop() async {
    await super.stop();
    await closing?.future;
  }
}

/// The system around the page, without a real browser.
class _System extends DrmHost {
  const _System({super.windowProfile, super.browsers});

  @override
  void listen(void Function() failed) {}

  @override
  Future<DrmPlace> place() async => DrmPlace.browser;

  @override
  Future<List<int>> asset(String name) async => utf8.encode(name);
}

/// A browser whose page answers, in a window of its own or in a tab.
class _Browser extends _System {
  /// There is one that can open windows of its own.
  bool windows = true;

  /// How long a tab takes to load the page.
  Duration loading = Duration.zero;

  /// Windows and tabs opened, and those still on the screen.
  int opened = 0;
  final shown = <_Page>[];
  _Page? _window;

  void _add(_Page page) {
    opened++;
    shown.add(page);
    unawaited(Future<void>.delayed(loading, page.connect));
  }

  @override
  Future<bool> openWindow(Uri address) async {
    if (!windows) return false;
    await closeWindow();
    _add(_window = _Page(this, address));
    return true;
  }

  @override
  Future<void> closeWindow() async {
    final page = _window;
    _window = null;
    await page?.close();
  }

  @override
  Future<void> openBrowser(Uri address) async => _add(_Page(this, address));
}

class _Page {
  _Page(this.browser, this.address);
  final _Browser browser;
  final Uri address;
  WebSocket? socket;
  final commands = <Map<String, Object?>>[];

  Future<void> connect() async {
    socket = await WebSocket.connect(
      '${address.replace(scheme: 'ws', query: '')}'.replaceFirst('?', 'ws'),
      headers: {'Origin': address.origin},
    );
    socket!.listen(
      (m) => commands.add(jsonDecode('$m') as Map<String, Object?>),
    );
  }

  Future<void> close() async {
    browser.shown.remove(this);
    await socket?.close();
  }

  Map<String, Object?>? get open =>
      commands.where((c) => c['cmd'] == 'open').lastOrNull;

  void say(String ev, [Map<String, Object?> data = const {}]) =>
      socket!.add(jsonEncode({'ev': ev, 'id': open!['id'], ...data}));
}

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 300 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

Future<void> _pause([int milliseconds = 200]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  late _Browser browser;
  late _SlowStop clear;
  late DrmEngine drm;
  late PlaybackController p;

  void start(DrmHost host) {
    clear = _SlowStop();
    drm = DrmEngine(host: host, stallLimit: const Duration(milliseconds: 500));
    p = PlaybackController(
      HybridEngine(clear, drm),
      retryBackoff: const RetryBackoff(
        base: Duration(milliseconds: 600),
        max: Duration(milliseconds: 600),
      ),
    );
    final (engine, player) = (drm, p);
    addTearDown(() async {
      player.dispose();
      await engine.dispose();
    });
  }

  setUp(() => start(browser = _Browser()));
  tearDown(() async {
    for (final page in browser.shown.toList()) {
      await page.close();
    }
  });

  /// Opens [channel] and waits until it plays.
  Future<_Page> watch(ChannelNode channel) async {
    final before = browser.shown.lastOrNull?.open;
    await p.play(channel);
    await _until(() {
      final open = browser.shown.lastOrNull?.open;
      return open != null && !identical(open, before);
    });
    browser.shown.last.say('playing');
    await _until(() => p.state == PlaybackState.playing);
    return browser.shown.last;
  }

  test('fast zapping between protected channels: the last one plays', () async {
    final all = _nodes('${_entry('Uno')}${_entry('Due')}');
    await p.play(_free);
    clear
      ..ready()
      ..closing = Completer();
    final first = p.play(all[0]);
    await pumpEventQueue();
    final second = p.play(all[1]);
    await pumpEventQueue();
    // The second one waits too: two channels would be heard together.
    expect(browser.opened, 0);
    clear.closing!.complete();
    await Future.wait([first, second]);
    await _until(() => browser.shown.lastOrNull?.open != null);
    await _pause();
    expect(browser.shown.last.open!['title'], 'Due');
    expect(browser.opened, 1);
  });

  test('default browser, quick zapping: one tab only', () async {
    browser
      ..windows = false
      ..loading = const Duration(milliseconds: 400);
    final all = _nodes([for (var i = 1; i <= 5; i++) _entry('C$i')].join());
    for (final c in all) {
      unawaited(p.play(c));
      await _pause(50);
    }
    await _until(() => browser.shown.single.open != null);
    await _pause();
    expect(browser.opened, 1);
    expect(browser.shown.single.open!['title'], 'C5');
  });

  test(
    'default browser: the tab is used again after a clear channel',
    () async {
      browser.windows = false;
      for (var i = 0; i < 3; i++) {
        await watch(_protected);
        await p.play(_free);
        await _pause(50);
      }
      expect(browser.opened, 1);
      // Closed by the user meanwhile: another one is needed.
      await browser.shown.single.close();
      await _pause(50);
      await watch(_protected);
      expect(browser.opened, 2);
    },
  );

  test('closing the window: nothing else opens by itself', () async {
    final two = _nodes(
      '${_entry('Rai 1 HD', id: 'r')}${_entry('Rai 1', id: 'r')}',
    ).single;
    expect(two.variants, hasLength(2));
    final page = await watch(two);
    await page.close();
    await _until(() => p.state == PlaybackState.failed);
    await _pause();
    expect(browser.opened, 1);
    expect(p.message, 'La finestra del canale è stata chiusa');
    expect(p.retryAt, isNull);
  });

  test(
    'closing the window while a new attempt is due: it is given up',
    () async {
      final page = await watch(_protected);
      page.say('error', {'code': 1002});
      await _until(() => p.retryAt != null);
      await page.close();
      await _pause(900);
      expect(browser.opened, 1);
      expect(p.retryAt, isNull);
      expect(p.message, 'La finestra del canale è stata chiusa');
    },
  );

  test('closing the window after an error: the reason stays', () async {
    final page = await watch(_protected);
    page.say('error', {'code': 6007, 'status': 403});
    await _until(() => p.state == PlaybackState.failed);
    await page.close();
    await _pause();
    expect(p.message, startsWith('Licenza negata'));
  });

  testWidgets('"Reopen the window": the app knows the channel plays again', (
    tester,
  ) async {
    final awake = KeepAwake(FakeWindow(), p);
    addTearDown(awake.dispose);
    await tester.runAsync(() async {
      await (await watch(_protected)).close();
      await _until(() => p.state == PlaybackState.failed);
    });
    expect(awake.active, isFalse);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: DrmSurface(engine: drm, playback: p),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Riapri la finestra'));
      await _until(() => browser.shown.lastOrNull?.open != null);
      expect(p.state, PlaybackState.opening);
      browser.shown.last.say('playing');
      await _until(() => p.state == PlaybackState.playing);
      expect(browser.opened, 2);

      // Also when the page is still there and only the channel failed.
      browser.shown.last.say('error', {'code': 6007, 'status': 403});
      await _until(() => p.state == PlaybackState.failed);
      await tester.tap(find.text('Riapri la finestra'));
      await _until(
        () => browser.opened == 3 && browser.shown.last.open != null,
      );
    });
    expect(awake.active, isTrue);
  });

  test('pause pressed in the page: the app knows', () async {
    final page = await watch(_protected);
    page.say('paused', {'on': true});
    await _until(() => p.paused);
    // One press is enough to resume.
    await p.setPaused(!p.paused);
    await _until(() => page.commands.last['cmd'] == 'pause');
    expect(page.commands.last['value'], isFalse);
    expect(page.commands.where((c) => c['cmd'] == 'pause'), hasLength(1));

    page.say('paused', {'on': true});
    await _until(() => p.paused);
    page.say('paused', {'on': false});
    await _until(() => !p.paused);
  });

  group('the picture stays still', () {
    late _Page page;

    Future<void> still({required bool live, int? status}) async {
      page = await watch(_protected);
      page
        ..say('status', {'live': live, 'position': 1, 'end': 60})
        ..say('buffering', {'on': true});
      if (status != null) {
        page.say('hitch', {'code': 1001, 'status': status, 'live': live});
      }
    }

    test('live: after a while it says why and tries again', () async {
      await still(live: true, status: 503);
      await _until(() => p.state == PlaybackState.failed);
      expect(
        p.message,
        startsWith('La sorgente del canale non risponde (codice 503)'),
      );
      expect(p.retryAt, isNotNull);
      // The page does not start again under the error.
      await _until(() => page.commands.last['cmd'] == 'stop');
      await _until(() => page.commands.last['cmd'] == 'open');
      expect(browser.opened, 1);
    });

    test('the source is silent without errors', () async {
      await still(live: true);
      await _until(() => p.state == PlaybackState.failed);
      expect(p.message, startsWith('La sorgente del canale non risponde.'));
    });

    test('it never started, but it is known to be live', () async {
      await p.play(_protected);
      await _until(() => browser.shown.lastOrNull?.open != null);
      browser.shown.last
        ..say('buffering', {'on': true})
        ..say('hitch', {'code': 1003, 'live': true});
      await _until(() => p.state == PlaybackState.failed);
      expect(p.retryAt, isNotNull);
    });

    test('it comes back in time: all as before', () async {
      final said = <bool>[];
      final sub = drm.buffering.listen(said.add);
      addTearDown(sub.cancel);
      await still(live: true, status: 503);
      await _pause(100);
      page.say('buffering', {'on': false});
      await _pause(700);
      expect(p.state, PlaybackState.playing);
      expect(said, [false, true, false]);
    });

    test('a film or a pause: it waits', () async {
      await still(live: false);
      await _pause(700);
      expect(p.state, PlaybackState.playing);
      await still(live: true);
      page.say('paused', {'on': true});
      await _pause(700);
      expect(p.state, PlaybackState.playing);
      page.say('paused', {'on': false});
      await _until(() => p.state == PlaybackState.failed);
    });
  });

  group('windows of a real program', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('browser');
      // It takes a moment to close, like a browser.
      File('${dir.path}/browser').writeAsStringSync(
        '#!/bin/sh\n'
        "trap 'sleep 0.3; exit 0' TERM\n"
        'echo "\$\$ \$1" >> "${dir.path}/log"\n'
        'while :; do sleep 0.1; done\n',
      );
      Process.runSync('chmod', ['+x', '${dir.path}/browser']);
    });
    tearDown(() async {
      await _host(dir).closeWindow();
      dir.deleteSync(recursive: true);
    });

    /// Windows opened until now, and those still there.
    List<String> log() {
      final file = File('${dir.path}/log');
      return file.existsSync() ? file.readAsLinesSync() : const [];
    }

    List<String> alive() => [
      for (final line in log())
        if (Process.runSync('kill', ['-0', line.split(' ').first]).exitCode ==
            0)
          line,
    ];

    test('a clear channel chosen while one is opening: none stays', () async {
      start(_host(dir));
      await p.play(_protected);
      await _until(() => log().length == 1);
      await p.play(_free);
      unawaited(p.play(_protected));
      await _pause(50);
      await p.play(_free);
      await _pause(1000);
      expect(p.channel!.name, 'Libero');
      expect(clear.opened.last, 'http://s/libero');
      expect(alive(), isEmpty);
    });

    test('two asked for together: the last one stays', () async {
      final h = _host(dir);
      final opened = await Future.wait([
        for (final n in [1, 2, 3]) h.openWindow(Uri.parse('http://x/$n')),
      ]);
      // None of them asks for the default browser instead.
      expect(opened, everyElement(isTrue));
      await _pause(800);
      expect(alive().single, endsWith('http://x/3'));
      await h.closeWindow();
      expect(alive(), isEmpty);
    });
  }, skip: Platform.isWindows ? 'no windows of their own there' : false);
}

DrmHost _host(Directory dir) => _System(
  windowProfile: '${dir.path}/profile',
  browsers: ['${dir.path}/missing', '${dir.path}/browser'],
);
