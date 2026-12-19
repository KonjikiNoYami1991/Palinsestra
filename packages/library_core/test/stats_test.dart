// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="rai1.it" tvg-logo="http://l/1.png" tvg-chno="1" group-title="Italia",Rai 1 FHD
#EXTVLCOPT:http-user-agent=Prova
https://a.example/rai1.m3u8
#EXTINF:-1 tvg-id="rai2.it" group-title="Italia" catchup="default",Rai 2 ᴴᴰ
https://a.example/rai2.m3u8
#EXTINF:-1 group-title="Italia",Rai 3 (SD)
http://b.example/rai3.ts
#EXTINF:-1 group-title="Film",Un film 4K
http://b.example/movie/u/p/10.mkv
#EXTINF:-1 group-title="Film",Rai 1 FHD
https://a.example/rai1.m3u8
#EXTINF:-1 radio="true" group-title="Radio",Radio Uno
http://b.example/radio1.mp3
#EXTINF:-1,Senza gruppo
plugin://plugin.video.esempio/?id=1
#EXTINF:-1 group-title="Film",Serie
#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha
https://c.example/series/u/p/5.mp4
''';

void main() {
  final doc = M3uDocument.parse(utf8.encode(playlist));

  test('qualità dal nome', () {
    expect(StreamQuality.of('Rai 1 FHD'), StreamQuality.fhd);
    expect(StreamQuality.of('Rai 2 ᴴᴰ'), StreamQuality.hd);
    expect(StreamQuality.of('Canale (1080p)'), StreamQuality.fhd);
    expect(StreamQuality.of('Film HD 4K'), StreamQuality.uhd);
    expect(StreamQuality.of('Rai 3'), StreamQuality.unknown);
    expect(
      StreamQuality.of('HDtv'),
      StreamQuality.unknown,
      reason: 'parola intera',
    );
  });

  test('conteggi su tutta la playlist e sulle voci visibili', () {
    final s = PlaylistStats.of(
      'p',
      doc,
      visible: {
        const VariantKey('p', 'Rai 1 FHD'),
        const VariantKey('p', 'Rai 2 ᴴᴰ'),
        const VariantKey('p', 'Rai 1 FHD', 1),
      },
      health: {
        const VariantKey('p', 'Rai 3 (SD)'): HealthRecord(
          const ProbeResult(HealthStatus.notFound),
          DateTime.utc(2026),
          1,
        ),
      },
    );
    expect(s.total, 8);
    expect(s.visible, 3);
    expect(s.hidden, 5);
    expect(
      [for (final g in s.groups) (g.name, g.total, g.visible)],
      [('Italia', 3, 2), ('Film', 3, 1), ('Radio', 1, 0), (null, 1, 0)],
    );
    expect(s.quality[StreamQuality.fhd], 2);
    expect(s.quality[StreamQuality.hd], 1);
    expect(s.quality[StreamQuality.sd], 1);
    expect(s.quality[StreamQuality.uhd], 1);
    expect(s.quality[StreamQuality.unknown], 3);
    expect(s.kinds[StreamKind.live], 5);
    expect(s.kinds[StreamKind.movie], 1);
    expect(s.kinds[StreamKind.series], 1);
    expect(s.kinds[StreamKind.radio], 1);
    expect(s.protocols[StreamProtocol.https], 4);
    expect(s.protocols[StreamProtocol.http], 3);
    expect(s.protocols[StreamProtocol.plugin], 1);
    expect(s.withTvgId, 2);
    expect(s.share(s.withTvgId), 0.25);
    expect(s.withLogo, 1);
    expect(s.withChannelNumber, 1);
    expect(s.withCatchup, 1);
    expect(s.withHeaders, 1);
    expect(s.withDrm, 1);
    expect(s.repeatedUrls, 1);
    expect(s.servers, 3);
    expect(s.health, {HealthStatus.notFound: 1});
    expect('${s.groups}', isNot(contains('example')));
  });

  test('catch-up dichiarato nell\'intestazione vale per tutte', () {
    final d = M3uDocument.parse(
      utf8.encode('#EXTM3U catchup="append"\n#EXTINF:-1,A\nhttp://h/a\n'),
    );
    final s = PlaylistStats.of('p', d);
    expect(s.withCatchup, 1);
    expect(s.visible, 1);
  });
}
