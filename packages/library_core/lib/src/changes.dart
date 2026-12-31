// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'duplicates.dart';

/// Light summary of an entry, to tell what changes from one update to the next.
/// It is **not** a copy of the playlist: of the URL only a hash is kept (no
/// credentials saved in clear).
class EntrySummary {
  const EntrySummary({
    required this.title,
    required this.ordinal,
    required this.urlHash,
    this.group,
    this.tvgId,
  });

  final String title;

  /// Position among the entries with the same title (like
  /// `VariantKey.ordinal`).
  final int ordinal;
  final String urlHash;
  final String? group;
  final String? tvgId;

  /// Summaries of all the entries of [doc], in order.
  static List<EntrySummary> ofDocument(M3uDocument doc) {
    final seen = <String, int>{};
    return [
      for (final e in doc.entries)
        EntrySummary(
          title: e.title,
          ordinal: seen[e.title] = (seen[e.title] ?? -1) + 1,
          urlHash: urlFingerprint(e.url),
          group: e.group,
          tvgId: e.tvgId,
        ),
    ];
  }

  @override
  String toString() => 'EntrySummary($title#$ordinal, $group)';
}

/// Hash (64-bit FNV-1a, in hexadecimal) of the normalised URL.
String urlFingerprint(String url) {
  final key = streamUrlKey(url) ?? '';
  // Two 32-bit halves: it also works where integers are not 64-bit.
  var h1 = 0x811c9dc5, h2 = 0x050c5d1f;
  for (final c in key.codeUnits) {
    h1 = ((h1 ^ c) * 0x01000193) & 0xffffffff;
    h2 = ((h2 ^ (c + 31)) * 0x01000193) & 0xffffffff;
  }
  return h1.toRadixString(16).padLeft(8, '0') +
      h2.toRadixString(16).padLeft(8, '0');
}

/// Kind of change of a channel between two updates.
enum ChangeKind {
  added,
  removed,

  /// Same channel, different stream address.
  url,

  /// Same channel, moved to another group.
  group,
}

/// A changed channel; [before]/[after] only apply to [ChangeKind.group].
class ChannelChange {
  const ChannelChange(this.kind, this.title, {this.before, this.after});

  final ChangeKind kind;
  final String title;
  final String? before;
  final String? after;

  Map<String, Object?> toJson() => {
    'k': kind.name,
    't': title,
    if (before != null) 'b': before,
    if (after != null) 'a': after,
  };

  static ChannelChange? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = ChangeKind.values.asNameMap()[j['k']];
    final title = j['t'];
    if (kind == null || title is! String) return null;
    return ChannelChange(
      kind,
      title,
      before: j['b'] as String?,
      after: j['a'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChannelChange &&
      other.kind == kind &&
      other.title == title &&
      other.before == before &&
      other.after == after;

  @override
  int get hashCode => Object.hash(kind, title, before, after);

  @override
  String toString() => 'ChannelChange(${kind.name}, $title)';
}

/// Differences between two updates of the same playlist.
class PlaylistChanges {
  const PlaylistChanges({
    this.added = 0,
    this.removed = 0,
    this.urlChanged = 0,
    this.groupChanged = 0,
    this.details = const [],
  });

  final int added;
  final int removed;
  final int urlChanged;
  final int groupChanged;

  /// At most [maxDetails] entries (so the database does not grow).
  final List<ChannelChange> details;

  static const maxDetails = 200;

  bool get isEmpty =>
      added == 0 && removed == 0 && urlChanged == 0 && groupChanged == 0;

  int get total => added + removed + urlChanged + groupChanged;

  /// Comparison by title and position among doubles (like the rules).
  factory PlaylistChanges.between(
    List<EntrySummary> before,
    List<EntrySummary> after,
  ) {
    String k(EntrySummary e) => '${e.ordinal}\u0000${e.title}';
    final old = {for (final e in before) k(e): e};
    final details = <ChannelChange>[];
    var added = 0, removed = 0, url = 0, group = 0;
    void note(ChannelChange c) {
      if (details.length < maxDetails) details.add(c);
    }

    final seen = <String>{};
    for (final e in after) {
      seen.add(k(e));
      final o = old[k(e)];
      if (o == null) {
        added++;
        note(ChannelChange(ChangeKind.added, e.title));
        continue;
      }
      if (o.urlHash != e.urlHash) {
        url++;
        note(ChannelChange(ChangeKind.url, e.title));
      }
      if (o.group != e.group) {
        group++;
        note(
          ChannelChange(
            ChangeKind.group,
            e.title,
            before: o.group,
            after: e.group,
          ),
        );
      }
    }
    for (final e in before) {
      if (seen.contains(k(e))) continue;
      removed++;
      note(ChannelChange(ChangeKind.removed, e.title));
    }
    return PlaylistChanges(
      added: added,
      removed: removed,
      urlChanged: url,
      groupChanged: group,
      details: details,
    );
  }

  @override
  String toString() =>
      'PlaylistChanges(+$added -$removed url:$urlChanged gruppo:$groupChanged)';
}

/// An update recorded in a source's history.
class ChangeRecord {
  const ChangeRecord(this.id, this.sourceId, this.at, this.changes);

  final int id;
  final String sourceId;
  final DateTime at;
  final PlaylistChanges changes;
}
