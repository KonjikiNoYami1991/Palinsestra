// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const list =
    '#EXTM3U\n'
    '#EXTINF:-1 group-title="News",Uno\nhttp://a/1\n'
    '#EXTINF:-1 group-title="News",Due\nhttp://a/2\n'
    '#EXTINF:-1 group-title="Sport",Tre\nhttp://a/3\n';

void main() {
  late LibraryStore store;
  late DateTime now;
  void later(Duration d) => now = now.add(d);

  setUp(() {
    store = LibraryStore.inMemory();
    now = DateTime(2026, 12, 28, 10);
    store.clock = () => now;
    store.saveSource(
      const PlaylistSource(
        id: 'a',
        name: 'A',
        kind: SourceKind.url,
        location: 'http://uno.example/get?u={{username}}&p={{password}}',
      ),
    );
  });
  tearDown(() => store.close());

  List<HistoryVersion> versions(HistoryScope s, [String id = 'a']) =>
      store.history.versions(s, id);

  group('editor', () {
    void edit(String label, void Function(DerivedState) op, {bool? alone}) {
      final st = store.derivedState('c')!;
      op(st);
      store.saveDerivedState(st, label: label, alone: alone ?? false);
    }

    setUp(() {
      store.createDerived(
        id: 'c',
        name: 'Mix',
        parents: const [ParentLink('a')],
      );
      final st = store.derivedState('c')!;
      syncDerived(st, {'a': M3uDocument.parseString(list)});
      store.saveDerivedState(st, label: 'Riempita', auto: true);
    });

    List<HistoryVersion> all() => versions(HistoryScope.editor, 'c');
    List<String> titles(int id) => [
      for (final e in store.editorVersion('c', id)!.document.entries) e.title,
    ];

    test('closely spaced edits together, the others separately', () {
      expect(all().single.title, 'Creata');
      later(const Duration(hours: 1));
      store.history.author = 'Mac';
      edit('Elimina «Uno»', (s) => s.removeEntries({0}));
      later(const Duration(minutes: 2));
      edit('Elimina «Due»', (s) => s.removeEntries({0}));
      edit('Elimina «Due»', (s) => s.addNewEntry(title: 'X', url: 'http://x'));
      later(const Duration(minutes: 11));
      edit('Duplica', (s) => s.duplicateEntry(0));
      later(const Duration(minutes: 1));
      store.history.author = 'Telefono';
      edit('Dal telefono', (s) => s.removeEntries({0}));

      final v = all();
      expect(v.map((x) => x.title), [
        'Dal telefono',
        'Duplica',
        'Elimina «Uno»',
        'Creata',
      ]);
      expect(v.first.current, isTrue);
      expect(v.map((x) => x.author), ['Telefono', 'Mac', 'Mac', null]);
      expect(v[2].labels, ['Elimina «Uno»', 'Elimina «Due»']);
      expect(v[2].edits, 3);
      expect(v.map((x) => x.entries), [2, 3, 2, 3]);
      expect(titles(v[3].id), ['Uno', 'Due', 'Tre']);
      expect(titles(v[2].id), ['Tre', 'X']);
      expect(titles(v[1].id), ['Tre', 'Tre', 'X']);
      expect(titles(v[0].id), ['Tre', 'X']);
    });

    test('restore: new version, nothing is lost', () {
      later(const Duration(hours: 1));
      edit('Elimina', (s) => s.removeEntries({0, 1}));
      final first = all().last.id;
      final old = store.editorVersion('c', first)!;
      final label = store.restoreLabel(first);
      expect(label, 'Ripristinata la versione del 28/12/2026 10:00');
      store.saveDerivedState(old, label: label, alone: true);
      expect(all(), hasLength(3));
      expect(store.derivedState('c')!.document.entries, hasLength(3));
      expect(store.derivedState('c')!.origins, hasLength(3));
      expect(titles(all()[1].id), ['Tre']);
      // Right after, a new version begins, without touching the restore.
      edit('Ancora', (s) => s.removeEntries({0}));
      expect(all(), hasLength(4));
      expect(titles(all()[1].id), ['Uno', 'Due', 'Tre']);
    });

    test('a name makes it stay; the others are thinned out', () {
      for (var i = 0; i < 40; i++) {
        later(const Duration(hours: 8));
        edit('v$i', (s) => s.addNewEntry(title: 'N$i', url: 'http://n/$i'));
        if (i == 1) store.history.rename(all().first.id, ' Quella buona ');
      }
      final v = all();
      expect(v.length, inInclusiveRange(15, 25));
      expect(v.where((x) => x.name == 'Quella buona').single.title, 'v1');
      expect(v.take(5).map((x) => x.title), [
        'v39',
        'v38',
        'v37',
        'v36',
        'v35',
      ]);
      for (final x in v) {
        expect(titles(x.id), hasLength(x.entries!));
      }
    });

    test('comparison', () {
      later(const Duration(hours: 1));
      edit('Varie', (s) {
        s
          ..editEntry(1, {'group': 'Notizie', 'url': 'http://u:p@a/9'})
          ..moveEntryTo(2, 0)
          ..addNewEntry(title: 'Nuovo', url: 'http://n');
        s.removeEntries({1});
      });
      final d = store.compareVersions(HistoryScope.editor, 'c', all().last.id)!;
      expect((d.added, d.removed, d.changed, d.moved), (1, 1, 1, 1));
      final changed = d.changes.firstWhere(
        (c) => c.kind == VersionChangeKind.changed,
      );
      expect(changed.title, 'Due');
      expect(changed.detail, 'indirizzo cambiato · gruppo: «News» → «Notizie»');
      expect(
        store
            .compareVersions(HistoryScope.editor, 'c', all().first.id)!
            .isEmpty,
        isTrue,
      );
    });

    test('with the playlist removed, the history disappears too', () {
      store.removeSource('c');
      expect(all(), isEmpty);
      expect(versions(HistoryScope.playlist, 'c'), isEmpty);
    });
  });

  test('comparison: removing a namesake does not change the others', () {
    M3uDocument of(List<int> n) => M3uDocument.parseString(
      '#EXTM3U\n${[for (final i in n) '#EXTINF:-1,Rai\nhttp://r/$i\n'].join()}',
    );
    final d = VersionDiff.documents(of([1, 2, 3]), of([2, 3]));
    expect((d.added, d.removed, d.changed, d.moved), (0, 1, 0, 0));
  });

  group('space', () {
    Uint8List big(int seed) {
      final r = Random(seed);
      return Uint8List.fromList([
        for (var i = 0; i < 20000; i++)
          ...utf8.encode(
            '#EXTINF:-1,Canale $i\nhttp://h/${r.nextInt(1 << 30)}\n',
          ),
      ]);
    }

    test('the chunks fit back together and one more line costs little', () {
      final a = big(1);
      final b = Uint8List.fromList([...utf8.encode('riga nuova\n'), ...a]);
      final ca = HistoryStore.splitContent(a);
      expect([for (final c in ca) ...c], a);
      final h = store.history;
      final empty = h.size;
      h.import(HistoryScope.editor, 'x', now, 'a', [a]);
      final one = h.size - empty;
      expect(one, lessThan(a.length ~/ 2));
      h.import(HistoryScope.editor, 'x', now, 'b', [b]);
      expect(h.size - empty - one, lessThan(one ~/ 10));
      final v = h.versions(HistoryScope.editor, 'x');
      expect(h.content(HistoryScope.editor, 'x', v[0].id)!.single, b);
      expect(h.content(HistoryScope.editor, 'x', v[1].id)!.single, a);
      h.forget(HistoryScope.editor, 'x');
      expect(h.size, empty);
    });

    test('beyond the limit the oldest without a name go', () {
      final h = store.history;
      for (var i = 0; i < 12; i++) {
        h.import(
          HistoryScope.editor,
          'x',
          now.add(Duration(minutes: i)),
          '$i',
          [big(i)],
        );
      }
      final v = h.versions(HistoryScope.editor, 'x');
      h
        ..rename(v.last.id, 'Prima')
        ..limitMb = 1;
      final left = h.versions(HistoryScope.editor, 'x').map((x) => x.title);
      expect(left.first, '11');
      expect(left.last, '0');
      expect(left.length, lessThan(12));
      expect(h.limitMb, 1);
      expect(h.size, lessThanOrEqualTo(1 << 20));
    });
  });

  group('settings and choices', () {
    const scope = HistoryScope.playlist;

    test('name, link and groups: list, comparison and restore', () {
      later(const Duration(hours: 1));
      store.setSourceFilter('a', const SourceFilter(excludedGroups: {'x'}));
      later(const Duration(hours: 1));
      final s = store.sources().single;
      store.saveSource(s.copyWith(name: 'B', enabled: false));
      // Same as before: no version.
      store.saveSource(store.sources().single);
      final v = versions(scope);
      expect(v.map((x) => x.title), [
        'Cambiato il nome in «B»',
        'Scelta di gruppi e canali',
        'Aggiunta',
      ]);
      final d = store.compareVersions(scope, 'a', v.last.id)!;
      expect(
        [for (final c in d.changes) (c.title, c.detail)],
        [('Nome', '«A» → «B»'), ('Spenta', null), ('x', 'gruppo nascosto')],
      );
      expect(store.restorePlaylist('a', v.last.id), isTrue);
      expect(store.sources().single, s);
      expect(store.sourceFilter('a').isEmpty, isTrue);
      expect(versions(scope), hasLength(4));
      expect(store.restorePlaylist('a', 999), isFalse);
    });

    test('the current password does not go to another server', () {
      final s = store.sources().single;
      later(const Duration(hours: 1));
      store.saveSource(
        s.copyWith(location: 'http://due.example/get?p={{password}}'),
      );
      final old = store.playlistVersion('a', versions(scope).last.id)!;
      expect(old.keptLink, isTrue);
      expect(old.source.location, contains('due.example'));
      later(const Duration(hours: 1));
      store.saveSource(s.copyWith(location: 'http://due.example/altro'));
      final same = store.playlistVersion('a', versions(scope)[1].id)!;
      expect(same.keptLink, isFalse);
      expect(same.source.location, contains('/get'));
    });
  });

  test('order: recorded only if it changes, and it can be restored', () {
    const scope = HistoryScope.order;
    store.saveSource(
      const PlaylistSource(
        id: 'b',
        name: 'B',
        kind: SourceKind.url,
        location: 'http://b',
      ),
    );
    Map<String, Object?> view(int n) => {
      'groups': <String, Object?>{},
      'numbers': {'name:rai 1@a': n},
      'sorts': <String, Object?>{},
    };
    store
      ..recordOrder('io', view(1))
      ..recordOrder('io', view(1));
    expect(versions(scope, 'io'), hasLength(1));
    store
      ..setSourceOrder(['b', 'a'])
      ..setCustomOrder('Italia', const [ChannelKey('k2'), ChannelKey('k1')])
      ..recordOrder('io', view(7));
    final v = versions(scope, 'io');
    expect(
      v.first.title,
      'Ordine delle playlist, Ordine dei canali, Numeri dei canali',
    );
    final d = store.compareVersions(scope, 'io', v.last.id)!;
    expect(d.changes.last.title, 'rai 1');
    expect(d.changes.last.detail, 'numero 1 → 7');
    final back = store.restoreOrder('io', v.last.id)!;
    expect(back['numbers'], {'name:rai 1@a': 1});
    expect(store.sources().map((s) => s.id), ['a', 'b']);
    expect(store.loadRules().customOrders, isEmpty);
  });

  test('from v11: the versions already saved stay', () {
    final tmp = Directory.systemTemp.createTempSync('storia');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/lib.db';
    LibraryStore.open(path)
      ..saveSource(
        const PlaylistSource(
          id: 'a',
          name: 'A',
          kind: SourceKind.file,
          location: '/x',
        ),
      )
      ..createDerived(id: 'c', name: 'C', parents: const [ParentLink('a')])
      ..close();
    final meta = jsonEncode({
      'origins': [null],
      'known': <String, Object?>{},
      'pending': <Object?>[],
    });
    sqlite3.open(path)
      ..execute('''
        DROP TABLE history_version;
        DROP TABLE history_chunk;
        CREATE TABLE derived_version(id INTEGER PRIMARY KEY, source_id TEXT,
          at INTEGER, label TEXT, entries INTEGER, doc BLOB, meta TEXT);
        CREATE TABLE choice_history(id INTEGER PRIMARY KEY, source_id TEXT,
          at INTEGER, label TEXT, json TEXT);
        PRAGMA user_version = 11;
      ''')
      ..execute(
        "INSERT INTO derived_version VALUES (1, 'c', 5, 'V', 1, ?, ?)",
        [utf8.encode('#EXTM3U\n#EXTINF:-1,Uno\nhttp://a/1\n'), meta],
      )
      ..execute("INSERT INTO choice_history VALUES (1, 'a', 5, 'R', ?)", [
        jsonEncode(const SourceChoices().toJson()),
      ])
      ..close();
    final s = LibraryStore.open(path);
    addTearDown(s.close);
    final v = s.history.versions(HistoryScope.editor, 'c').single;
    expect((v.title, v.entries), ('V', 1));
    expect(s.editorVersion('c', v.id)!.document.entries.single.title, 'Uno');
    final p = s.history.versions(HistoryScope.playlist, 'a').single;
    expect(p.title, 'Prima di: R');
    expect(s.restorePlaylist('a', p.id), isTrue);
    expect(s.sources().first.name, 'A');
  });
}
