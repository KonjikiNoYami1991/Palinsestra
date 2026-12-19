// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/playback.dart';

import 'helpers.dart';

/// Un canale con due varianti (stesso `tvg-id`) da una playlist in memoria.
ChannelNode _channel(String text, {String? userAgent}) => LibraryBuilder()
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
  test('tutte le varianti cadono: resta sul canale e riprova', () {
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

      // Dopo 5 s si riparte dalla preferita, sullo stesso canale.
      async.elapse(const Duration(seconds: 5));
      expect(engine.opened.last, 'http://s/hd');
      expect(p.failoverAt, isNull);
      engine.fail();
      async.flushMicrotasks();
      engine.fail();
      async.flushMicrotasks();
      expect(p.message, contains('10 s'));

      // "Riprova ora" annulla l'attesa; quando va, i giri si azzerano.
      p.retryNow();
      async.flushMicrotasks();
      expect(p.retryAt, isNull);
      engine.ready();
      expect(p.state, PlaybackState.playing);
      expect(p.failures, 0);
      async.elapse(const Duration(minutes: 5));
      expect(engine.opened, hasLength(5));

      // Se cade dopo aver funzionato, si riprova anche l'altra variante.
      engine.fail();
      async.flushMicrotasks();
      expect(engine.opened.last, 'http://s/sd');

      // Fermare annulla i tentativi.
      engine.fail();
      async.flushMicrotasks();
      p.stop();
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 5));
      expect(engine.opened, hasLength(6));
      p.dispose();
    });
  });

  test('header: User-Agent della sorgente, quelli del canale vincono', () {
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

  test('volume a passi e muto con ritorno', () async {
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
    await p.changeVolume(5); // alzare toglie il muto
    expect(engine.volume, 65);
    await p.changeVolume(50);
    expect(p.volume, 100);
    await p.setVolume(0);
    await p.toggleMute();
    await p.toggleMute();
    expect(p.volume, 50);
    p.dispose();
  });

  test(
    'replay: indirizzo d\'archivio, niente failover, ritorno alla diretta',
    () {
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
        expect(
          engine.opened.last,
          'http://s/sd?utc=1797667200&lutc=1797670800',
        );
        expect(p.replayTitle, 'Notiziario');
        expect(p.variant!.entry.streamUrl, 'http://s/sd');

        engine.fail();
        async.flushMicrotasks();
        expect(p.state, PlaybackState.failed);
        expect(p.message, contains('Replay non disponibile'));
        expect(engine.opened, hasLength(1), reason: 'niente failover');
        async.elapse(const Duration(minutes: 5));
        expect(engine.opened, hasLength(1), reason: 'niente nuovi tentativi');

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
    },
  );
}
