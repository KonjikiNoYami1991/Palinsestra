// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:palinsestra/src/epg_coverage.dart';

void main() {
  final now = DateTime.utc(2026, 12, 19, 12);

  List<ChannelVariant> variants(String m3u, {LibraryRules? rules}) {
    final lib = LibraryBuilder(rules ?? const LibraryRules()).build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.url,
          location: 'http://a',
        ),
        M3uDocument.parseString(m3u),
      ),
    ]);
    return [for (final c in lib.allChannels) ...c.variants];
  }

  const m3u = '''#EXTM3U
#EXTINF:-1 tvg-id="Rai1.it",Rai 1
http://x/1
#EXTINF:-1 tvg-id="rai2.it",Rai 2
http://x/2
#EXTINF:-1 tvg-id="vecchio.it",Vecchio
http://x/3
#EXTINF:-1 tvg-id="boh.it",Boh
http://x/4
#EXTINF:-1,Rai 3 HD
http://x/5
#EXTINF:-1,Sconosciuto
http://x/6
''';

  final ends = {
    'rai1.it': now.add(const Duration(days: 3)),
    'rai2.it': now.add(const Duration(hours: 2)),
    'vecchio.it': now.subtract(const Duration(days: 1)),
    'rai3.it': now.add(const Duration(days: 2)),
  };
  const channels = <GuideChannel>[
    (id: 'Rai1.it', names: ['Rai 1']),
    (id: 'rai2.it', names: ['Rai 2']),
    (id: 'vecchio.it', names: ['Vecchio']),
    (id: 'Rai3.it', names: ['Rai 3']),
  ];

  test('stati, maiuscole indifferenti e suggerimenti per nome', () {
    final c = computeEpgCoverage(
      variants: variants(m3u),
      guideEnds: ends,
      guideChannels: channels,
      now: now,
    );
    final by = {for (final i in c.items) i.title: i};
    expect(by['Rai 1']!.status, CoverageStatus.covered);
    expect(by['Rai 2']!.status, CoverageStatus.ending);
    expect(by['Vecchio']!.status, CoverageStatus.expired);
    expect(by['Boh']!.status, CoverageStatus.unknownId);
    expect(by['Rai 3 HD']!.status, CoverageStatus.noId);
    expect(by['Rai 3 HD']!.sureSuggestion?.id, 'rai3.it');
    expect(by['Sconosciuto']!.suggestions, isEmpty);
    expect(c.ratio, closeTo(2 / 6, 0.001));
    expect(c.sure.map((i) => i.title), ['Rai 3 HD']);
    expect(c.guideChannels, 4);
  });

  test('abbinamento a mano: conta per la guida', () {
    final c = computeEpgCoverage(
      variants: variants(
        m3u,
        rules: LibraryRules(
          epgLinks: {const VariantKey('a', 'Rai 3 HD'): 'RAI3.it'},
        ),
      ),
      guideEnds: ends,
      guideChannels: channels,
      now: now,
    );
    final i = c.items.firstWhere((i) => i.title == 'Rai 3 HD');
    expect(i.status, CoverageStatus.covered);
    expect(i.linked, isTrue);
    expect(i.epgId, 'rai3.it');
  });
}
