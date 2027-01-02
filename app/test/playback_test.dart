// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/playback.dart';

import 'helpers.dart';

/// A channel with two variants (same `tvg-id`) from an in-memory playlist.
ChannelNode _channel(String text, {String? userAgent}) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
          userAgent: userAgent,
        ),
        M3uDocument.parseString(text),
      ),
    ])
    .root
    .allChannels
    .first;

const _two =
    '#EXTM3U\n'
    '#EXTINF:-1 tvg-id="x",X HD\nhttp://s/hd\n'
    '#EXTINF:-1 tvg-id="x",X\nhttp://s/sd\n';

void main() {
  wltvTests();
  test('“perhaps protected” goes away once the channel plays', () {
    fakeAsync((async) {
      final before = ProtectionMemory.current;
      ProtectionMemory.current = ProtectionMemory();
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final c = _channel(
        '#EXTM3U\n#EXTINF:-1 ${Protection.attribute}="maybe",X\n'
        'http://s/stream/1?token=t\n',
      );
      p.play(c);
      async.flushMicrotasks();
      expect(c.protection, Protection.maybe);
      engine.ready();
      async.flushMicrotasks();
      expect(p.state, PlaybackState.playing);
      expect(c.protection, Protection.free);
      p.stop();
      async.flushMicrotasks();
      ProtectionMemory.current = before;
    });
  });

  test('all variants go down: stays on the channel and retries', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      p.play(_channel(_two));
      async.flushMicrotasks();
      engine.fail();
      async.flushMicrotasks();
      expect(p.failoverAt, isNotNull);
      engine.fail();
      async.flushMicrotasks();
      expect(engine.opened, ['http://s/hd', 'http://s/sd']);
      expect(p.state, PlaybackState.failed);
      expect(p.message, contains('Nuovo tentativo tra 5 s'));
      expect(p.retryAt, isNotNull);

      // After 5 s it starts again from the preferred one, on the same channel.
      async.elapse(const Duration(seconds: 5));
      expect(engine.opened.last, 'http://s/hd');
      expect(p.failoverAt, isNull);
      engine.fail();
      async.flushMicrotasks();
      engine.fail();
      async.flushMicrotasks();
      expect(p.message, contains('10 s'));

      // "Retry now" cancels the wait; when it works, the rounds are reset.
      p.retryNow();
      async.flushMicrotasks();
      expect(p.retryAt, isNull);
      engine.ready();
      expect(p.state, PlaybackState.playing);
      expect(p.failures, 0);
      async.elapse(const Duration(minutes: 5));
      expect(engine.opened, hasLength(5));

      // If it drops after having worked, the other variant is tried again too.
      engine.fail();
      async.flushMicrotasks();
      expect(engine.opened.last, 'http://s/sd');

      // Stopping cancels the attempts.
      engine.fail();
      async.flushMicrotasks();
      p.stop();
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 5));
      expect(engine.opened, hasLength(6));
      p.dispose();
    });
  });

  test(
    'the last choice wins, even if the PIN check of the one before is slow',
    () async {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final a = _channel('#EXTM3U\n#EXTINF:-1 catchup="shift",A\nhttp://s/a\n');
      final b = _channel('#EXTM3U\n#EXTINF:-1,B\nhttp://s/b\n');
      late Completer<bool> slow;
      p.gate = (c) => c.name == 'A' ? slow.future : Future.value(true);

      slow = Completer();
      final live = p.play(a);
      await p.play(b);
      slow.complete(true);
      await live;
      expect(p.channel?.name, 'B');

      slow = Completer();
      final start = DateTime.utc(2026, 7, 14, 20);
      final replay = p.playReplay(
        a,
        title: 'T',
        start: start,
        end: start.add(const Duration(hours: 1)),
        now: start.add(const Duration(hours: 2)),
      );
      await p.stop();
      slow.complete(true);
      expect(await replay, isFalse);
      expect(p.channel, isNull);
      expect(engine.opened, ['http://s/b']);
    },
  );

  test('headers: the source User-Agent, those of the channel win', () {
    final c = _channel(
      '#EXTINF:-1,A\n'
      '#EXTVLCOPT:http-user-agent=Canale/1\n'
      'http://s/a|Referer=https%3A%2F%2Fr.example%2F\n',
      userAgent: 'Sorgente/1',
    );
    expect(PlaybackController.headersOf(c.primary), {
      'User-Agent': 'Canale/1',
      'Referer': 'https://r.example/',
    });
    final d = _channel('#EXTINF:-1,A\nhttp://s/a\n', userAgent: 'Sorgente/1');
    expect(PlaybackController.headersOf(d.primary), {
      'User-Agent': 'Sorgente/1',
    });
  });

  test('volume in steps and mute with return', () async {
    final engine = FakeEngine();
    final p = PlaybackController(engine);
    await p.setVolume(60);
    await p.toggleMute();
    expect(p.muted, isTrue);
    expect(engine.volume, 0);
    await p.toggleMute();
    expect(p.muted, isFalse);
    expect(engine.volume, 60);
    await p.toggleMute();
    await p.changeVolume(5); // turning it up unmutes
    expect(engine.volume, 65);
    await p.changeVolume(50);
    expect(p.volume, 100);
    await p.setVolume(0);
    await p.toggleMute();
    await p.toggleMute();
    expect(p.volume, 50);
    p.dispose();
  });

  test('catch-up: archive address, no failover, back to live', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final channel = _channel(
        '#EXTM3U\n'
        '#EXTINF:-1 tvg-id="x",X HD\nhttp://s/hd\n'
        '#EXTINF:-1 tvg-id="x" catchup="shift",X\nhttp://s/sd\n',
      );
      final start = DateTime.utc(2026, 12, 19, 8);
      p.playReplay(
        channel,
        title: 'Notiziario',
        start: start,
        end: start.add(const Duration(minutes: 30)),
        now: DateTime.utc(2026, 12, 19, 9),
      );
      async.flushMicrotasks();
      expect(engine.opened.last, 'http://s/sd?utc=1797667200&lutc=1797670800');
      expect(p.replayTitle, 'Notiziario');
      expect(p.variant!.entry.streamUrl, 'http://s/sd');

      engine.fail();
      async.flushMicrotasks();
      expect(p.state, PlaybackState.failed);
      expect(p.message, contains('Replay non disponibile'));
      expect(engine.opened, hasLength(1), reason: 'no failover');
      async.elapse(const Duration(minutes: 5));
      expect(engine.opened, hasLength(1), reason: 'no new attempts');

      p.play(channel);
      async.flushMicrotasks();
      expect(p.replayTitle, isNull);
      expect(engine.opened.last, 'http://s/hd');

      final noArchive = _channel(_two);
      var ok = true;
      p
          .playReplay(noArchive, title: 'T', start: start, end: start)
          .then((v) => ok = v);
      async.flushMicrotasks();
      expect(ok, isFalse);
    });
  });

  test('"Try again" after a failed catch-up tries the catch-up', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final start = DateTime.now().subtract(const Duration(hours: 3));
      p.playReplay(
        _channel('#EXTM3U\n#EXTINF:-1 catchup="shift",X\nhttp://s/x\n'),
        title: 'Notiziario',
        start: start,
        end: start.add(const Duration(minutes: 30)),
      );
      async.flushMicrotasks();
      engine.fail();
      async.flushMicrotasks();
      expect(p.state, PlaybackState.failed);
      p.retryNow();
      async.flushMicrotasks();
      expect(engine.opened, hasLength(2));
      expect(engine.opened.last, engine.opened.first);
      expect((p.replayTitle, p.state), ('Notiziario', PlaybackState.opening));
      p.dispose();
    });
  });
}

