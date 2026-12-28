// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

/// Voce M3U compatta: `(titolo, gruppo, tvg-id)`.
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
    test('varianti di qualità hanno la stessa chiave', () {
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
    test('canali diversi restano distinti', () {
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
    test('parentesi con parole vere restano', () {
      expect(
        n.channelKey('Rai 3 (TGR Lazio)'),
        n.channelKey('Rai 3 TGR Lazio'),
      );
    });
    test('un nome fatto solo di marcatori non diventa vuoto', () {
      expect(n.channelKey('HD'), 'hd');
    });
    test('gruppi gerarchici', () {
      expect(splitGroupPath(' Italia |  Sport / Calcio ', ['|', '/']), [
        'Italia',
        'Sport',
        'Calcio',
      ]);
      expect(splitGroupPath('||', ['|']), isEmpty);
      expect(splitGroupPath(null, ['|']), isEmpty);
    });
  });

  group('albero e ordine', () {
    test('gruppi gerarchici uniti, ordine di prima apparizione', () {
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
      expect(sport.name, 'sport'); // nome della prima apparizione (sorgente a)
      expect(names(sport), ['A2', 'B1']);
      expect(names(lib.root), ['A3']);
      expect(
        [for (final c in lib.allChannels) c.name],
        ['A3', 'A1', 'A2', 'B1', 'B2'],
      );
    });

    test('ordine della playlist mai alfabetico', () {
      final lib = build([
        pl('a', [('Zeta', 'G', null), ('Alfa', 'G', null), ('Mi', 'G', null)]),
      ]);
      expect(names(lib.group(['G'])!), ['Zeta', 'Alfa', 'Mi']);
    });

    test('a parità di priorità vale l\'ordine delle sorgenti', () {
      final lib = build([
        pl('x', [('X', 'G', null)]),
        pl('y', [('Y', 'G', null)]),
      ]);
      expect([for (final g in lib.root.groups) g.name], ['x', 'y']);
    });

    test('sorgenti disabilitate ignorate', () {
      final lib = build([
        pl('a', [('A', 'G', null)]),
        pl('b', [('B', 'G', null)], enabled: false),
      ]);
      expect(names(lib.group(['G'])!), ['A']);
    });
  });

  group('playlist separate', () {
    test('di default ogni sorgente ha i suoi gruppi, niente unione', () {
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

    test('bersagli per la VPN: uguali con una o più playlist', () {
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

    test('una sola playlist: nessun livello in più', () {
      final lib = build([
        pl('a', [('A', 'G', null)]),
        pl('b', [('B', 'G', null)], enabled: false),
      ]);
      expect([for (final g in lib.root.groups) g.name], ['G']);
    });

    test('l\'ordine salvato con una sola playlist vale anche dopo', () {
      final order = [ChannelKey.name('b', 'a'), ChannelKey.name('a', 'a')];
      final lib = build([
        pl('a', [('A', 'G', null), ('B', 'G', null)]),
        pl('z', [('Z', 'G', null)]),
      ], LibraryRules(customOrders: {'g': order}));
      expect(names(lib.group(['a', 'G'])!), ['B', 'A']);
    });
  });

  group('varianti', () {
    test('stesso nome normalizzato → un nodo, varianti in ordine', () {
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
      expect(rai.variants[1].source.id, 'a'); // origine tracciata
    });

    test('stesso tvg-id unisce anche nomi diversi', () {
      final lib = build([
        pl('a', [('Rai 1', 'G', 'Rai1.it'), ('RaiUno', 'G', 'rai1.it')]),
      ]);
      expect(lib.allChannels.single.variants.length, 2);
      expect(lib.allChannels.single.key, ChannelKey.tvgId('Rai1.it'));
    });

    test('stesso tvg-id su canali diversi: restano separati', () {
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

    test('bloccati per Paese: nome pulito e per ultimi', () {
      final lib = build([
        pl('a', [('Rai 1 Ⓖ', 'G', 'rai1.it'), ('Rai 1', 'G', 'rai1.it')]),
      ]);
      final c = lib.allChannels.single;
      expect((c.name, c.geoBlocked), ('Rai 1', false));
      expect(c.variants.last.label, 'Rai 1 · bloccato per Paese');
    });

    // Gli stessi casi li controlla l'app per TV LG.
    test('nomi uguali e diversi (names.json)', () {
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

    test('stesso nome ma tvg-id diversi → canali diversi', () {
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

    test('+1 e regionali non finiscono nello stesso nodo', () {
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

    test('lo stesso canale in gruppi diversi resta in ognuno', () {
      final lib = build([
        pl('a', [('Rai 1', 'Italia', null), ('Rai 1 HD', 'Generalisti', null)]),
      ]);
      final keys = [for (final c in lib.allChannels) c.key];
      expect(keys.length, 2);
      expect(keys.toSet().length, 1);
      expect(lib.findAll(keys.first).length, 2);
    });
  });

  group('failover sicuro', () {
    test('senza tvg-id niente failover, anche se il nome coincide', () {
      final lib = build([
        pl('a', [('Rai 1', 'G', null), ('Rai 1 HD', 'G', null)]),
      ]);
      final node = lib.allChannels.single;
      expect(node.failoverCandidates(node.primary), isEmpty);
    });

    test('stesso tvg-id: failover nell\'ordine delle varianti', () {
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
      // La variante senza tvg-id non ha nessuno su cui ripiegare.
      expect(node.failoverCandidates(node.variants[1]), isEmpty);
    });

    test('conferma utente abilita il failover; esclusione lo toglie', () {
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

    test('conferma utente unisce nomi diversi nello stesso nodo', () {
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

  group('regole utente', () {
    test('variante preferita in testa', () {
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

    test('"separa" manuale per i falsi positivi', () {
      const sep = VariantKey('a', 'Rai 1 HD');
      final lib = build([
        pl('a', [('Rai 1', 'G', 'rai1.it'), ('Rai 1 HD', 'G', 'rai1.it')]),
      ], LibraryRules(splitVariants: {sep}));
      final ch = lib.allChannels.toList();
      expect(ch.length, 2);
      expect(ch.last.key, ChannelKey.variant(sep));
    });
  });

  group('chiavi stabili', () {
    test('le chiavi non dipendono dagli URL (token che cambiano)', () {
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
      expect(keys('http://x').toSet().length, 2); // titoli uguali: ordinale
    });
  });
}
