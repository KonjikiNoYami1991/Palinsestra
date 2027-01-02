// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/data_saver.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/stream_stats.dart';
import 'package:palinsestra/src/tracks.dart';

import 'helpers.dart';

MediaTrack _video(String id, int? height, int bitrate) =>
    MediaTrack(kind: TrackKind.video, id: id, height: height, bitrate: bitrate);

void main() {
  test('the best quality within the limit, or else the lightest', () {
    final all = [
      _video('1', 720, 2149),
      _video('2', 184, 246),
      _video('3', 480, 836),
      _video('4', 1080, 6221),
      // Audio only: it is not a picture.
      _video('5', null, 64),
    ];
    String? pick(int? max) => DataSaver.pick(all, max)?.id;
    expect([pick(null), pick(720), pick(480), pick(0)], ['4', '1', '3', '2']);
    // None within the limit.
    expect(DataSaver.pick([all[0], all[3]], 480)?.id, '1');
    // Lines unknown: mpv has already chosen by bandwidth.
    final blind = [_video('1', null, 900), _video('2', null, 300)];
    expect(DataSaver.pick(blind, 480), isNull);
    expect(DataSaver.pick(blind, 0)?.id, '2');
    expect(DataSaver.pick(const [], 0), isNull);
  });

  test('the technical info says when it has no effect', () {
    String? row(StreamStats s) =>
        {for (final (a, b) in s.describe()) a: b}[DataSaver.title];
    expect(row(const StreamStats()), isNull);
    expect(row(const StreamStats(limit: 480, qualities: 4)), 'fino a 480p');
    expect(
      row(const StreamStats(limit: 480, qualities: 1)),
      contains('una sola qualità'),
    );
  });

  test('the lighter version by itself, never instead of one chosen', () async {
    final root = const LibraryBuilder().build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString(
          '#EXTM3U\n'
          '#EXTINF:-1 tvg-id="uno",Uno FHD\nhttp://x/fhd\n'
          '#EXTINF:-1 tvg-id="uno",Uno HD\nhttp://x/hd\n'
          '#EXTINF:-1 tvg-id="uno",Uno SD\nhttp://x/sd\n',
        ),
      ),
    ]).root;
    final channel = root.allChannels.single;
    final engine = FakeEngine();
    final p = PlaybackController(engine);
    addTearDown(p.dispose);
    int? max;
    p.saving = () => max;
    await p.play(channel);
    expect(engine.opened, ['http://x/fhd']);
    max = 720;
    p.savingChanged();
    await Future<void>.delayed(Duration.zero);
    expect(engine.opened.last, 'http://x/hd');
    await p.play(channel, variant: channel.variants.first);
    max = 0;
    p.savingChanged();
    await Future<void>.delayed(Duration.zero);
    expect(engine.opened.last, 'http://x/fhd');
    await p.play(channel);
    expect(engine.opened.last, 'http://x/sd');
    // In pause it would start playing again, from another point.
    await p.setPaused(true);
    max = null;
    p.savingChanged();
    await Future<void>.delayed(Duration.zero);
    expect((engine.opened.last, p.paused), ('http://x/sd', true));
  });
}
