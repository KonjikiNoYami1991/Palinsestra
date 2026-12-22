// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/keep_awake.dart';
import 'package:palinsestra/src/playback.dart';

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
        M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,X\nhttp://s/x\n'),
      ),
    ])
    .root
    .allChannels
    .first;

void main() {
  test('schermo acceso solo mentre si guarda (multiview compreso)', () {
    fakeAsync((async) {
      final window = FakeWindow();
      final engine = FakeEngine();
      final p = PlaybackController(engine);
      final awake = KeepAwake(window, p);
      expect(window.awake, isEmpty, reason: 'fermo: decide il sistema');

      p.play(_channel());
      async.flushMicrotasks();
      expect(window.awake, [true]);
      expect(awake.active, isTrue);

      // In errore (con nuovi tentativi in attesa) lo schermo può spegnersi.
      engine.fail();
      async.flushMicrotasks();
      expect(window.awake, [true, false]);

      p.stop();
      async.flushMicrotasks();
      awake.multiview = true;
      expect(window.awake, [true, false, true]);
      awake.multiview = false;
      expect(window.awake, [true, false, true, false]);

      p.play(_channel());
      async.flushMicrotasks();
      awake.dispose();
      expect(window.awake.last, isFalse, reason: 'chiusura: si rilascia');
      p.dispose();
    });
  });
}
