// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

M3uDocument doc(String s) => M3uDocument.parseString(s);

const a1 =
    '#EXTM3U url-tvg="http://g/a.xml"\n'
    '#EXTINF:-1 group-title="News",Uno\nhttp://a/1\n'
    '#EXTINF:-1 group-title="News",Due\nhttp://a/2\n';
const b1 = '#EXTM3U\n#EXTINF:-1,Tre\nhttp://b/3\n';

List<String> titles(DerivedState s) => [
  for (final e in s.document.entries) e.title,
];

void main() {
  group('sincronizzazione', () {
    test('la prima volta copia tutte le madri, nell\'ordine', () {
      final s = DerivedState.empty('c', [
        const ParentLink('a'),
        const ParentLink('b'),
      ]);
      final r = syncDerived(s, {'a': doc(a1), 'b': doc(b1)});
      expect(titles(s), ['Uno', 'Due', 'Tre']);
      expect(r.added, 3);
      expect(s.document.epgUrls, ['http://g/a.xml']);
      expect([for (final o in s.origins) o!.parentId], ['a', 'a', 'b']);
    });

    test('le modifiche della madre arrivano, le tue restano', () {
      final s = DerivedState.empty('c', [const ParentLink('a')]);
      syncDerived(s, {'a': doc(a1)});
      s.document.entries[1].group = 'Mio';
      final a2 = a1
          .replaceAll('http://a/1', 'http://a/uno')
          .replaceAll('"News",Due', '"Notizie",Due');
      final r = syncDerived(s, {'a': doc(a2)});
      expect(r.updated, 1);
      expect(s.document.entries[0].url, 'http://a/uno');
      // Gruppo cambiato da entrambi: resta il tuo, con conflitto.
      expect(s.document.entries[1].group, 'Mio');
      expect(s.origins[1]!.conflicts, {'group'});
      expect(r.conflicts, 1);
      // Se la madre torna a coincidere col tuo valore, il conflitto sparisce.
      syncDerived(s, {'a': doc(a2.replaceAll('Notizie', 'Mio'))});
      expect(s.origins[1]!.conflicts, isEmpty);
    });

    test('modifiche chirurgiche: il resto della voce non cambia', () {
      const src =
          '#EXTM3U\n#EXTINF:-1 tvg-id="x"  group-title="G",Uno\n'
          '#EXTVLCOPT:http-user-agent=UA\nhttp://a/1\n';
      final s = DerivedState.empty('c', [const ParentLink('a')]);
      syncDerived(s, {'a': doc(src)});
      syncDerived(s, {'a': doc(src.replaceAll('http://a/1', 'http://a/9'))});
      expect(s.document.toText(), src.replaceAll('http://a/1', 'http://a/9'));
    });

    test('canali nuovi: includi, da approvare, ignora', () {
      final add = '$a1#EXTINF:-1,Quattro\nhttp://a/4\n';
      for (final policy in NewChannels.values) {
        final s = DerivedState.empty('c', [
          ParentLink('a', newChannels: policy),
          const ParentLink('b'),
        ]);
        // La prima volta tutto entra se "includi"; altrimenti nulla.
        syncDerived(s, {'a': doc(a1), 'b': doc(b1)});
        s.pending.clear();
        if (policy != NewChannels.include) {
          expect(titles(s), ['Tre']);
          continue;
        }
        final r = syncDerived(s, {'a': doc(add), 'b': doc(b1)});
        expect(r.added, 1);
        // Subito dopo l'ultima voce della stessa madre.
        expect(titles(s), ['Uno', 'Due', 'Quattro', 'Tre']);
      }
      final s = DerivedState.empty('c', [
        const ParentLink('a', newChannels: NewChannels.review),
      ]);
      syncDerived(s, {'a': doc(a1)});
      expect(s.pending.map((p) => p.title), ['Uno', 'Due']);
      // Già in attesa: non si ripetono.
      syncDerived(s, {'a': doc(add)});
      expect(s.pending.map((p) => p.title), ['Uno', 'Due', 'Quattro']);
      s
        ..resolvePending(s.pending[2], approve: true)
        ..resolvePending(s.pending[0], approve: false);
      expect(titles(s), ['Quattro']);
      expect(s.pending.map((p) => p.title), ['Due']);
      // Una voce scartata non torna.
      syncDerived(s, {'a': doc(add)});
      expect(s.pending.map((p) => p.title), ['Due']);
    });

    test('approvazione per gruppo e conflitti risolti con la madre', () {
      final s = DerivedState.empty('c', [
        const ParentLink('a', newChannels: NewChannels.review),
        const ParentLink('b'),
      ]);
      syncDerived(s, {'a': doc(a1), 'b': doc(b1)});
      expect(s.summary().pending.map((p) => p.group), ['News', 'News']);
      s.resolvePendingAt({0, 1}, approve: true);
      // Le voci approvate vanno accanto a quelle della stessa madre.
      expect(titles(s), ['Tre', 'Uno', 'Due']);
      s.resolvePendingAt({0}, approve: true); // niente più in attesa
      expect(titles(s), hasLength(3));

      s.document.entries[1]
        ..group = 'Mio'
        ..setAttribute('tvg-id', 'mio');
      final a2 = a1.replaceAll('"News",Uno', '"Notizie",Uno');
      syncDerived(s, {'a': doc(a2), 'b': doc(b1)});
      final c = s.summary().conflicts.single;
      expect((c.index, c.title), (1, 'Uno'));
      expect(c.fields, ['gruppo']);
      s.takeParentValues(1);
      expect(s.document.entries[1].group, 'Notizie');
      expect(s.document.entries[1].tvgId, 'mio'); // il resto resta tuo
      expect(s.summary().conflicts, isEmpty);
    });

    test('una voce tolta dalla figlia non torna come nuova', () {
      final s = DerivedState.empty('c', [const ParentLink('a')]);
      syncDerived(s, {'a': doc(a1)});
      s.document.removeEntry(s.document.entries.first);
      s.origins.removeAt(0);
      syncDerived(s, {'a': doc(a1)});
      expect(titles(s), ['Due']);
    });

    test(
      'voce sparita dalla madre: resta, segnata; rinominata: si ritrova',
      () {
        final s = DerivedState.empty('c', [const ParentLink('a')]);
        syncDerived(s, {'a': doc(a1)});
        // "Uno" rinominato (stesso indirizzo), "Due" sparito.
        const a2 =
            '#EXTM3U\n#EXTINF:-1 group-title="News",Uno HD\nhttp://a/1\n';
        final r = syncDerived(s, {'a': doc(a2)});
        expect(titles(s), ['Uno HD', 'Due']);
        expect(r.missing, 1);
        expect(s.origins[1]!.missing, isTrue);
        expect(s.origins[0]!.missing, isFalse);
        expect(r.added, 0);
      },
    );

    test('madre non disponibile: niente viene considerato sparito', () {
      final s = DerivedState.empty('c', [const ParentLink('a')]);
      syncDerived(s, {'a': doc(a1)});
      final r = syncDerived(s, {});
      expect(r.changed, isFalse);
      expect(s.origins.every((o) => !o!.missing), isTrue);
    });

    test('copia ferma: si aggiorna solo a richiesta', () {
      final s = DerivedState.empty('c', [const ParentLink('a')], follow: false);
      expect(syncDerived(s, {'a': doc(a1)}).changed, isFalse);
      expect(titles(s), isEmpty);
      syncDerived(s, {'a': doc(a1)}, pull: true);
      expect(titles(s), ['Uno', 'Due']);
    });

    test('staccare una madre: copie autonome o voci rimosse', () {
      final s = DerivedState.empty('c', [
        const ParentLink('a'),
        const ParentLink('b'),
      ]);
      syncDerived(s, {'a': doc(a1), 'b': doc(b1)});
      s.detachParent('a', remove: {0});
      expect(titles(s), ['Due', 'Tre']);
      expect(s.origins.first, isNull);
      expect(s.parentIds, {'b'});
      expect(s.known.containsKey('a'), isFalse);
    });

    test('ordine e cicli', () {
      final p = {
        'c': {'a', 'd'},
        'd': {'b'},
        'e': {'c'},
      };
      final order = derivedOrder(p);
      expect(order.indexOf('d'), lessThan(order.indexOf('c')));
      expect(order.indexOf('c'), lessThan(order.indexOf('e')));
      expect(ancestorsOf('e', p), {'c', 'a', 'd', 'b'});
      expect(wouldCycle('c', 'e', p), isTrue);
      expect(wouldCycle('c', 'c', p), isTrue);
      expect(wouldCycle('e', 'b', p), isFalse);
      expect(
        () => derivedOrder({
          'x': {'y'},
          'y': {'x'},
        }),
        throwsStateError,
      );
    });
  });

  group('archivio', () {
    late LibraryStore store;
    setUp(() {
      store = LibraryStore.inMemory();
      for (final id in ['a', 'b']) {
        store.saveSource(
          PlaylistSource(
            id: id,
            name: id.toUpperCase(),
            kind: SourceKind.file,
            location: '/x/$id.m3u',
          ),
        );
      }
    });
    tearDown(() => store.close());

    test('crea, salva e rilegge una figlia', () {
      store.createDerived(
        id: 'c',
        name: 'Mix',
        parents: const [
          ParentLink('a'),
          ParentLink('b', newChannels: NewChannels.review),
        ],
      );
      expect(store.sources().last.kind, SourceKind.derived);
      expect(store.derivedParents(), {
        'c': {'a', 'b'},
      });
      expect(store.childrenOf('a'), ['c']);
      final s = store.derivedState('c')!;
      syncDerived(s, {'a': doc(a1), 'b': doc(b1)});
      store.saveDerivedState(s);
      final r = store.derivedState('c')!;
      expect(titles(r), ['Uno', 'Due']);
      expect(r.pending.single.title, 'Tre');
      expect(r.parents[1].newChannels, NewChannels.review);
      expect(r.version, s.version);
      expect(r.origins[1]!.key, (title: 'Due', ordinal: 0));
      expect(
        () => store.createDerived(id: 'd', name: 'X', parents: const []),
        throwsArgumentError,
      );
    });

    test('niente cicli tra figlie', () {
      store
        ..createDerived(id: 'c', name: 'C', parents: const [ParentLink('a')])
        ..createDerived(id: 'd', name: 'D', parents: const [ParentLink('c')]);
      expect(store.canAddParent('c', 'd'), isFalse);
      expect(store.canAddParent('d', 'b'), isTrue);
      final c = store.derivedState('c')!
        ..parents = [const ParentLink('a'), const ParentLink('d')];
      expect(() => store.saveDerivedState(c), throwsArgumentError);
    });

    test('rimuovere una madre: si sceglie cosa togliere dalle figlie', () {
      store
        ..createDerived(
          id: 'c',
          name: 'C',
          parents: const [ParentLink('a'), ParentLink('b')],
        )
        ..createDerived(id: 'd', name: 'D', parents: const [ParentLink('a')]);
      for (final id in ['c', 'd']) {
        final s = store.derivedState(id)!;
        syncDerived(s, {'a': doc(a1), 'b': doc(b1)});
        store.saveDerivedState(s);
      }
      store.removeSource(
        'a',
        removeFromChildren: {
          'c': {1},
        },
      );
      final c = store.derivedState('c')!;
      expect(titles(c), ['Uno', 'Tre']);
      expect(c.origins.first, isNull);
      expect(c.parentIds, {'b'});
      // Nessuna scelta: tutto resta, come copia autonoma.
      expect(titles(store.derivedState('d')!), ['Uno', 'Due']);
      expect(store.derivedParents(), {
        'c': {'b'},
        'd': <String>{},
      });
      store.removeSource('c');
      expect(store.derivedState('c'), isNull);
      expect(store.childrenOf('b'), isEmpty);
    });

    test('le vecchie unioni diventano figlie', () {
      final tmp = Directory.systemTemp.createTempSync('derived');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/lib.db';
      final s = LibraryStore.open(path);
      for (final id in ['a', 'b', 'z']) {
        s.saveSource(
          PlaylistSource(
            id: id,
            name: id.toUpperCase(),
            kind: SourceKind.file,
            location: '/x/$id',
          ),
        );
      }
      s.close();
      sqlite3.open(path)
        ..execute('''
          DROP TABLE derived_parent;
          DROP TABLE derived;
          DROP TABLE history_version;
          DROP TABLE history_chunk;
          CREATE TABLE choice_history(
            id INTEGER PRIMARY KEY, source_id TEXT, at INTEGER,
            label TEXT, json TEXT);
          CREATE TABLE source_merge(
            source_id TEXT PRIMARY KEY,
            merge_id INTEGER NOT NULL
          );
          INSERT INTO source_merge VALUES ('b', 3), ('a', 3), ('z', 4);
          PRAGMA user_version = 9;
        ''')
        ..close();
      final m = LibraryStore.open(path);
      addTearDown(m.close);
      final src = {for (final x in m.sources()) x.id: x};
      expect(src['merge3']!.name, 'Unione: A + B');
      expect(src['merge3']!.kind, SourceKind.derived);
      expect(src['a']!.enabled, isFalse);
      expect(src['z']!.enabled, isTrue);
      expect(m.derivedParents().keys, ['merge3']);
      expect(m.derivedState('merge3')!.parents, const [
        ParentLink('a'),
        ParentLink('b'),
      ]);
    });
  });

  group('pianificatore', () {
    late Directory tmp;
    late LibraryStore store;
    late PlaylistLoader loader;
    late RefreshScheduler sched;

    void write(String id, String text) =>
        File('${tmp.path}/$id.m3u').writeAsStringSync(text);

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('derived');
      store = LibraryStore.inMemory();
      loader = PlaylistLoader(store: store, cacheDir: '${tmp.path}/cache');
      sched = RefreshScheduler(store: store, loader: loader);
      write('a', a1);
      write('b', b1);
      for (final id in ['a', 'b']) {
        store.saveSource(
          PlaylistSource(
            id: id,
            name: id,
            kind: SourceKind.file,
            location: '${tmp.path}/$id.m3u',
            enabled: false,
          ),
        );
      }
      store.createDerived(
        id: 'c',
        name: 'Mix',
        parents: const [ParentLink('a'), ParentLink('b')],
      );
    });
    tearDown(() async {
      await sched.dispose();
      loader.close();
      store.close();
      tmp.deleteSync(recursive: true);
    });

    test(
      'solo la figlia attiva: le madri si caricano ma non si pubblicano',
      () async {
        final e = await sched.refresh();
        expect(e.playlists.map((p) => p.source.id), ['c']);
        expect(e.changed, {'c'});
        expect(e.playlists.single.document.entries.length, 3);
        expect(store.sourceStatus('c')!.entries, 3);

        // Niente di nuovo: nessun cambiamento.
        expect((await sched.refresh()).changed, isEmpty);

        // La madre cambia: la figlia la segue.
        write('a', a1.replaceAll('http://a/2', 'http://a/due'));
        final e2 = await sched.refresh();
        expect(e2.changed, {'c'});
        expect(e2.playlists.single.document.entries[1].url, 'http://a/due');
      },
    );

    test('"Aggiorna ora" della figlia carica anche le madri', () async {
      final e = await sched.refreshNow(sourceId: 'c');
      expect(e.playlists.single.document.entries.length, 3);
    });

    test('copia ferma: aggiorna dalle madri solo a richiesta', () async {
      await sched.refresh();
      final s = store.derivedState('c')!..follow = false;
      store.saveDerivedState(s);
      write('b', b1.replaceAll('http://b/3', 'http://b/tre'));
      final e = await sched.refresh();
      expect(e.playlists.single.document.entries[2].url, 'http://b/3');
      final e2 = await sched.refreshNow(sourceId: 'c');
      expect(e2.changed, {'c'});
      expect(e2.playlists.single.document.entries[2].url, 'http://b/tre');
    });

    test('attivare una madre la pubblica, disattivarla la toglie', () async {
      await sched.refresh();
      store.saveSource(store.sources().first.copyWith(enabled: true));
      final e = await sched.refresh();
      expect(e.changed, {'a'});
      expect(e.playlists.map((p) => p.source.id), ['a', 'c']);
      store.saveSource(store.sources().first.copyWith(enabled: false));
      expect((await sched.refresh()).changed, {'a'});
    });
  });
}
