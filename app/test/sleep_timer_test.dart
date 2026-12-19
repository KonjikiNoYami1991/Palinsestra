// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/sleep_timer.dart';

import 'helpers.dart';

ChannelNode _channel() => LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString('#EXTINF:-1,X\nhttp://s/x\n'),
      ),
    ])
    .root
    .allChannels
    .first;

void main() {
  test('avviso, volume che scende, stop e volume rimesso', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final closed = <bool>[];
      final t = SleepTimer(
        p,
        now: async.getClock(DateTime(2026, 12, 19, 22)).now,
        onCloseApp: () async => closed.add(true),
      );
      p.play(_channel());
      p.setVolume(80);
      async.flushMicrotasks();

      t.start(const Duration(minutes: 5));
      expect(t.active, isTrue);
      expect(formatRemaining(t.remaining), '5 min');
      async.elapse(const Duration(minutes: 3, seconds: 59));
      expect(t.warning, isFalse);
      async.elapse(const Duration(seconds: 2));
      expect(t.warning, isTrue);

      // "Rimanda": 15 minuti in più, niente avviso.
      t.snooze();
      expect(t.warning, isFalse);
      expect(t.remaining, greaterThan(const Duration(minutes: 15)));

      async.elapse(const Duration(minutes: 15, seconds: 45));
      expect(t.warning, isTrue);
      expect(engine.volume, lessThan(80));
      expect(engine.volume, greaterThan(0));

      async.elapse(const Duration(seconds: 30));
      expect(t.active, isFalse);
      expect(p.channel, isNull);
      expect(engine.volume, 80);
      expect(closed, isEmpty);
      t.dispose();
      p.dispose();
    });
  });

  test('a fine programma, annulla, chiudi l\'app', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final clock = async.getClock(DateTime(2026, 12, 19, 22));
      final closed = <bool>[];
      final t = SleepTimer(
        p,
        now: clock.now,
        onCloseApp: () async => closed.add(true),
      );
      p.play(_channel());
      async.flushMicrotasks();

      t.startAt(clock.now().add(const Duration(minutes: 40)));
      expect(t.atProgrammeEnd, isTrue);
      t.cancel();
      async.elapse(const Duration(hours: 1));
      expect(p.channel, isNotNull);

      t
        ..action = SleepAction.closeApp
        ..start(const Duration(minutes: 1));
      expect(t.warning, isTrue);
      async.elapse(const Duration(minutes: 1, seconds: 1));
      expect(p.channel, isNull);
      expect(closed, [true]);
      t.dispose();
      p.dispose();
    });
  });

  test('testo del tempo che manca', () {
    expect(formatRemaining(const Duration(seconds: 45)), '45 s');
    expect(formatRemaining(const Duration(minutes: 4, seconds: 1)), '5 min');
    expect(formatRemaining(const Duration(minutes: 90)), '1 h 30 min');
    expect(formatRemaining(const Duration(hours: 2)), '2 h');
  });

  test('"Stai ancora guardando?": domanda, risposta e stop', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final idle = IdleCheck(
        p,
        now: async.getClock(DateTime(2026, 12, 19, 22)).now,
      );
      p.play(_channel());
      async.flushMicrotasks();

      // Spento: nessuna domanda anche dopo molte ore.
      async.elapse(const Duration(hours: 10));
      expect(idle.asking, isFalse);

      idle.after = const Duration(hours: 2);
      async.elapse(const Duration(hours: 1));
      idle.activity(); // attività: si ricomincia a contare
      async.elapse(const Duration(hours: 1, minutes: 59));
      expect(idle.asking, isFalse);
      async.elapse(const Duration(seconds: 90));
      expect(idle.asking, isTrue);
      idle.activity();
      expect(idle.asking, isFalse);
      expect(p.channel, isNotNull);

      // Nessuna risposta: la riproduzione si ferma.
      async.elapse(const Duration(hours: 2, minutes: 1));
      expect(idle.asking, isFalse);
      expect(p.channel, isNull);

      // Senza canale non chiede niente.
      async.elapse(const Duration(hours: 5));
      expect(idle.asking, isFalse);
      idle.dispose();
      p.dispose();
    });
  });
}
