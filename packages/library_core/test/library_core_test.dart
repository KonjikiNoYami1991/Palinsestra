// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

/// Compact M3U entry: `(title, group, tvg-id)`.
typedef E = (String, String?, String?);

LoadedPlaylist pl(
  String id,
  List<E> entries, {
  int priority = 0,
  bool enabled = true,
  String urlPrefix = 'http://x',
}) {
  final b = StringBuffer('#EXTM3U\n');
  var n = 0;
  for (final (title, group, tvgId) in entries) {
    b.write('#EXTINF:-1');
    if (tvgId != null) b.write(' tvg-id="$tvgId"');
    if (group != null) b.write(' group-title="$group"');
    b.write(',$title\n$urlPrefix/$id/${n++}\n');
  }
  return LoadedPlaylist(
    PlaylistSource(
      id: id,
      name: id,
      kind: SourceKind.url,
      location: 'http://$id',
      priority: priority,
      enabled: enabled,
    ),
    M3uDocument.parseString(b.toString()),
  );
}

ChannelLibrary build(List<LoadedPlaylist> p, [LibraryRules? r]) =>
    LibraryBuilder(r ?? const LibraryRules()).build(p);

List<String> names(GroupNode g) => [for (final c in g.channels) c.name];

void main() {
  group('NameNormalizer', () {
    const n = NameNormalizer();
    test('quality variants have the same key', () {
      final keys = {
        for (final s in [
          'Rai 1',
          'Rai 1 HD',
          'RAI 1 FHD',
          'Rai1',
          'Rai 1 ᴴᴰ',
          'Rai 1 (HD)',
          'Rai 1 [FHD 50fps]',
          'Rài 1 H.265',
          'Rai 1 Backup',
        ])
          n.channelKey(s),
      };
      expect(keys, {'rai 1'});
    });
    test('different channels stay distinct', () {
      final distinct = [
        'Rai 1',
        'Rai 1 +1',
        'Rai 3',
        'Rai 3 TGR Lazio',
        'IT: Rai 1',
        'Canal+',
        'Canal',
        'Rai 4',
        'Rai 4K',
      ].map(n.channelKey);
      expect(distinct.toSet().length, 9);
    });
    test('brackets with real words stay', () {
      expect(
        n.channelKey('Rai 3 (TGR Lazio)'),
        n.channelKey('Rai 3 TGR Lazio'),
      );
    });
    test('a name made only of markers does not become empty', () {
      expect(n.channelKey('HD'), 'hd');
    });
    test('hierarchical groups', () {
      expect(splitGroupPath(' Italia |  Sport / Calcio ', ['|', '/']), [
        'Italia',
        'Sport',
        'Calcio',
      ]);
      expect(splitGroupPath('||', ['|']), isEmpty);
      expect(splitGroupPath(null, ['|']), isEmpty);
    });
  });

  group('tree and order', () {
    test('hierarchical groups merged, order of first appearance', () {
      final lib = build([
        pl('a', [
          ('A1', 'Notizie', null),
          ('A2', 'italia/sport', null),
          ('A3', null, null),
          ('B1', 'Italia | Sport', null),
          ('B2', 'Cinema', null),
        ]),
      ]);
      expect(
        [for (final g in lib.root.groups) g.name],
        ['Notizie', 'italia', 'Cinema'],
      );
      final sport = lib.group(['ITALIA', 'sport'])!;
      expect(sport.name, 'sport'); // name of the first appearance (source a)
      expect(names(sport), ['A2', 'B1']);
      expect(names(lib.root), ['A3']);
      expect(
        [for (final c in lib.allChannels) c.name],
        ['A3', 'A1', 'A2', 'B1', 'B2'],
      );
    });

    test('playlist order, never alphabetical', () {
      final lib = build([
        pl('a', [('Zeta', 'G', null), ('Alfa', 'G', null), ('Mi', 'G', null)]),
      ]);
      expect(names(lib.group(['G'])!), ['Zeta', 'Alfa', 'Mi']);
    });

    test('on equal priority the order of the sources applies', () {
      final lib = build([
        pl('x', [('X', 'G', null)]),
        pl('y', [('Y', 'G', null)]),
      ]);
      expect([for (final g in lib.root.groups) g.name], ['x', 'y']);
    });

    test('disabled sources ignored', () {
      final lib = build([
        pl('a', [('A', 'G', null)]),
        pl('b', [('B', 'G', null)], enabled: false),
      ]);
      expect(names(lib.group(['G'])!), ['A']);
    });
  });

  group('separate playlists', () {
    test('by default every source has its own groups, no union', () {
      final lib = build([
        pl('b', [('Rai 1', 'Italia', 'rai1')], priority: 1),
        pl('a', [('Rai 1', 'Italia', 'rai1'), ('Senza', null, null)]),
      ]);
      expect([for (final g in lib.root.groups) g.name], ['a', 'b']);
      expect(lib.root.groups.first.unit, 'a');
      expect(names(lib.group(['a', 'italia'])!), ['Rai 1']);
      expect(names(lib.group(['b', 'Italia'])!), ['Rai 1']);
      expect(names(lib.group(['a'])!), ['Senza']);
      expect(lib.findAll(ChannelKey.tvgId('rai1')), hasLength(2));
      expect(
        lib.group(['b', 'Italia'])!.pathKey,
        '@b${GroupNode.pathKeySeparator}italia',
      );
    });

    test('targets for the VPN: the same with one or more playlists', () {
      const entries = [
        ('RSI LA 1', 'Svizzera|Ticino', 'rsi1.ch'),
        ('SRF 1', 'Svizzera', null),
        ('Senza gruppo', null, null),
      ];
      final one = build([pl('a', entries)]);
      final two = build([
        pl('a', entries),
        pl('b', [('Rai 1', 'Italia', null)]),
      ]);
      List<List<String>> routes(ChannelLibrary l) => [
        for (final c in l.allChannels)
          if (c.primary.source.id == 'a') c.primary.route,
      ];
      expect(routes(one), routes(two));
      final rsi = one.allChannels.firstWhere((c) => c.name == 'RSI LA 1');
      final ticino = one.root.groups
          .firstWhere((g) => g.name == 'Svizzera')
          .groups
          .single;
      expect(rsi.primary.route, [
        'c:id:rsi1.ch',
        RouteTarget.group(ticino),
        'g:a/svizzera',
        's:a',
      ]);
      expect(RouteTarget.routeOf(ticino), rsi.primary.route.skip(1));
      final lone = one.allChannels.firstWhere((c) => c.name == 'Senza gruppo');
      expect(lone.primary.route, hasLength(2));
      final unit = two.root.groups.firstWhere((g) => g.unit == 'a');
      expect(RouteTarget.group(unit), 's:a');
      expect(RouteTarget.group(unit.groups.first), 'g:a/svizzera');
    });

    test('a single playlist: no extra level', () {
      final lib = build([
        pl('a', [('A', 'G', null)]),
        pl('b', [('B', 'G', null)], enabled: false),
      ]);
      expect([for (final g in lib.root.groups) g.name], ['G']);
    });

    test('the order saved with a single playlist also applies later', () {
      final order = [ChannelKey.name('b', 'a'), ChannelKey.name('a', 'a')];
      final lib = build([
        pl('a', [('A', 'G', null), ('B', 'G', null)]),
        pl('z', [('Z', 'G', null)]),
      ], LibraryRules(customOrders: {'g': order}));
      expect(names(lib.group(['a', 'G'])!), ['B', 'A']);
    });
  });

  group('many groups and many channels', () {
    test('hidden groups cost the same however many they are', () {
      final filter = SourceFilter(
        excludedGroups: {
          for (var i = 0; i < 3000; i++) 'hidden group $i',
          'italy${GroupNode.pathKeySeparator}sport',
        },
      );
      const sub = GroupNode.pathKeySeparator;
      expect(filter.excludesGroup('italy'), isFalse);
      expect(filter.excludesGroup('italy${sub}sport'), isTrue);
      expect(filter.excludesGroup('italy${sub}sport${sub}ski'), isTrue);
      expect(filter.excludesGroup('italy${sub}sports'), isFalse);
      expect(filter.excludesGroup('hidden group 7${sub}x'), isTrue);
      expect(filter.excludesGroup(''), isFalse);
      final w = Stopwatch()..start();
      for (var i = 0; i < 100000; i++) {
        filter.excludesGroup('visible$sub${i % 50}');
      }
      expect(w.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('a saved order gives the same result, without long waits', () {
      ChannelNode node(int i) => build([
        pl('a', [('C$i', 'G', null)]),
      ]).allChannels.single;
      final all = [for (var i = 0; i < 40; i++) node(i)];
      // The rule as it is described: channel after channel.
      List<ChannelNode> plain(List<ChannelNode> nodes, List<ChannelKey> saved) {
        final out = [for (final k in saved) ...nodes.where((n) => n.key == k)];
        final placed = {...out};
        var head = 0;
        for (var i = 0; i < nodes.length; i++) {
          if (placed.contains(nodes[i])) continue;
          i == 0
              ? out.insert(head++, nodes[i])
              : out.insert(out.indexOf(nodes[i - 1]) + 1, nodes[i]);
        }
        return out;
      }

      final random = Random(7);
      for (var round = 0; round < 300; round++) {
        final nodes = [
          for (final n in all)
            if (random.nextBool()) n,
        ];
        final saved = [
          for (final n in [...all]..shuffle(random))
            if (random.nextInt(3) > 0) n.key,
        ];
        expect(
          applyCustomOrder(nodes, saved).map((n) => n.name),
          plain(nodes, saved).map((n) => n.name),
        );
      }
    });
  });

  group('variants', () {
    test('same normalised name → one node, variants in order', () {
      final lib = build([
        pl('a', [
          ('Rai 1 HD', 'G', null),
          ('Canale 5', 'G', null),
          ('RAI 1', 'G', null),
          ('Rai 1 FHD', 'G', null),
        ]),
      ]);
      final g = lib.group(['G'])!;
      expect(g.channels.length, 2);
      final rai = g.channels.first;
      expect(
        [for (final v in rai.variants) v.title],
        ['Rai 1 HD', 'RAI 1', 'Rai 1 FHD'],
      );
      expect(rai.isFlat, isFalse);
      expect(g.channels.last.isFlat, isTrue);
      expect(rai.variants[1].source.id, 'a'); // origin traced
    });

    test('same tvg-id joins different names too', () {
      final lib = build([
        pl('a', [('Rai 1', 'G', 'Rai1.it'), ('RaiUno', 'G', 'rai1.it')]),
      ]);
      expect(lib.allChannels.single.variants.length, 2);
      expect(lib.allChannels.single.key, ChannelKey.tvgId('Rai1.it'));
    });

    test('same tvg-id on different channels: they stay separate', () {
      final lib = build([
        pl('a', [
          ('Sports 1', 'G', 'sports.ae'),
          ('Sports 2', 'G', 'sports.ae'),
          ('Sports 2 HD', 'G', 'sports.ae'),
          ('НТВ', 'G', null),
          ('СТС', 'G', null),
        ]),
      ]);
      expect(
        [for (final c in lib.allChannels) c.variants.length],
        [1, 2, 1, 1],
      );
      expect({for (final c in lib.allChannels) c.key}.length, 4);
    });

    test('blocked by country: clean name and last', () {
      final lib = build([
        pl('a', [('Rai 1 Ⓖ', 'G', 'rai1.it'), ('Rai 1', 'G', 'rai1.it')]),
      ]);
      final c = lib.allChannels.single;
      expect((c.name, c.geoBlocked), ('Rai 1', false));
      expect(c.variants.last.label, 'Rai 1 · bloccato per Paese');
    });

    // The LG TV app checks the same cases.
    test('equal and different names (names.json)', () {
      const norm = NameNormalizer();
      final cases = jsonDecode(
        File('test/names.json').readAsStringSync(),
      ) as Map<String, Object?>;
      for (final m in (cases.remove('marks')! as List).cast<List<Object?>>()) {
        final [name, clean, geo] = m;
        expect(NameMarks.clean(name! as String), clean);
        expect(NameMarks.geoBlocked(name as String), geo, reason: name);
      }
      for (final MapEntry(:key, :value) in cases.entries) {
        for (final pair in (value! as List).cast<List<Object?>>()) {
          final [a, b] = pair.cast<String>();
          expect(
            norm.channelKey(a) == norm.channelKey(b),
            key == 'same',
            reason: '$a / $b',
          );
          expect(
            norm.identityKey(a) == norm.identityKey(b),
            key != 'different',
            reason: '$a / $b',
          );
        }
      }
    });

    test('same name but different tvg-ids → different channels', () {
      final lib = build([
        pl('a', [
          ('Rai 3', 'G', 'Rai3.it'),
          ('Rai 3 HD', 'G', null),
          ('Rai 3', 'G', 'Rai3TGRLazio.it'),
        ]),
      ]);
      final ch = lib.allChannels.toList();
      expect(ch.length, 2);
      expect(ch.first.variants.length, 2);
      expect(ch.last.key, ChannelKey.tvgId('rai3tgrlazio.it'));
    });

    test('the same channel in different playlists', () {
      ChannelVariant one(String title, String? id, [String? group]) => build([
        pl('a', [(title, group, id)]),
      ]).allChannels.single.primary;
      bool same(ChannelVariant a, ChannelVariant b) {
        expect(sameChannel(a, b), sameChannel(b, a));
        return sameChannel(a, b);
      }

      final rai = one('Rai 1', 'Rai1.it');
      expect(same(rai, one('RAI 1 HD Ⓖ', 'rai 1')), isTrue);
      expect(same(rai, one('IT: Rai Uno', 'Rai1.HD.it@SD')), isTrue);
      expect(same(rai, one('Rai 1', null, 'DTT')), isTrue);
      expect(
        same(one('Canale 5', 'Canale.5.it'), one('Canale 5', 'canale5')),
        isTrue,
      );
      // The id alone, or the name alone with another id, are not enough.
      expect(same(rai, one('Rai 2', 'Rai1.it')), isFalse);
      expect(same(rai, one('Rai 1 +1', 'Rai1.it')), isFalse);
      expect(
        same(one('Rai 3', 'Rai3.it'), one('Rai 3', 'Rai3TGRLazio.it')),
        isFalse,
      );
      expect(same(one('Rai 3', null), one('Rai 3 TGR Lazio', null)), isFalse);
      expect(
        same(
          one('SuperTennis', 'supertennis.it'),
          one('Super Tennis', 'super tennis'),
        ),
        isTrue,
      );
      expect(
        same(one('Super!', 'super'), one('Super Tv', 'super tv')),
        isFalse,
      );
      expect(
        same(one('Italia 2', 'italia.2.it'), one('Italia 2 Tv', 'italia 2 tv')),
        isFalse,
      );
      // The same name in two countries.
      final tv8 = one('Tv8', 'tv8');
      bool italian(ChannelVariant v) =>
          sameChannel(tv8, v, homeOf: (_) => 'it');
      expect(italian(one('TV8 HD', 'tv8.mn')), isFalse);
      expect(italian(one('TV8', 'TV8.HD.it')), isTrue);
      expect(
        same(one('Tv2000', 'tv2000.it'), one('TV 2000', 'TV2000.va')),
        isTrue,
      );
      expect(same(one('La 1', 'La1.es'), one('La 1', 'La1.ch')), isFalse);
      expect(
        same(one('La 1', null, 'Spagna'), one('La 1', null, 'Svizzera')),
        isFalse,
      );
    });

    test('+1 and regional ones do not end up in the same node', () {
      final lib = build([
        pl('a', [
          ('Rai 1', 'G', null),
          ('Rai 1 +1', 'G', null),
          ('Rai 3', 'G', null),
          ('Rai 3 TGR Lazio', 'G', null),
        ]),
      ]);
      expect(lib.allChannels.every((c) => c.isFlat), isTrue);
    });

    test('the same channel in different groups stays in each', () {
      final lib = build([
        pl('a', [('Rai 1', 'Italia', null), ('Rai 1 HD', 'Generalisti', null)]),
      ]);
      final keys = [for (final c in lib.allChannels) c.key];
      expect(keys.length, 2);
      expect(keys.toSet().length, 1);
      expect(lib.findAll(keys.first).length, 2);
    });
  });

  group('safe failover', () {
    test('without a tvg-id no failover, even if the name matches', () {
      final lib = build([
        pl('a', [('Rai 1', 'G', null), ('Rai 1 HD', 'G', null)]),
      ]);
      final node = lib.allChannels.single;
      expect(node.failoverCandidates(node.primary), isEmpty);
    });

    test('same tvg-id: failover in the order of the variants', () {
      final lib = build([
        pl('a', [
          ('Rai 1', 'G', 'rai1.it'),
          ('Rai 1 HD', 'G', null),
          ('Rai 1 FHD', 'G', 'rai1.it'),
          ('Rai 1', 'G', 'rai1.it'),
        ]),
      ]);
      final node = lib.allChannels.single;
      expect(node.variants.length, 4);
      expect(
        [for (final v in node.failoverCandidates(node.primary)) v.key],
        [const VariantKey('a', 'Rai 1 FHD'), const VariantKey('a', 'Rai 1', 1)],
      );
      // The variant without a tvg-id has nobody to fall back on.
      expect(node.failoverCandidates(node.variants[1]), isEmpty);
    });

    test('user confirmation enables failover; exclusion removes it', () {
      const a = VariantKey('a', 'Rai 1');
      const b = VariantKey('a', 'Rai 1 HD');
      const c = VariantKey('a', 'Rai 1 FHD');
      final lib = build(
        [
          pl('a', [
            ('Rai 1', 'G', null),
            ('Rai 1 HD', 'G', null),
            ('Rai 1 FHD', 'G', null),
          ]),
        ],
        LibraryRules(
          confirmedLinks: [
            {a, b, c},
          ],
          excludedFromFailover: {b},
        ),
      );
      final node = lib.allChannels.single;
      expect(
        [for (final v in node.failoverCandidates(node.primary)) v.key],
        [c],
      );
    });

    test('user confirmation joins different names in the same node', () {
      const a = VariantKey('a', 'Rai 1');
      const b = VariantKey('a', 'Rete Uno');
      final lib = build(
        [
          pl('a', [('Rai 1', 'G', null), ('Rete Uno', 'G', null)]),
        ],
        LibraryRules(
          confirmedLinks: [
            {a, b},
          ],
        ),
      );
      final node = lib.allChannels.single;
      expect(node.failoverCandidates(node.primary).single.key, b);
    });
  });

  group('user rules', () {
    test('preferred variant first', () {
      final key = ChannelKey.name('rai 1', 'a');
      final lib = build(
        [
          pl('a', [('Rai 1', 'G', null), ('Rai 1 FHD', 'G', null)]),
        ],
        LibraryRules(
          preferredVariants: {key: const VariantKey('a', 'Rai 1 FHD')},
        ),
      );
      expect(lib.allChannels.single.primary.title, 'Rai 1 FHD');
    });

    test('manual "separate" for false positives', () {
      const sep = VariantKey('a', 'Rai 1 HD');
      final lib = build([
        pl('a', [('Rai 1', 'G', 'rai1.it'), ('Rai 1 HD', 'G', 'rai1.it')]),
      ], LibraryRules(splitVariants: {sep}));
      final ch = lib.allChannels.toList();
      expect(ch.length, 2);
      expect(ch.last.key, ChannelKey.variant(sep));
    });
  });

  group('stable keys', () {
    test('keys do not depend on the URLs (tokens that change)', () {
      List<String> keys(String prefix) => [
        for (final c in build([
          pl('a', [
            ('Rai 1', 'G', null),
            ('Rai 1', 'G', null),
          ], urlPrefix: prefix),
        ]).allChannels)
          for (final v in c.variants) '${c.key} ${v.key}',
      ];
      expect(keys('http://x?token=1'), keys('http://y?token=2'));
      expect(keys('http://x').toSet().length, 2); // equal titles: ordinal
    });
  });
}
