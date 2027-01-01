// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  final cases = jsonDecode(
    File('test/hls_limits.json').readAsStringSync(),
  ) as Map<String, Object?>;
  test('one quality only, for a player that stays on the one it gets', () {
    final base = Uri.parse('https://x.example/a/main.m3u8?k=1');
    const sizes =
        '#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360\nlow.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=854x480\nsd.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080\nhd.m3u8\n';
    final found = pickHls(sizes, base, 480)!;
    expect(
      (found.choices, '${found.only}'),
      (3, 'https://x.example/a/sd.m3u8'),
    );
    expect('${pickHls(sizes, base, 0)!.only}', endsWith('/low.m3u8'));
    // Sound listed apart: the playlist is needed, with complete addresses.
    final apart = pickHls(
      sizes.replaceFirst(
        '\n',
        '\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="it.m3u8"\n',
      ),
      base,
      480,
    )!;
    expect(apart.only, isNull);
    expect(apart.text, contains('URI="https://x.example/a/it.m3u8"'));
    expect(apart.text, contains('\nhttps://x.example/a/sd.m3u8'));
    expect(apart.text, isNot(contains('hd.m3u8')));
    expect(pickHls('#EXTM3U\n#EXTINF:4,\n1.ts\n', base, 0), isNull);
  });

  for (final MapEntry(key: name, :value) in cases.entries) {
    final one = value! as Map<String, Object?>;
    test('data saving, $name', () {
      for (final max in [0, 480, 720]) {
        final left = limitHls(one['text']! as String, max)
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && !l.startsWith('#'));
        expect(left, one['$max'], reason: 'up to $max');
      }
    });
  }
}
