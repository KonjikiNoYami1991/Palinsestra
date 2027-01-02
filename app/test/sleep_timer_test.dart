// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/sleep_timer.dart';

import 'helpers.dart';

ChannelNode _channel() => const LibraryBuilder()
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
  test('notice, volume going down, stop and volume put back', () {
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

      // "Postpone": 15 more minutes, no warning.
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

  test('muted before or during the fade: still muted afterwards', () {
    for (final before in [true, false]) {
      fakeAsync((async) {
        final engine = FakeEngine();
        final p = PlaybackController(engine);
        final t = SleepTimer(
          p,
          now: async.getClock(DateTime(2026, 12, 19, 22)).now,
        );
        p
          ..play(_channel())
          ..setVolume(70);
        async.flushMicrotasks();
        if (before) p.toggleMute();
        t.start(const Duration(minutes: 2));
        async.elapse(const Duration(seconds: 100));
        expect(t.fading, !before);
        if (!before) p.toggleMute();
        async.elapse(const Duration(seconds: 10));
        expect(p.muted, isTrue);
        async.elapse(const Duration(seconds: 20));
        expect(p.channel, isNull);
        expect((p.muted, engine.volume, t.fading), (true, 0, false));
        p.toggleMute();
        async.flushMicrotasks();
        expect(engine.volume, 70);
        t.dispose();
        p.dispose();
      });
    }
  });

  test('at the end of the programme, cancel, close the app', () {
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

  test('iPhone: an app cannot close itself, so it only stops', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final p = PlaybackController(FakeEngine());
    addTearDown(p.dispose);
    expect(SleepTimer.canCloseApp, isFalse);
    // Chosen on another device, and arrived with the preferences.
    p.sleepTimer.action = SleepAction.closeApp;
    expect(p.sleepTimer.action, SleepAction.stopPlayback);
  });

  test('text of the time left', () {
    expect(formatRemaining(const Duration(seconds: 45)), '45 s');
    expect(formatRemaining(const Duration(minutes: 4, seconds: 1)), '5 min');
    expect(formatRemaining(const Duration(minutes: 90)), '1 h 30 min');
    expect(formatRemaining(const Duration(hours: 2)), '2 h');
  });

  test('"Are you still watching?": question, answer and stop', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final idle = IdleCheck(
        p,
        now: async.getClock(DateTime(2026, 12, 19, 22)).now,
      );
      p.play(_channel());
      async.flushMicrotasks();

      // Off: no question even after many hours.
      async.elapse(const Duration(hours: 10));
      expect(idle.asking, isFalse);

      idle.after = const Duration(hours: 2);
      async.elapse(const Duration(hours: 1));
      idle.activity(); // activity: counting starts again
      async.elapse(const Duration(hours: 1, minutes: 59));
      expect(idle.asking, isFalse);
      async.elapse(const Duration(seconds: 90));
      expect(idle.asking, isTrue);
      idle.activity();
      expect(idle.asking, isFalse);
      expect(p.channel, isNotNull);

      // No answer: playback stops.
      async.elapse(const Duration(hours: 2, minutes: 1));
      expect(idle.asking, isFalse);
      expect(p.channel, isNull);

      // Without a channel it asks nothing.
      async.elapse(const Duration(hours: 5));
      expect(idle.asking, isFalse);

      // Multiview: the main player is stopped, the tiles are not.
      var tiles = true, stops = 0;
      idle.elsewhere = () => tiles;
      p.stopOthers = () async {
        stops++;
        tiles = false;
      };
      idle.activity();
      async.elapse(const Duration(hours: 2, seconds: 1));
      expect(idle.asking, isTrue);
      async.elapse(const Duration(minutes: 1));
      expect((stops, idle.asking), (1, false));
      idle.dispose();
      p.dispose();
    });
  });
}