/// Fake resolver: it answers according to the map (exception or stream).
class _FakeResolver implements PluginResolver {
  _FakeResolver(this.answers);
  final Map<String, Object> answers;
  final asked = <String>[];
  Completer<void>? gate;

  @override
  bool handles(String url) => isWltvUrl(url);

  @override
  Future<ResolvedStream> resolve(String url) async {
    asked.add(url);
    if (gate case final g?) await g.future;
    return switch (answers[url]) {
      final ResolvedStream s => s,
      final WltvException e => throw e,
      final StateError e => throw e,
      _ => throw const WltvException('not_found', 'Non disponibile'),
    };
  }
}

const _wltv = 'plugin://plugin.video.wltvhelper/?play/rai/Rai 1';
const _wltvAndHttp =
    '#EXTM3U\n'
    '#EXTINF:-1 tvg-id="r",Rai 1\n$_wltv\n'
    '#EXTINF:-1 tvg-id="r",Rai 1 HD\nhttp://s/rai\n';

void wltvTests() {
  group('WorldLiveTV channels (plugin://)', () {
    test('resolved by the sidecar, with the broadcaster headers', () async {
      final engine = FakeEngine();
      final resolver = _FakeResolver({
        _wltv: const ResolvedStream(
          url: 'https://cdn/rai1.m3u8',
          headers: {'user-agent': 'Broadcaster', 'Referer': 'https://rai'},
        ),
      });
      final p = PlaybackController(engine, pluginResolver: resolver);
      await p.play(_channel(_wltvAndHttp, userAgent: 'Sorgente'));
      expect(resolver.asked, [_wltv]);
      expect(engine.opened, ['https://cdn/rai1.m3u8']);
      expect(engine.headers.single, {
        'user-agent': 'Broadcaster',
        'Referer': 'https://rai',
      });
      expect(p.state, PlaybackState.opening);
    });

    test('resolver error: failover to the normal variant', () async {
      final engine = FakeEngine();
      final p = PlaybackController(
        engine,
        pluginResolver: _FakeResolver({
          _wltv: const WltvException('timeout', 'Il sito non ha risposto'),
        }),
      );
      await p.play(_channel(_wltvAndHttp));
      await Future<void>.delayed(Duration.zero);
      expect(engine.opened, ['http://s/rai']);
      expect(p.message, startsWith('Il sito non ha risposto, passo a'));
    });

    test('DRM: it says so and does not retry', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(
          engine,
          pluginResolver: _FakeResolver({
            _wltv: const ResolvedStream(
              url: 'https://cdn/x.mpd',
              drm: DrmInfo([DrmConfig(DrmSystem.widevine)]),
            ),
          }),
        );
        p.play(_channel('#EXTM3U\n#EXTINF:-1 tvg-id="r",Rai 1\n$_wltv\n'));
        async.flushMicrotasks();
        expect(engine.opened, isEmpty);
        expect(p.state, PlaybackState.failed);
        expect(p.message, contains('DRM (Widevine)'));
        expect(p.retryAt, isNull);
      });
    });

    test('temporary error without alternatives: retries later', () {
      fakeAsync((async) {
        final resolver = _FakeResolver({
          _wltv: const WltvException('timeout', 'Il sito non ha risposto'),
        });
        final p = PlaybackController(FakeEngine(), pluginResolver: resolver);
        p.play(_channel('#EXTM3U\n#EXTINF:-1 tvg-id="r",Rai 1\n$_wltv\n'));
        async.flushMicrotasks();
        expect(p.message, contains('Il sito non ha risposto. Nuovo tentativo'));
        async.elapse(const Duration(seconds: 5));
        expect(resolver.asked, hasLength(2));
      });
    });

    test('an unforeseen error does not leave it on "opening"', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final resolver = _FakeResolver({_wltv: StateError('boh')})
          ..gate = Completer<void>();
        final p = PlaybackController(engine, pluginResolver: resolver);
        final channel = _channel(
          '#EXTM3U\n#EXTINF:-1 tvg-id="r",Rai 1\n$_wltv\n',
        );
        p.play(channel);
        async.flushMicrotasks();
        expect(p.state, PlaybackState.opening);
        // Of a channel already left: it concerns nobody.
        p.play(_channel(_two));
        resolver.gate!.complete();
        async.flushMicrotasks();
        expect(p.state, PlaybackState.opening);
        expect(engine.opened, ['http://s/hd']);

        p.play(channel);
        async.flushMicrotasks();
        expect(p.state, PlaybackState.failed);
        expect(p.retryAt, isNotNull);
      });
    });

    test('response arrived after a channel change: discarded', () async {
      final engine = FakeEngine();
      final resolver = _FakeResolver({
        _wltv: const ResolvedStream(url: 'https://cdn/tardi.m3u8'),
      })..gate = Completer<void>();
      final p = PlaybackController(engine, pluginResolver: resolver);
      final pending = p.play(
        _channel('#EXTM3U\n#EXTINF:-1 tvg-id="r",Rai 1\n$_wltv\n'),
      );
      await Future<void>.delayed(Duration.zero);
      await p.play(_channel(_two));
      resolver.gate!.complete();
      await pending;
      expect(engine.opened, ['http://s/hd']);
    });

    test('without a resolver: it says so', () async {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      await p.play(_channel('#EXTM3U\n#EXTINF:-1,R\n$_wltv\n'));
      expect(engine.opened, isEmpty);
      expect(p.message, contains('componente'));
    });
  });
}
