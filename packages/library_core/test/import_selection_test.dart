// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const sep = GroupNode.pathKeySeparator;

ImportPreview preview(List<(String, String)> entries) => ImportPreview.of(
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
        for (final (i, (group, title)) in entries.indexed)
          '#EXTINF:-1 group-title="$group",$title\nhttp://a/$i',
        '',
      ].join('\n'),
    ),
  ),
  const LibraryBuilder().build(const []),
);

/// Included titles: according to the selection and to the filter that comes out
/// of it.
Set<String> included(ImportSelection s) {
  final out = <String>{};
  final filter = s.filter();
  void visit(ImportGroup g) {
    for (final i in g.items) {
      final on = s.includes(i, g);
      expect(filter.excludes(i.key, g.pathKey), !on, reason: i.title);
      if (on) out.add(i.title);
    }
    g.groups.forEach(visit);
  }

  visit(s.preview.root);
  expect(s.selectedCount, out.length);
  return out;
}

void main() {
  final p = preview([
    ('Italia | Sport', 's1'),
    ('Italia | Sport', 's2'),
    ('Italia | News', 'n1'),
    ('Italia', 'i1'),
    ('Francia', 'f1'),
    ('', 'r1'),
  ]);

  test('only some groups, then invert and everything', () {
    final s = ImportSelection(p)..only(groups: {'italia${sep}sport'});
    expect(included(s), {'s1', 's2'});
    s.apply(PickAction.invert, groups: {''});
    expect(included(s), {'n1', 'i1', 'f1', 'r1'});
    expect(s.excludedGroups, {'italia${sep}sport'});
    s.apply(PickAction.include, groups: {''});
    expect(s.excludedGroups, isEmpty);
    expect(s.excludedVariants, isEmpty);
  });

  test('a channel of a closed group turns back on by itself', () {
    final s = ImportSelection(p)..apply(PickAction.exclude, groups: {'italia'});
    expect(s.excludedGroups, {'italia'});
    final s1 = p.allItems.firstWhere((i) => i.title == 's1');
    s.apply(PickAction.include, items: {s1.key});
    expect(included(s), {'s1', 'f1', 'r1'});
    expect(s.excludedGroups, {'italia${sep}news'});
  });

  test('exclusions of entries gone from the playlist stay', () {
    const gone = VariantKey('a', 'sparito', 0);
    final s = ImportSelection(
      p,
      SourceFilter(excludedGroups: const {'vecchio'}, excludedVariants: {gone}),
    )..apply(PickAction.invert, groups: {''});
    expect(s.excludedGroups, contains('vecchio'));
    expect(s.excludedVariants, contains(gone));
  });

  test('random actions: like an entry-by-entry model', () {
    final random = Random(7);
    for (var round = 0; round < 200; round++) {
      final p = preview([
        for (var i = 0; i < 25; i++)
          (
            [
              for (var d = random.nextInt(4); d > 0; d--)
                'g${random.nextInt(3)}',
            ].join(' | '),
            't$i',
          ),
      ]);
      final path = <VariantKey, String>{};
      void visit(ImportGroup g) {
        for (final i in g.items) {
          path[i.key] = g.pathKey;
        }
        g.groups.forEach(visit);
      }

      visit(p.root);
      final model = {for (final k in path.keys) k: true};
      final s = ImportSelection(p);
      for (var step = 0; step < 8; step++) {
        final action = PickAction.values[random.nextInt(3)];
        final groups = {
          for (final g in ['', ...p.groupKeys])
            if (random.nextInt(6) == 0) g,
        };
        final items = {
          for (final k in path.keys)
            if (random.nextInt(8) == 0) k,
        };
        s.apply(action, groups: groups, items: items);
        for (final k in path.keys) {
          final hit =
              items.contains(k) ||
              groups.any(
                (g) =>
                    g.isEmpty || path[k] == g || path[k]!.startsWith('$g$sep'),
              );
          if (hit) {
            model[k] = switch (action) {
              PickAction.include => true,
              PickAction.exclude => false,
              PickAction.invert => !model[k]!,
            };
          }
        }
        expect(included(s), {
          for (final MapEntry(:key, :value) in model.entries)
            if (value) key.title,
        });
      }
    }
  });

  test('huge list: 5000 groups and 100 thousand channels stay quick', () {
    final clock = Stopwatch()..start();
    final big = preview([
      for (var i = 0; i < 100000; i++) ('P${i % 100} | G${i % 5000}', 'c$i'),
    ]);
    final built = clock.elapsedMilliseconds;
    clock.reset();
    final s = ImportSelection(big)
      ..only(groups: {for (final k in big.groupKeys.take(2000)) k});
    expect(s.selectedCount, greaterThan(0));
    printOnFailure('anteprima $built ms, scelta ${clock.elapsedMilliseconds}');
    expect(clock.elapsedMilliseconds, lessThan(3000));
  });
}
