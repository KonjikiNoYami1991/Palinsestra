// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;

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

DateTime Function() _clock(FakeAsync async) =>
    async.getClock(DateTime(2027)).now;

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
      final p = PlaybackController(engine, now: _clock(async));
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
      async.elapse(const Duration(minutes: 5));
      expect(p.failures, 0);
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

  test('a source that starts and closes at once is not hammered', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine, now: _clock(async));
      p.play(_channel(_two));
      async.flushMicrotasks();
      // "Too many connections": a notice of two seconds, then the end.
      final waits = <int>[];
      for (var i = 0; i < 12; i++) {
        engine.ready();
        async.elapse(const Duration(seconds: 2));
        engine.end();
        async.flushMicrotasks();
        if (p.state != PlaybackState.failed) continue;
        waits.add(p.retryAt!.difference(DateTime.now()).inSeconds + 1);
        async.elapse(Duration(seconds: waits.last));
      }
      expect(waits, [5, 10, 20, 40, 80, 120]);
      p.dispose();
    });
  });

  test('live stream closed by the source: reopened at once if it played', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine, now: _clock(async));
      p.play(_channel(_two));
      async.flushMicrotasks();
      engine.ready();
      async.elapse(const Duration(seconds: 21));
      engine.end();
      async.flushMicrotasks();
      expect(engine.opened, ['http://s/hd', 'http://s/hd']);
      expect(p.state, PlaybackState.opening);
      p.dispose();
    });
  });

  group('the picture stands still', () {
    Timeline upTo(int seconds) => Timeline(
      position: const Duration(seconds: 50),
      start: Duration.zero,
      end: Duration(seconds: seconds),
      live: true,
    );

    test('it says so, and a live channel is opened again', () {
      fakeAsync((async) {
        final engine = FakeEngine()..line = upTo(50);
        final p = PlaybackController(engine, now: _clock(async));
        p.play(_channel('#EXTM3U\n#EXTINF:-1,X\nhttp://s/x\n'));
        async.flushMicrotasks();
        engine.ready();
        async.elapse(const Duration(minutes: 1));
        // A moment, as when moving along the stream: nothing.
        engine.waiting();
        async.elapse(const Duration(seconds: 1));
        engine.ready();
        async.elapse(const Duration(seconds: 1));
        expect(p.stalled, isFalse);

        engine.waiting();
        async.elapse(const Duration(seconds: 2));
        expect(p.stalled, isTrue);
        engine.ready();
        expect(p.stalled, isFalse);

        // It had been playing well: at once, from the same variant.
        engine.waiting();
        async.elapse(const Duration(milliseconds: 11900));
        expect(engine.opened, hasLength(1));
        async.elapse(const Duration(milliseconds: 200));
        expect(engine.opened, hasLength(2));
        expect((p.state, p.stalled), (PlaybackState.opening, false));

        // The second time in a row it waits as after an error, more and more.
        for (final wait in [5, 10, 20]) {
          engine.ready();
          async.elapse(const Duration(seconds: 6));
          engine.waiting();
          async.elapse(const Duration(seconds: 13));
          expect(p.state, PlaybackState.failed);
          expect(p.message, contains('ha smesso di mandare il canale'));
          expect(p.message, contains('tra $wait s'));
          async.elapse(Duration(seconds: wait));
          expect(p.state, PlaybackState.opening);
        }
        p.dispose();
      });
    });

    test('at the opening, only if there is another version to try', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(engine, now: _clock(async));
        p.play(_channel(_two));
        async.elapse(const Duration(seconds: 11));
        expect(engine.opened, hasLength(1));
        async.elapse(const Duration(seconds: 2));
        expect(engine.opened, hasLength(2));
        expect(p.message, contains('non risponde'));
        // The last one has all the time of the settings.
        async.elapse(const Duration(seconds: 25));
        expect(engine.opened, hasLength(2));
        expect(p.state, PlaybackState.opening);

        // While the reserve fills up the channel is coming.
        p.retryNow();
        async.flushMicrotasks();
        engine.line = upTo(9);
        async.elapse(const Duration(seconds: 25));
        expect(engine.opened, hasLength(3));
        engine.ready();
        expect(p.state, PlaybackState.playing);
        p.dispose();
      });
    });

    test('not while something arrives, in pause, or in a film', () {
      fakeAsync((async) {
        final engine = FakeEngine()..line = upTo(50);
        final p = PlaybackController(engine, now: _clock(async));
        p.play(_channel('#EXTM3U\n#EXTINF:-1,X\nhttp://s/x\n'));
        async.flushMicrotasks();
        engine.ready();
        // A reserve of 30 seconds fills up as the channel goes on.
        engine.waiting();
        for (var i = 1; i <= 30; i++) {
          async.elapse(const Duration(seconds: 1));
          engine.line = upTo(50 + i);
        }
        expect(p.stalled, isTrue);
        expect(engine.opened, hasLength(1));
        p.setPaused(true);
        async.elapse(const Duration(minutes: 5));
        expect(p.stalled, isFalse);
        expect(engine.opened, hasLength(1));
        // On resuming, nothing has arrived yet.
        p.setPaused(false);
        async.elapse(const Duration(seconds: 2));
        expect(p.stalled, isTrue);

        p.play(_channel('#EXTM3U\n#EXTINF:-1,X\nhttp://s/x.mp4\n'));
        async.flushMicrotasks();
        engine.ready();
        engine.waiting();
        async.elapse(const Duration(minutes: 1));
        expect(p.stalled, isTrue);
        expect(engine.opened, hasLength(2));
        p.stop();
        async.flushMicrotasks();
        expect(p.stalled, isFalse);
        p.dispose();
      });
    });

    test('a shorter wait chosen by the user counts', () {
      fakeAsync((async) {
        final before = NetworkOptions.current;
        NetworkOptions.current = const NetworkOptions(
          timeout: Duration(seconds: 10),
        );
        final engine = FakeEngine();
        final p = PlaybackController(engine, now: _clock(async));
        p.play(_channel(_two));
        async.flushMicrotasks();
        engine.ready();
        engine.waiting();
        async.elapse(const Duration(milliseconds: 10100));
        // It had only just started: the other variant.
        expect(engine.opened.last, 'http://s/sd');
        p.dispose();
        NetworkOptions.current = before;
      });
    });
  });

  group('films', () {
    const film = '#EXTM3U\n#EXTINF:5400,Film\nhttp://s/film.mp4\n';
    Timeline at(int seconds) => Timeline(
      position: Duration(seconds: seconds),
      start: Duration.zero,
      end: const Duration(seconds: 5400),
      live: false,
    );

    test('the connection drops: it resumes from there, then it says so', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(engine)..play(_channel(film));
        async.flushMicrotasks();
        engine
          ..ready()
          ..line = at(4200)
          ..end();
        async.flushMicrotasks();
        expect(engine.opened, hasLength(2));
        expect(p.state, PlaybackState.opening);
        // The source is not back yet: the place is not forgotten.
        engine.fail();
        async.elapse(const Duration(seconds: 5));
        expect(engine.opened, hasLength(3));
        expect(engine.seeks, isEmpty);
        engine.ready();
        expect(engine.seeks, [const Duration(seconds: 4197)]);

        // Again in the same place.
        engine
          ..line = at(4205)
          ..end();
        async.flushMicrotasks();
        expect(p.state, PlaybackState.failed);
        expect(p.message, contains('La connessione è caduta'));
        expect(engine.opened, hasLength(3));
        p.retryNow();
        async.flushMicrotasks();
        engine.ready();
        expect(engine.opened, hasLength(4));
        expect(engine.seeks.last, const Duration(seconds: 4202));

        // Much further on, it reopens by itself again.
        engine
          ..line = at(5000)
          ..end();
        async.flushMicrotasks();
        expect(engine.opened, hasLength(5));
        // Another film starts from the beginning.
        p.play(_channel('#EXTM3U\n#EXTINF:60,B\nhttp://s/b.mp4\n'));
        async.flushMicrotasks();
        final seeks = engine.seeks.length;
        engine.ready();
        expect(engine.seeks, hasLength(seeks));
        p.dispose();
      });
    });

    test('a catch-up programme that drops resumes from there', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(engine);
        final start = DateTime.now().subtract(const Duration(hours: 3));
        p.playReplay(
          _channel('#EXTM3U\n#EXTINF:-1 catchup="shift",X\nhttp://s/x\n'),
          title: 'Programme',
          start: start,
          end: start.add(const Duration(minutes: 90)),
        );
        async.flushMicrotasks();
        engine
          ..ready()
          ..line = at(1200)
          ..end();
        async.flushMicrotasks();
        expect(engine.opened, hasLength(2));
        expect(engine.opened.last, contains('utc='));
        expect(p.replayTitle, 'Programme');
        engine.ready();
        expect(engine.seeks, [const Duration(seconds: 1197)]);
        engine.end();
        async.flushMicrotasks();
        expect(p.message, contains('La connessione è caduta'));
        // The programme again, not the live channel.
        p.retryNow();
        async.flushMicrotasks();
        expect(engine.opened.last, contains('utc='));
        engine.ready();
        expect(engine.seeks, hasLength(2));
        p.dispose();
      });
    });

    test('over: it says so, goes back, starts again', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(engine)..play(_channel(film));
        async.flushMicrotasks();
        engine
          ..ready()
          ..line = at(5399)
          ..end();
        async.flushMicrotasks();
        expect((p.state, p.ended), (PlaybackState.playing, true));
        expect(engine.opened, hasLength(1));

        p.seekBy(const Duration(seconds: 10));
        async.flushMicrotasks();
        expect(engine.seeks, isEmpty);
        // mpv stops at the end: going back starts it again.
        engine.paused = true;
        p.seekBy(const Duration(seconds: -10));
        async.flushMicrotasks();
        expect(engine.seeks, [const Duration(seconds: 5389)]);
        expect((p.ended, p.paused, engine.paused), (false, false, false));

        engine.end();
        async.flushMicrotasks();
        expect(p.ended, isTrue);
        // The pause key: from the beginning.
        p.setPaused(true);
        async.flushMicrotasks();
        expect(engine.opened, hasLength(2));
        engine.ready();
        expect((p.ended, p.paused), (false, false));
        expect(engine.seeks, hasLength(1));
        p.dispose();
      });
    });

    test('a file of this computer cut short is simply over', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(engine);
        p.play(_channel('#EXTM3U\n#EXTINF:1,X\n/videos/rec.ts\n'));
        async.flushMicrotasks();
        engine
          ..ready()
          ..line = at(1200)
          ..end();
        async.flushMicrotasks();
        expect(p.ended, isTrue);
        expect(engine.opened, hasLength(1));
        p.dispose();
      });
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

    test('the channel just left no longer has a say', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final resolver = _FakeResolver({
          _wltv: const ResolvedStream(url: 'https://cdn/rai1.m3u8'),
        })..gate = Completer<void>();
        final p = PlaybackController(engine, pluginResolver: resolver);
        p.play(_channel(_two));
        async.flushMicrotasks();
        p.play(_channel('#EXTM3U\n#EXTINF:-1,Rai 1\n$_wltv\n'));
        async.flushMicrotasks();
        // The link is being looked for: the engine still has the other channel.
        engine.ready();
        expect(p.state, PlaybackState.opening);
        engine
          ..end()
          ..fail();
        async.flushMicrotasks();
        expect((p.state, p.message), (PlaybackState.opening, null));
        resolver.gate!.complete();
        async.flushMicrotasks();
        expect(engine.opened, ['http://s/hd', 'https://cdn/rai1.m3u8']);
        engine.ready();
        expect(p.state, PlaybackState.playing);
        p.dispose();
      });
    });

    test('link not found: the channel from before does not play on', () async {
      final engine = FakeEngine();
      final p = PlaybackController(engine, pluginResolver: _FakeResolver({}));
      await p.play(_channel(_two));
      engine.ready();
      await p.play(_channel('#EXTM3U\n#EXTINF:-1,Rai 1\n$_wltv\n'));
      expect(p.state, PlaybackState.failed);
      expect(engine.stops, 1);
      p.dispose();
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
