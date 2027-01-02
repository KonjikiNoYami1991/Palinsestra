// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const a1 =
    '#EXTM3U\n'
    '#EXTINF:-1 tvg-id="uno" group-title="News",Uno\nhttp://a/1\n'
    '#EXTINF:-1 group-title="News",Due\nhttp://a/2\n'
    '#EXTINF:-1 group-title="Sport",Tre\nhttp://a/3\n';

DerivedState child() {
  final s = DerivedState.empty('c', [const ParentLink('a')]);
  syncDerived(s, {'a': M3uDocument.parseString(a1)});
  return s;
}

List<String> titles(DerivedState s) => [
  for (final e in s.document.entries) e.title,
];

void main() {
  test('rows: fields, origin, case-insensitive search', () {
    final rows = editorRows(child());
    expect(rows.map((r) => r.title), ['Uno', 'Due', 'Tre']);
    expect(rows.first.fields['attr:tvg-id'], 'uno');
    expect(rows.first.parentId, 'a');
    expect(rows.where((r) => r.matches('SPORT')).single.title, 'Tre');
    expect(rows.where((r) => r.matches('a/2')).single.title, 'Due');
  });

  test('edit, add, duplicate, delete, move', () {
    final s = child()
      ..editEntry(0, {'title': 'Uno HD', 'attr:tvg-logo': 'http://l/1.png'});
    expect(s.document.entries.first.tvgLogo, 'http://l/1.png');
    expect(() => s.editEntry(0, {'url': ' '}), throwsArgumentError);
    final i = s.addNewEntry(title: 'Mio', url: 'http://m/1', group: 'Miei');
    expect(i, 3);
    expect(s.origins[3], isNull);
    expect(s.document.entries[3].group, 'Miei');
    final d = s.duplicateEntry(1);
    expect(titles(s), ['Uno HD', 'Due', 'Due', 'Tre', 'Mio']);
    expect(s.origins[d], isNull);
    s
      ..moveEntryTo(4, 0)
      ..removeEntries({2, 3});
    expect(titles(s), ['Mio', 'Uno HD', 'Tre']);
    expect([for (final o in s.origins) o?.parentId], [null, 'a', 'a']);

    // The edits stay after the synchronisation; removed entries do not come
    // back.
    syncDerived(s, {'a': M3uDocument.parseString(a1)});
    expect(titles(s), ['Mio', 'Uno HD', 'Tre']);
    expect(M3uDocument.parse(s.document.toBytes()).entries, hasLength(3));
  });

  test('an edit equal to the parent closes the conflict', () {
    final s = child()..editEntry(0, {'group': 'Mio'});
    syncDerived(s, {
      'a': M3uDocument.parseString(a1.replaceFirst('"News",Uno', '"X",Uno')),
    });
    final row = editorRows(s).first;
    expect(row.conflicts, {'group'});
    expect(row.parentValues, {'group': 'X'});
    s.editEntry(0, {'group': 'X'});
    expect(editorRows(s).first.conflicts, isEmpty);
  });

  test('the undo steps of a large playlist stay small', () {
    final s = DerivedState.empty('c', [const ParentLink('a')]);
    syncDerived(s, {
      'a': M3uDocument.parseString(
        [
          '#EXTM3U\n',
          for (var i = 0; i < 20000; i++)
            '#EXTINF:-1 tvg-id="channel$i.it" tvg-logo="http://logos/$i.png" '
                'group-title="Group ${i % 400}",Channel $i\n'
                'http://provider/live/stream/$i.ts\n',
        ].join(),
      ),
    });
    final before = ProcessInfo.currentRss;
    final h = EditHistory();
    for (var i = 0; i < 40; i++) {
      h.record(s, 'Rename');
      s.editEntry(i, {'title': 'Name $i'});
      expect(h.keepIfChanged(s), isTrue);
    }
    // Forty whole copies took about 300 MB.
    expect(
      ProcessInfo.currentRss - before,
      lessThan(200 << 20),
      reason: 'memory of 40 steps',
    );
    var t = s;
    while (h.undoCount > 0) {
      t = h.undo(t)!;
    }
    expect(t.document.entries[39].title, 'Channel 39');
    // Beyond its limit the history forgets the oldest steps, never the last.
    final small = EditHistory(maxBytes: 1);
    for (var i = 0; i < 3; i++) {
      small.record(t, 'Step $i');
      t.editEntry(0, {'title': 'Other $i'});
      expect(small.keepIfChanged(t), isTrue);
    }
    expect(small.undoCount, 1);
    expect(small.undoLabel, 'Step 2');
  });

  test('unlimited undo and redo', () {
    var s = child();
    final h = EditHistory();
    for (var i = 0; i < 50; i++) {
      h.record(s, 'Aggiungi');
      s.addNewEntry(title: 'N$i', url: 'http://n/$i');
    }
    h.record(s, 'Elimina');
    s.removeEntries({0});
    expect(h.undoLabel, 'Elimina');
    for (var i = 0; i < 51; i++) {
      s = h.undo(s)!;
    }
    expect(titles(s), ['Uno', 'Due', 'Tre']);
    expect(h.undo(s), isNull);
    expect(h.redoCount, 51);
    s = h.redo(s)!;
    expect(titles(s).last, 'N0');
    // A new edit clears the "redo" steps.
    h.record(s, 'Sposta');
    s.moveEntryTo(0, 2);
    expect(h.redoCount, 0);
    expect(s.origins, hasLength(4));
  });
}
