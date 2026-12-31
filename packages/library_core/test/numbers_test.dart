// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

List<ChannelNode> channels(List<int?> numbers) => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString(
          [
            '#EXTM3U',
            for (final (i, n) in numbers.indexed)
              '#EXTINF:-1 tvg-id="c$i"${n == null ? '' : ' tvg-chno="$n"'},'
                  'Canale ${'abcdef'[i]}\nhttp://a/$i',
            '',
          ].join('\n'),
        ),
      ),
    ])
    .allChannels
    .toList();

void main() {
  ChannelNode? find(ChannelNumbers r, int n, List<ChannelNode> all) =>
      r.find(n, visible: all, all: all);

  test('without tvg-chno the position applies, even with own numbers', () {
    final all = channels([null, null, null]);
    expect(find(const ChannelNumbers(), 2, all), all[1]);
    final own = ChannelNumbers({all[2].key.value: 1});
    expect(find(own, 1, all), all[2]);
    expect(find(own, 2, all), all[1]);
    expect(find(own, 4, all), isNull);
  });

  test('double tvg-chno: the first wins; the own number beats them all', () {
    final all = channels([7, 7, null]);
    expect(find(const ChannelNumbers(), 7, all), all[0]);
    expect(find(const ChannelNumbers(), 3, all), isNull);
    final own = ChannelNumbers({all[0].key.value: 9, all[2].key.value: 5});
    expect(find(own, 7, all), all[1]);
    expect(find(own, 5, all), all[2]);
    expect(own.of(all[0]), 9);
  });
}
