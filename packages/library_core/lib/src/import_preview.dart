// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'builder.dart';
import 'duplicates.dart';
import 'filter.dart';
import 'model.dart';
import 'rules.dart';
import 'source.dart';

/// How an entry of the playlist to import compares with the library.
enum ImportStatus {
  /// No matching channel.
  fresh,

  /// Already present: same address or same `tvg-id`.
  present,

  /// A channel with the same name already exists, but it is not certain that it
  /// is the same one.
  similar,
}

/// An entry in the import preview.
class ImportItem {
  const ImportItem(this.key, this.entry, this.status, [this.match]);

  final VariantKey key;
  final M3uEntry entry;
  final ImportStatus status;

  /// The library channel it resembles or corresponds to.
  final ChannelNode? match;

  String get title => entry.title;
}

/// A group in the preview, with its subgroups.
class ImportGroup {
  ImportGroup(this.name, this.pathKey);

  final String name;

  /// Same key as `GroupNode.pathKey` (root: empty).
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

/// Preview of a playlist before importing it (or to review the choice): tree of
/// groups and entries, each compared with the current library.
class ImportPreview {
  ImportPreview._(this.root);

  /// Builds the preview of [playlist] with respect to [library] (the same
  /// source's entries in the library are ignored, so reviewing a source already
  /// imported does not mark it "already present" with itself).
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
    // With thousands of groups the list of siblings is not scanned every time.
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
        // Different `tvg-id`s on both sides = different channels.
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

  /// All the groups of the playlist (to recognise new ones in the future).
  Set<String> get groupKeys => {for (final g in root.allGroups) g.pathKey};

  /// The entries already present in the library (to skip, if the user wants).
  late final Set<VariantKey> presentKeys = {
    for (final i in allItems)
      if (i.status == ImportStatus.present) i.key,
  };

  /// The filter matching the user's choice: [excludedGroups] and
  /// [excludedVariants] stay out, the current groups become "known".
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
