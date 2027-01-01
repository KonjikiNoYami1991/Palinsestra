// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

void main() {
  final cases = jsonDecode(
    File('test/declared_heights.json').readAsStringSync(),
  ) as Map<String, Object?>;

  test('height promised by the name', () {
    for (final MapEntry(:key, :value)
        in (cases['heights']! as Map<String, Object?>).entries) {
      expect(declaredHeight(key), value, reason: key);
    }
  });

  test('data saving: the lightest version of the same channel', () {
    for (final one
        in (cases['choices']! as List).cast<Map<String, Object?>>()) {
      final names = (one['names']! as List).cast<String>();
      final unsafe = one['unsafe'] as List? ?? const [];
      final library = const LibraryBuilder().build([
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
              for (final (i, name) in names.indexed)
                '#EXTINF:-1 group-title="$i",$name\nhttp://a/$i',
              '',
            ].join('\n'),
          ),
        ),
      ]);
      final variants = [
        for (final c in library.root.allChannels)
          c.primary
            ..failoverClass =
                unsafe.contains(
                  int.parse(c.primary.entry.streamUrl.split('/').last),
                )
                ? 9
                : 1,
      ];
      final node = ChannelNode(library.root.allChannels.first.key, variants);
      for (final max in [0, 480, 720]) {
        expect(
          variants.indexOf(node.lightest(max)),
          one['$max'],
          reason: '$names up to $max',
        );
        // A version put first by hand is not replaced.
        final byHand = ChannelNode(node.key, variants, chosen: true);
        expect(byHand.lightest(max), variants.first);
      }
    }
  });
}
