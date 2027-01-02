// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/audio_focus.dart';
import 'package:palinsestra/src/playback.dart';

import 'helpers.dart';

ChannelNode _channel(String url) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 's',
          name: 'Prova',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString('#EXTM3U\n#EXTINF:-1,Prova\n$url\n'),
      ),
    ])
    .allChannels
    .first;

void main() {
  late FakeEngine engine;
  late PlaybackController playback;
  late ValueNotifier<Object?> web;
  late List<bool> asked;
  late AudioFocus focus;

  setUp(() {
    engine = FakeEngine();
    playback = PlaybackController(engine);
    web = ValueNotifier(null);
    asked = [];
    focus = AudioFocus(
      playback,
      webView: web,
      take: (on) async => asked.add(on),
    );
  });
  tearDown(() => playback.dispose());

  Future<void> watch(String url) async {
    await playback.play(_channel(url));
    engine.ready();
  }

  test('taken when it plays, given back when it stops', () async {
    await playback.play(_channel('http://s/uno'));
    expect(asked, isEmpty, reason: 'nothing can be heard yet');
    engine.ready();
    expect(asked, [true]);
    await watch('http://s/due');
    expect(asked, [true], reason: 'kept from one channel to the next');
    await playback.stop();
    expect(asked, [true, false]);
  });

  test('paused by the user: the others can play', () async {
    await watch('http://s/uno');
    await playback.setPaused(true);
    expect(asked, [true, false]);
    focus.told('back');
    expect(playback.paused, isTrue);
    await playback.setPaused(false);
    expect(asked, [true, false, true]);
  });

  test('a call: paused, then it goes on by itself', () async {
    await watch('http://s/uno');
    focus.told('lent');
    expect((playback.paused, focus.lent), (true, true));
    expect(asked, [true], reason: 'not given back, or it would not return');
    focus.told('back');
    expect((playback.paused, focus.lent), (false, false));
  });

  test('another app plays, or the headphones are unplugged: pause', () async {
    await watch('http://s/uno');
    focus.told('lost');
    expect((playback.paused, focus.lent), (true, false));
    expect(asked, [true, false]);
    focus.told('back');
    expect(playback.paused, isTrue);
  });

  test('a call, then another app: it stays paused', () async {
    await watch('http://s/uno');
    focus
      ..told('lent')
      ..told('lost')
      ..told('back');
    expect((playback.paused, focus.lent), (true, false));
    expect(asked.last, isFalse);
  });

  test('shown by the web view, which takes the sound by itself', () async {
    web.value = Object();
    await watch('http://s/uno');
    expect(asked, isEmpty);
    web.value = null;
    expect(asked, [true]);
  });
}
