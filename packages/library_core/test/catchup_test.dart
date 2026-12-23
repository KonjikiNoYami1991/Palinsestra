// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

M3uEntry entry(String attrs, String url) =>
    M3uDocument.parseString('#EXTM3U\n#EXTINF:-1 $attrs,Canale\n$url\n')
        .entries
        .single;

void main() {
  final start = DateTime.utc(2026, 12, 18, 20, 30);
  final end = DateTime.utc(2026, 12, 18, 21, 15);
  final now = DateTime.utc(2026, 12, 19, 9);

  String? url(String attrs, String live, {Map<String, String>? header}) {
    final e = entry(attrs, live);
    final info = catchupOf(e, header: header ?? const {});
    if (info == null) return null;
    return catchupUrl(e, info, start: start, end: end, now: now);
  }

  test('default con segnaposto e formati', () {
    expect(
      url(
        'catchup="default" catchup-source="http://h/a?s={utc}&e={utcend}&d={duration:60}&t={Y}{m}{d}{H}{M}"',
        'http://h/live',
      ),
      'http://h/a?s=1797625800&e=1797628500&d=45&t=202612182030',
    );
    expect(
      url(
        'catchup-source="http://h/\${start:Y-m-d_H-M-S}/\${offset:60}"',
        'http://h/live',
      ),
      'http://h/2026-12-18_20-30-00/750',
    );
  });

  test('append e shift', () {
    expect(
      url('catchup="append" catchup-source="?from={utc}"', 'http://h/c.m3u8'),
      'http://h/c.m3u8?from=1797625800',
    );
    expect(
      url('catchup="shift"', 'http://h/c.m3u8?tok=1'),
      'http://h/c.m3u8?tok=1&utc=1797625800&lutc=1797670800',
    );
  });

  test('flussonic e xtream', () {
    expect(
      url('catchup="flussonic"', 'http://h:80/rai1/index.m3u8?token=x'),
      'http://h:80/rai1/index-1797625800-2700.m3u8?token=x',
    );
    expect(
      url('catchup="fs"', 'http://h/rai1/mpegts'),
      'http://h/rai1/timeshift_abs-1797625800.ts',
    );
    expect(
      url('catchup="xc"', 'http://h:8080/live/u/p/123.m3u8'),
      'http://h:8080/timeshift/u/p/45/2026-12-18:20-30/123.m3u8',
    );
    expect(url('catchup="xc"', 'http://h/strano'), isNull);
  });

  test('intestazione, correzione e giorni', () {
    final e = entry('tvg-id="a"', 'http://h/live');
    expect(catchupOf(e), isNull);
    final info = catchupOf(
      e,
      header: {
        'catchup': 'default',
        'catchup-source': 'http://h/{utc}',
        'catchup-days': '2',
        'catchup-correction': '-1',
      },
    )!;
    expect(info.days, 2);
    expect(
      catchupUrl(e, info, start: start, end: end, now: now),
      'http://h/1797622200',
    );
    expect(canReplay(info, start, now: now), isTrue);
    expect(
      canReplay(info, now.add(const Duration(minutes: 1)), now: now),
      isFalse,
    );
    expect(
      canReplay(info, now.subtract(const Duration(days: 3)), now: now),
      isFalse,
    );
    expect(catchupOf(entry('catchup="boh"', 'http://h/x')), isNull);
    expect(catchupOf(entry('catchup="default"', 'http://h/x')), isNull);
  });

  test('valori predefiniti dall\'intestazione della playlist', () {
    final library = LibraryBuilder(const LibraryRules()).build([
      LoadedPlaylist(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString(
          '#EXTM3U catchup="shift" catchup-days="3"\n'
          '#EXTINF:-1,Uno\nhttp://x.example/1\n',
        ),
      ),
    ]);
    final v = library.root.allChannels.first.primary;
    expect(catchupOf(v.entry), isNull);
    final info = catchupOf(v.entry, header: v.playlistDefaults)!;
    expect(info.mode, CatchupMode.shift);
    expect(info.days, 3);
  });
}
