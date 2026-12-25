// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'builder.dart';
import 'duplicates.dart';
import 'filter.dart';
import 'model.dart';
import 'rules.dart';
import 'source.dart';

/// Come una voce della playlist da importare si confronta con la libreria.
enum ImportStatus {
  /// Nessun canale corrispondente.
  fresh,

  /// Già presente: stesso indirizzo o stesso `tvg-id`.
  present,

  /// Un canale con lo stesso nome c'è già, ma non è certo che sia lo stesso.
  similar,
}

/// Una voce nell'anteprima d'importazione.
class ImportItem {
  const ImportItem(this.key, this.entry, this.status, [this.match]);

  final VariantKey key;
  final M3uEntry entry;
  final ImportStatus status;

  /// Il canale della libreria a cui somiglia o corrisponde.
  final ChannelNode? match;

  String get title => entry.title;
}

/// Un gruppo nell'anteprima, con i suoi sottogruppi.
class ImportGroup {
  ImportGroup(this.name, this.pathKey);

  final String name;

  /// Stessa chiave di `GroupNode.pathKey` (radice: vuota).
  final String pathKey;
  final List<ImportGroup> groups = [];
  final List<ImportItem> items = [];

  bool get isRoot => pathKey.isEmpty;

  Iterable<ImportItem> get allItems sync* {
    yield* items;
    for (final g in groups) {
      yield* g.allItems;
    }
  }

  Iterable<ImportGroup> get allGroups sync* {
    for (final g in groups) {
      yield g;
      yield* g.allGroups;
    }
  }

  int count(ImportStatus s) => allItems.where((i) => i.status == s).length;
}

/// Anteprima di una playlist prima di importarla (o per rivederne la scelta):
/// albero di gruppi e voci, ognuna confrontata con la libreria attuale.
class ImportPreview {
  ImportPreview._(this.root);

  /// Costruisce l'anteprima di [playlist] rispetto a [library] (le voci della
  /// stessa sorgente nella libreria vengono ignorate, così rivedere una
  /// sorgente già importata non la segna "già presente" con sé stessa).
  factory ImportPreview.of(
    LoadedPlaylist playlist,
    ChannelLibrary library, {
    LibraryRules rules = const LibraryRules(),
  }) {
    final sourceId = playlist.source.id;
    final byUrl = <String, ChannelNode>{};
    final byId = <String, ChannelNode>{};
    final byName = <String, ChannelNode>{};
    for (final n in library.allChannels) {
      for (final v in n.variants) {
        if (v.source.id == sourceId) continue;
        final url = streamUrlKey(v.entry.url);
        if (url != null) byUrl.putIfAbsent(url, () => n);
        if (v.tvgId != null) byId.putIfAbsent(v.tvgId!, () => n);
        byName.putIfAbsent(v.nameKey, () => n);
      }
    }

    final builder = LibraryBuilder(rules);
    final norm = rules.normalizer;
    final root = ImportGroup('', '');
    final seen = <String, int>{};
    // Con migliaia di gruppi non si scorre ogni volta l'elenco dei fratelli.
    final byPath = <String, ImportGroup>{};
    for (final entry in playlist.document.entries) {
      final title = entry.title;
      final ordinal = seen[title] ?? 0;
      seen[title] = ordinal + 1;

      var g = root;
      for (final seg in builder.splitGroupPathFor(entry.group)) {
        final k = norm.groupKey(seg);
        final pathKey = g.isRoot
            ? k
            : '${g.pathKey}${GroupNode.pathKeySeparator}$k';
        var child = byPath[pathKey];
        if (child == null) {
          child = byPath[pathKey] = ImportGroup(seg, pathKey);
          g.groups.add(child);
        }
        g = child;
      }

      final url = streamUrlKey(entry.url);
      final id = entry.tvgId?.toLowerCase();
      final certain =
          (url == null ? null : byUrl[url]) ?? (id == null ? null : byId[id]);
      final ImportItem item;
      if (certain != null) {
        item = ImportItem(
          VariantKey(sourceId, title, ordinal),
          entry,
          ImportStatus.present,
          certain,
        );
      } else {
        final similar = byName[norm.channelKey(title)];
        // `tvg-id` diversi da entrambe le parti = canali diversi.
        final conflict =
            similar != null &&
            id != null &&
            similar.variants.any((v) => v.tvgId != null && v.tvgId != id);
        item = similar == null || conflict
            ? ImportItem(
                VariantKey(sourceId, title, ordinal),
                entry,
                ImportStatus.fresh,
              )
            : ImportItem(
                VariantKey(sourceId, title, ordinal),
                entry,
                ImportStatus.similar,
                similar,
              );
      }
      g.items.add(item);
    }
    return ImportPreview._(root);
  }

  final ImportGroup root;

  Iterable<ImportItem> get allItems => root.allItems;

  int count(ImportStatus s) => root.count(s);

  /// Tutti i gruppi della playlist (per riconoscere quelli nuovi in futuro).
  Set<String> get groupKeys => {for (final g in root.allGroups) g.pathKey};

  /// Le voci già presenti in libreria (da saltare, se l'utente vuole).
  Set<VariantKey> get presentKeys => {
    for (final i in allItems)
      if (i.status == ImportStatus.present) i.key,
  };

  /// Il filtro che corrisponde alla scelta dell'utente: [excludedGroups] e
  /// [excludedVariants] restano fuori, i gruppi attuali diventano "noti".
  SourceFilter filter({
    Set<String> excludedGroups = const {},
    Set<VariantKey> excludedVariants = const {},
    NewGroupPolicy newGroups = NewGroupPolicy.include,
  }) => SourceFilter(
    excludedGroups: excludedGroups,
    excludedVariants: excludedVariants,
    knownGroups: groupKeys,
    newGroups: newGroups,
  );
}
