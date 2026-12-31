// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

List<ChannelNode> _channels() => const LibraryBuilder()
    .build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'a',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString(
          '#EXTINF:-1 tvg-id="1" tvg-chno="7" group-title="Notizie",TG Città\nhttp://x/1\n'
          '#EXTINF:-1 tvg-id="2" group-title="Sport",Eurosport 1\nhttp://x/2\n'
          '#EXTINF:-1 tvg-id="3" tvg-name="Rai Uno",Rai 1 HD\nhttp://x/3\n'
          '#EXTINF:-1 tvg-id="4" group-title="Documentari",Discovery Channel\nhttp://x/4\n'
          '#EXTINF:-1 tvg-id="5" group-title="Notizie",Città Notizie\nhttp://x/5\n',
        ),
      ),
    ])
    .root
    .allChannels
    .toList();

List<String> _find(String q) => [
  for (final c in ChannelSearch(q).rank(_channels())) c.name,
];

void main() {
  test('name, accents and case, order by match', () {
    expect(_find('citta'), ['Città Notizie', 'TG Città']);
    // "TG Città" matches too (group Notizie), but later.
    expect(_find('CITTÀ notizie'), ['Città Notizie', 'TG Città']);
    expect(_find('notizie città'), ['Città Notizie', 'TG Città']);
  });

  test('tvg-name, group and number', () {
    expect(_find('rai uno'), ['Rai 1 HD']);
    expect(_find('sport'), ['Eurosport 1']);
    expect(_find('7'), ['TG Città']);
    expect(_find('documentari discovery'), ['Discovery Channel']);
  });

  test('typos: one letter from 4 up, two from 8 up; short ones exact', () {
    expect(_find('dicsovery'), ['Discovery Channel']);
    expect(_find('discvery chanel'), ['Discovery Channel']);
    expect(_find('eurosprot'), ['Eurosport 1']);
    expect(_find('rau'), isEmpty);
    expect(_find('xyzw'), isEmpty);
  });

  test('empty: everything, in the given order', () {
    expect(_find('  '), hasLength(5));
  });
}
