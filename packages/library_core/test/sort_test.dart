// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

/// Channels from `(title, tvg-chno)`, one per variant, in the given order.
List<ChannelNode> _channels(List<(String, String?)> items) {
  final b = StringBuffer('#EXTM3U\n');
  var n = 0;
  for (final (title, chno) in items) {
    b.write('#EXTINF:-1 tvg-id="id$n"');
    if (chno != null) b.write(' tvg-chno="$chno"');
    b.write(',$title\nhttp://x/${n++}\n');
  }
  final lib = const LibraryBuilder().build([
    LoadedPlaylist(
      const PlaylistSource(
        id: 'a',
        name: 'a',
        kind: SourceKind.url,
        location: 'http://a',
      ),
      M3uDocument.parseString(b.toString()),
    ),
  ]);
  return lib.root.allChannels.toList();
}

List<String> _names(List<ChannelNode> c) => [for (final x in c) x.name];

void main() {
  final channels = _channels([
    ('Rai 10', '10'),
    ('rai 2', '2'),
    ('Èlite', null),
    ('Canale 5', '5'),
    ('Rai 2', null),
    ('20 Mediaset', '20'),
    ('Elite', '5'),
  ]);

  test('playlist: order unchanged', () {
    expect(
      _names(sortChannels(channels, ChannelSort.playlist)),
      _names(channels),
    );
  });

  test('alphabetical: natural, ignoring case and accents, stable', () {
    expect(
      _names(sortChannels(channels, ChannelSort.name)),
      // "rai 2" comes before "Rai 2" in the playlist: on a tie it stays that
      // way.
      ['20 Mediaset', 'Canale 5', 'Èlite', 'Elite', 'rai 2', 'Rai 2', 'Rai 10'],
    );
  });

  test('by number: without a number at the end, ties in order', () {
    expect(_names(sortChannels(channels, ChannelSort.number)), [
      'rai 2',
      'Canale 5',
      'Elite',
      'Rai 10',
      '20 Mediaset',
      'Èlite',
      'Rai 2',
    ]);
  });

  test('channel number: decimals and strange values', () {
    final c = _channels([('A', ' 5,1 '), ('B', 'x'), ('C', '')]);
    expect(c.map(channelNumber), [5.1, null, null]);
  });
}
