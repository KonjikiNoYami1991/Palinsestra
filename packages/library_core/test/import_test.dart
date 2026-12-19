// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

/// Voce: `(titolo, gruppo, tvg-id, url)`.
typedef U = (String, String?, String?, String);

LoadedPlaylist src(String id, List<U> entries, {int priority = 0}) {
  final b = StringBuffer('#EXTM3U\n');
  for (final (title, group, tvgId, url) in entries) {
    b.write('#EXTINF:-1');
    if (tvgId != null) b.write(' tvg-id="$tvgId"');
    if (group != null) b.write(' group-title="$group"');
    b.write(',$title\n$url\n');
  }
  return LoadedPlaylist(
    PlaylistSource(
      id: id,
      name: id,
      kind: SourceKind.url,
      location: 'http://$id',
      priority: priority,
    ),
    M3uDocument.parseString(b.toString()),
  );
}

List<String> titles(ChannelLibrary l) => [
  for (final c in l.allChannels)
    for (final v in c.variants) v.title,
];

const sep = GroupNode.pathKeySeparator;

void main() {
  group('importazione parziale', () {
    final a = src('a', [
      ('Rai 1', 'Italia | Generalisti', 'rai1', 'http://a/1'),
      ('Rai Sport', 'Italia | Sport', null, 'http://a/2'),
      ('Film 1', 'Cinema', null, 'http://a/3'),
      ('Senza gruppo', null, null, 'http://a/4'),
    ]);

    test('gruppi esclusi (con i sottogruppi) e voci escluse', () {
      final lib = LibraryBuilder(
        LibraryRules(
          sourceFilters: {
            'a': SourceFilter(
              excludedGroups: const {'italia'},
              excludedVariants: {const VariantKey('a', 'Film 1')},
            ),
          },
        ),
      ).build([a]);
      expect(titles(lib), ['Senza gruppo']);
      expect(lib.root.groups.map((g) => g.name), isEmpty);
    });

    test('in attesa della scelta non entra nulla', () {
      final lib = LibraryBuilder(
        const LibraryRules(sourceFilters: {'a': SourceFilter.pending()}),
      ).build([a]);
      expect(lib.allChannels, isEmpty);
      final store = LibraryStore.inMemory();
      addTearDown(store.close);
      store.setSourceFilter('a', const SourceFilter.pending());
      expect(store.sourceFilter('a').isPending, isTrue);
    });

    test('il filtro di una sorgente non tocca le altre', () {
      final b = src('b', [('Film 1', 'Cinema', null, 'http://b/1')]);
      final lib = LibraryBuilder(
        const LibraryRules(
          sourceFilters: {
            'a': SourceFilter(excludedGroups: {'cinema'}),
          },
        ),
      ).build([a, b]);
      expect(lib.group(['a', 'Cinema']), isNull);
      expect(lib.group(['b', 'Cinema'])!.channels.single.name, 'Film 1');
      expect(lib.group(['B', 'cinema']), isNotNull);
    });

    test('gruppi nuovi: inclusi o esclusi secondo la scelta', () {
      final preview = ImportPreview.of(
        a,
        ChannelLibrary(GroupNode('', '', const [], '')),
      );
      final keep = preview.filter(newGroups: NewGroupPolicy.exclude);
      expect(keep.knownGroups, {
        'italia',
        'italia${sep}generalisti',
        'italia${sep}sport',
        'cinema',
      });
      final updated = src('a', [
        ...[
          for (final e in a.document.entries)
            (e.title, e.group, e.tvgId, e.url),
        ],
        ('Nuovo', 'Novità', null, 'http://a/5'),
        ('Rai 2', 'Italia | Generalisti', null, 'http://a/6'),
      ]);
      final lib = LibraryBuilder(LibraryRules(sourceFilters: {'a': keep}))
          .build([updated]);
      expect(titles(lib), isNot(contains('Nuovo')));
      expect(titles(lib), contains('Rai 2'));
      final all = LibraryBuilder(
        LibraryRules(
          sourceFilters: {
            'a': keep.copyWith(newGroups: NewGroupPolicy.include),
          },
        ),
      ).build([updated]);
      expect(titles(all), contains('Nuovo'));
    });
  });

  group('anteprima d\'importazione', () {
    final current = LibraryBuilder().build([
      src('a', [
        ('Rai 1', 'Italia', 'rai1', 'http://a/1'),
        ('Canale 5', 'Italia', null, 'http://a/2'),
        ('TGR Lazio', 'Regionali', 'tgr.lazio', 'http://a/3'),
        ('Film', 'Cinema', null, 'http://cdn/film'),
      ]),
    ]);

    test('nuove, già presenti e simili', () {
      final p = ImportPreview.of(
        src('b', [
          ('RAI 1 HD', 'TV', 'Rai1', 'http://b/1'), // stesso tvg-id
          ('Film HD', 'Altro', null, 'HTTP://CDN/film'), // stesso indirizzo
          ('Canale 5 FHD', 'TV', null, 'http://b/2'), // solo nome
          ('TGR Lazio', 'TV', 'tgr.toscana', 'http://b/3'), // id diverso
          ('Italia 1', 'TV', null, 'http://b/4'),
        ]),
        current,
      );
      final status = {for (final i in p.allItems) i.title: i.status};
      expect(status, {
        'RAI 1 HD': ImportStatus.present,
        'Film HD': ImportStatus.present,
        'Canale 5 FHD': ImportStatus.similar,
        'TGR Lazio': ImportStatus.fresh,
        'Italia 1': ImportStatus.fresh,
      });
      expect(p.presentKeys, {
        const VariantKey('b', 'RAI 1 HD'),
        const VariantKey('b', 'Film HD'),
      });
      expect(p.root.groups.map((g) => g.name), ['TV', 'Altro']);
      expect(p.root.groups.first.count(ImportStatus.fresh), 2);
    });

    test('rivedere una sorgente già importata non la confronta con sé', () {
      final p = ImportPreview.of(
        src('a', [('Rai 1', 'Italia', 'rai1', 'http://a/1')]),
        current,
      );
      expect(p.allItems.single.status, ImportStatus.fresh);
    });
  });

  group('doppioni', () {
    test('stesso indirizzo, stesso tvg-id in gruppi diversi, nomi simili', () {
      final lib = LibraryBuilder().build([
        src('a', [
          ('Rai 1', 'Italia', 'rai1', 'http://a/1'),
          ('Rai 1 HD', 'Italia', 'rai1', 'http://a/1hd'), // variante, no
          ('Film', 'Cinema', null, 'http://cdn/film'),
          ('Canale 5', 'Italia', null, 'http://a/5'),
          ('TGR', 'Regionali', 'tgr.lazio', 'http://a/7'),
        ]),
        src('b', [
          ('Rai 1', 'TV', 'rai1', 'http://b/1'),
          ('Film HD', 'Film', null, 'http://cdn/film#x'),
          ('Canale 5 HD', 'TV', null, 'http://b/5'),
          ('TGR', 'TV', 'tgr.toscana', 'http://b/7'), // canali diversi
        ], priority: 1),
      ]);
      final sets = findDuplicates(lib);
      String describe(DuplicateSet s) =>
          '${s.reason.name}: ${[for (final m in s.members) '${m.key.sourceId}/${m.variant.title}'].join(', ')}';
      expect(sets.map(describe), [
        'sameUrl: a/Film, b/Film HD',
        'sameTvgId: a/Rai 1, a/Rai 1 HD, b/Rai 1',
        'similarName: a/Canale 5, b/Canale 5 HD',
      ]);
      expect(sets[1].reason.isCertain, isTrue);
      expect(sets[2].reason.isCertain, isFalse);
      expect(sets.first.keep.key.sourceId, 'a');
      expect(sets[1].extras.map((m) => m.key), [
        const VariantKey('b', 'Rai 1'),
      ]);

      final dismissed = findDuplicates(lib, dismissed: {sets.last.id});
      expect(dismissed, hasLength(2));
    });
  });

  group('confronto e liste sorelle', () {
    final a = src('a', [
      ('Uno', 'G', null, 'http://x/1'),
      ('Due', 'G', 'due', 'http://x/2'),
      ('Tre', 'G', null, 'http://x/3'),
      ('Quattro', 'G', null, 'http://x/4'),
    ]);
    final b = src('b', [
      ('Uno HD', 'G', null, 'HTTP://X/1'),
      ('Due', 'G', 'DUE', 'http://altro/2'),
      ('Tre', 'G', null, 'http://x/3'),
      ('Quattro', 'G', null, 'http://x/4'),
      ('Cinque', 'G', null, 'http://x/5'),
    ]);
    final c = src('c', [('Tre', 'G', null, 'http://y/3')]);

    test('in comune per indirizzo o tvg-id, mai per nome', () {
      final cmp = PlaylistComparison.of(a, b);
      expect(cmp.common.map((p) => p.$1.title), [
        'Uno',
        'Due',
        'Tre',
        'Quattro',
      ]);
      expect(cmp.onlyA, isEmpty);
      expect(cmp.onlyB.map((e) => e.title), ['Cinque']);
      expect(cmp.overlap, 1);
      expect(cmp.similarity, closeTo(0.8, 1e-9));
      expect(PlaylistComparison.of(a, c).common, isEmpty);
    });

    test('sorelle: la lista quasi uguale sì, quella diversa no', () {
      final s = findSisters(b, [a, b, c]);
      expect(s.map((x) => x.b.id), ['a']);
    });
  });

  group('archivio', () {
    test('filtri, voci nascoste e doppioni tenuti', () {
      final store = LibraryStore.inMemory();
      addTearDown(store.close);
      final f = SourceFilter(
        excludedGroups: const {'cinema'},
        excludedVariants: {const VariantKey('a', 'X', 1)},
        knownGroups: const {'cinema', 'italia'},
        newGroups: NewGroupPolicy.exclude,
      );
      store.setSourceFilter('a', f);
      expect(store.sourceFilter('a'), f);
      expect(store.sourceFilter('b'), SourceFilter.none);

      store.setHidden([const VariantKey('b', 'Y')], true);
      expect(store.loadRules().sourceFilters['b']!.excludedVariants, {
        const VariantKey('b', 'Y'),
      });
      store.setHidden([const VariantKey('b', 'Y')], false);
      expect(store.sourceFilter('b').isEmpty, isTrue);

      store.setDuplicateDismissed('d1', true);
      expect(store.dismissedDuplicates, {'d1'});
      store.setDuplicateDismissed('d1', false);
      expect(store.dismissedDuplicates, isEmpty);

      store.removeSource('a');
      expect(store.sourceFilter('a'), SourceFilter.none);
    });
  });
}
