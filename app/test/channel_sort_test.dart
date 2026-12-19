// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/library_controller.dart';

import 'helpers.dart';

void main() {
  test('ordinamento della vista: solo su richiesta, mai salvato', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'A', location: t.playlistFile.path);
    List<String> names() => [for (final c in lib.visibleChannels) c.name];

    final playlistOrder = names();
    expect(playlistOrder, hasLength(4));
    expect(lib.channelSort, ChannelSort.playlist);

    lib.setChannelSort(ChannelSort.name);
    expect(names(), [...playlistOrder]..sort());

    // Con un ordinamento diverso dalla playlist non si riordina a mano.
    lib.selectGroup(['Musica']);
    expect(lib.canReorder, isFalse);
    lib.setChannelSort(ChannelSort.playlist);
    expect(lib.canReorder, isTrue);

    // La ricerca rispetta l'ordinamento scelto.
    lib.selectGroup(const []);
    lib.setChannelSort(ChannelSort.name);
    lib.search('u');
    // "Radio Tre" c'è per il gruppo "Musica".
    expect(names(), ['Due', 'Plugin', 'Radio Tre', 'Uno HD']);
  });

  test('filtri: sorgente, preferiti, guida; niente riordino', () async {
    final t = await testBackend();
    addTearDown(() async {
      await t.backend.close();
      t.dir.deleteSync(recursive: true);
    });
    final lib = LibraryController(t.backend);
    await lib.addSource(name: 'A', location: t.playlistFile.path);
    List<String> names() => [for (final c in lib.visibleChannels) c.name];
    final all = names();

    lib.selectGroup(['Musica']);
    expect(lib.canReorder, isTrue);
    lib.setFilters(favoritesOnly: true);
    expect(names(), isEmpty);
    expect(lib.canReorder, isFalse);
    lib.selectGroup(const []);
    await lib.toggleFavorite(lib.library!.root.allChannels.last);
    expect(names(), [all.last]);

    lib.clearFilters();
    expect(lib.hasFilters, isFalse);
    expect(names(), all);

    final source = lib.sources.single.id;
    lib.setFilters(source: source);
    expect(names(), all);
    lib.setFilters(source: 'nessuna');
    expect(names(), isEmpty);
    lib.setFilters(clearSource: true, withGuide: true);
    expect(
      lib.visibleChannels.every(
        (c) => c.variants.any((v) => epgKeyOf(v) != null),
      ),
      isTrue,
    );
    lib.dispose();
  });
}
