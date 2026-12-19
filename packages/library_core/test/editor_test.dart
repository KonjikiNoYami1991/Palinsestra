// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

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
  test('righe: campi, provenienza, ricerca senza maiuscole', () {
    final rows = editorRows(child());
    expect(rows.map((r) => r.title), ['Uno', 'Due', 'Tre']);
    expect(rows.first.fields['attr:tvg-id'], 'uno');
    expect(rows.first.parentId, 'a');
    expect(rows.where((r) => r.matches('SPORT')).single.title, 'Tre');
    expect(rows.where((r) => r.matches('a/2')).single.title, 'Due');
  });

  test('modifica, aggiunta, duplicato, eliminazione, spostamento', () {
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

    // Le modifiche restano dopo la sincronizzazione; le voci tolte non
    // tornano.
    syncDerived(s, {'a': M3uDocument.parseString(a1)});
    expect(titles(s), ['Mio', 'Uno HD', 'Tre']);
    expect(M3uDocument.parse(s.document.toBytes()).entries, hasLength(3));
  });

  test('una modifica uguale alla madre chiude il conflitto', () {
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

  test('annulla e ripeti senza limiti', () {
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
    // Una modifica nuova cancella i "ripeti".
    h.record(s, 'Sposta');
    s.moveEntryTo(0, 2);
    expect(h.redoCount, 0);
    expect(s.origins, hasLength(4));
  });
}
