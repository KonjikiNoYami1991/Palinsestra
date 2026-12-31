// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Measures reading, field access and rewriting of a very large synthetic
// playlist. Usage: `dart run benchmark/parse_benchmark.dart [channels]`
// (default 200 000). It is not part of the tests: it serves to compare changes
// to the parser.

import 'dart:convert';

import 'package:m3u_core/m3u_core.dart';

void main(List<String> args) {
  final count = args.isEmpty ? 200000 : int.parse(args.first);
  final b = StringBuffer('#EXTM3U x-tvg-url="http://e.example/g.xml"\n');
  for (var i = 0; i < count; i++) {
    b.write(
      '#EXTINF:-1 tvg-id="c$i.it" tvg-name="Canale $i" '
      'tvg-logo="http://l.example/$i.png" group-title="Gruppo ${i % 300}"'
      ',Canale $i HD\n',
    );
    if (i % 10 == 0) b.write('#EXTVLCOPT:http-user-agent=Prova\n');
    b.write('http://s.example/live/$i.ts\n');
  }
  final bytes = utf8.encode(b.toString());
  print('$count channels, ${(bytes.length / 1e6).toStringAsFixed(1)} MB');
  for (var round = 1; round <= 3; round++) {
    final sw = Stopwatch()..start();
    final doc = M3uDocument.parse(bytes);
    final parsed = sw.elapsedMilliseconds;
    final entries = doc.entries;
    var withGroup = 0;
    for (final e in entries) {
      if (e.group != null && e.tvgId != null && e.title.isNotEmpty) {
        withGroup++;
      }
    }
    final read = sw.elapsedMilliseconds;
    final same = doc.toBytes().length == bytes.length;
    print(
      'round $round: read ${parsed}ms, fields ${read - parsed}ms, '
      'write ${sw.elapsedMilliseconds - read}ms '
      '(entries ${entries.length}, with group $withGroup, identical: $same)',
    );
  }
}
