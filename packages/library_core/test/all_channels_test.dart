// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

/// Entries `(group, name, tvg-id, tvg-chno)`.
ChannelLibrary _library(List<(String, String, String, int?)> items) =>
    const LibraryBuilder().build([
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
            for (final (i, (group, name, id, n)) in items.indexed)
              '#EXTINF:-1 tvg-id="$id"${n == null ? '' : ' tvg-chno="$n"'} '
                  'group-title="$group",$name\nhttp://a/$i',
            '',
          ].join('\n'),
        ),
      ),
    ]);

List<List<ChannelNode>> _all(
  ChannelLibrary lib, {
  Map<String, int> own = const {},
  bool lcn = false,
}) => allInOrder(
  lib.allChannels,
  node: (c) => c,
  numberOf: ChannelNumbers(own).of,
  numbered: lcn ? (c) => own.containsKey(c.key.value) : null,
);

List<String> _names(List<List<ChannelNode>> all) => [
  for (final c in all) c.first.name,
];

void main() {
  final lib = _library([
    ('Web', 'Solo web', '', 3),
    ('Italia', 'Canale 5', 'c5', null),
    ('Italia', 'Rai 1', 'rai1', null),
    ('HD', 'Rai 1 HD', 'rai1', null),
    ('HD', 'Rai 1 +1', 'rai1', null),
    ('HD', 'Solo web', '', null),
  ]);

  test('coi numeri della playlist; quelli dati a mano vincono', () {
    expect(_names(_all(lib)), [
      'Solo web', 'Canale 5', 'Rai 1', 'Rai 1 +1', //
    ]);
    expect(_names(_all(lib, own: {'id:rai1': 2})).first, 'Rai 1');
  });

  test('in ordine LCN un tvg-chno che non è un LCN resta in fondo', () {
    expect(_names(_all(lib, own: {'id:c5': 5, 'id:rai1': 1}, lcn: true)), [
      'Rai 1',
      'Canale 5',
      'Solo web',
      'Rai 1 +1',
    ]);
  });

  test('stesso canale in più gruppi: una volta, con tutte le varianti', () {
    final rai = JoinedChannel(
      _all(lib).firstWhere((c) => c.first.name == 'Rai 1'),
    );
    expect([for (final v in rai.variants) v.title], ['Rai 1', 'Rai 1 HD']);
    // Same tvg-id: if one drops you can switch to the other.
    expect(rai.failoverCandidates(rai.primary).single.title, 'Rai 1 HD');
    final web = JoinedChannel(_all(lib).first);
    expect(web.variants, hasLength(2));
    expect(web.failoverCandidates(web.primary), isEmpty);
  });

  test('un listone resta veloce', () {
    final big = _library([
      for (var i = 0; i < 60000; i++)
        ('G${i % 300}', 'Canale $i', 'id${i % 50000}', i.isEven ? i : null),
    ]);
    final watch = Stopwatch()..start();
    expect(_all(big).length, greaterThan(50000));
    expect(watch.elapsedMilliseconds, lessThan(3000));
  });
}
