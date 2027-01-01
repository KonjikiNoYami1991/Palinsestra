// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

import 'import_selection_test.dart' show preview;

void main() {
  final entries = [
    ('Italia | Sport', 'Calcio'),
    ('Italia | Sport', 'Sci'),
    ('Italia | News', 'Ore 20'),
    ('Musica', 'Radio'),
  ];
  List<String> shown(ImportChoice c) => [
    for (final r in c.rows) r.item?.title ?? r.path,
  ];

  test('rows: branches that open and search in the path', () {
    final c = ImportChoice(preview(entries));
    expect(shown(c), ['Italia', 'Musica']);
    c.search(' italia  sport ', channels: false);
    expect(shown(c), ['Italia › Sport']);
    c.openBranch(c.rows.single.group);
    c.search('ca', channels: true);
    expect(shown(c), ['Calcio']);
    c.search('', channels: true);
    expect(shown(c), ['Italia', 'Sport', 'Calcio', 'Sci', 'News', 'Musica']);
    c.setOpen(c.rows.first.group, false);
    expect(shown(c), ['Italia', 'Musica']);
  });

  test('choices on what is listed, and the filter that comes out', () {
    final c = ImportChoice(preview(entries), const SourceFilter.pending());
    expect(c.selection.selectedCount, 4, reason: 'pending starts from all');
    expect(c.newGroups, NewGroupPolicy.include);
    c.search('sport', channels: false);
    c.applyListed(PickAction.exclude);
    expect(c.selection.selectedCount, 2);
    c.search('', channels: false);
    expect(c.stateOf(c.rows.first), isNull);
    c.applyRange(PickAction.include, 1, 0);
    expect(c.selection.selectedCount, 4);
    c.only([c.rows.last]);
    c.newGroups = NewGroupPolicy.exclude;
    final again = ImportChoice(preview(entries), c.filter());
    expect(again.selection.selectedCount, 1);
    expect(again.newGroups, NewGroupPolicy.exclude);
    expect(again.skipsPresent, isFalse, reason: 'nothing already present');
  });
}
