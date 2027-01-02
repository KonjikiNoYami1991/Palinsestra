// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/keep_awake.dart';
import 'package:palinsestra/src/playback.dart';

import 'helpers.dart';

ChannelNode _channel([String url = 'http://s/x']) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,X\n$url\n'),
      ),
    ])
    .root
    .allChannels
    .first;

void main() {
  test('screen kept on only while watching (multiview included)', () {
    fakeAsync((async) {
      final window = FakeWindow();
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final awake = KeepAwake(window, p);
      expect(window.awake, isEmpty, reason: 'stopped: the system decides');

      p.play(_channel());
      async.flushMicrotasks();
      expect(window.awake, [true]);
      expect(awake.active, isTrue);

      // In error (with new attempts pending) the screen may turn off.
      engine.fail();
      async.flushMicrotasks();
      expect(window.awake, [true, false]);

      p.stop();
      async.flushMicrotasks();
      awake.multiview = true;
      expect(window.awake, [true, false, true]);
      awake.multiview = false;
      expect(window.awake, [true, false, true, false]);

      // A film that is over stays on its last frame.
      p.play(_channel('http://s/film.mp4'));
      async.flushMicrotasks();
      engine.ready();
      expect(window.awake.last, isTrue);
      engine.end();
      async.flushMicrotasks();
      expect(window.awake.last, isFalse);

      p.play(_channel());
      async.flushMicrotasks();
      awake.dispose();
      expect(window.awake.last, isFalse, reason: 'closing: it is released');
      p.dispose();
    });
  });
}
