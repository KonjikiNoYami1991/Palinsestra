// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'document.dart';
import 'entry.dart';
import 'line.dart';

/// How to recognise two equal channels during the merge.
enum M3uMergeDedup {
  /// No deduplication: all the channels are kept.
  none,

  /// Same stream address (`|…` headers excluded, host ignoring case). It is the
  /// safe criterion: the same stream is the same channel.
  url,

  /// Same `tvg-id` (ignoring case). Careful: the HD/SD variants of the same
  /// channel often share the `tvg-id` and only one would be left.
  tvgId,

  /// Same address or same `tvg-id`.
  urlOrTvgId,
}

/// Outcome of [mergeDocuments].
class M3uMergeResult {
  M3uMergeResult(this.document, this.skipped);

  /// The merged document (new: the starting playlists do not change).
  final M3uDocument document;

  /// Channels discarded as duplicates, with the index of the playlist they come
  /// from.
  final List<({int source, M3uEntry entry})> skipped;
}

/// Merges several playlists into a new one, in the given order.
///
/// Each channel is copied line by line, so unknown attributes and directives
/// stay intact; the first channel met always wins. The guide addresses
/// (`url-tvg`/`x-tvg-url`) are gathered without repetitions in the header; the
/// header's other attributes come from the first playlist that declares them.
/// Lines outside the channels (comments, empty lines, global directives) are
/// not copied.
M3uMergeResult mergeDocuments(
  List<M3uDocument> docs, {
  M3uMergeDedup dedup = M3uMergeDedup.url,
  String eol = '\n',
}) {
  final out = M3uDocument.empty(eol: eol); // already contains #EXTM3U

  final epg = <String>[];
  final seenEpg = <String>{};
  for (final d in docs) {
    for (final MapEntry(:key, :value) in d.headerAttributes.entries) {
      final k = key.toLowerCase();
      if (k == 'url-tvg' || k == 'x-tvg-url') continue;
      if (out.headerAttributes.keys.any((h) => h.toLowerCase() == k)) {
        continue;
      }
      out.setHeaderAttribute(key, value);
    }
    for (final u in d.epgUrls) {
      if (seenEpg.add(u)) epg.add(u);
    }
  }
  if (epg.isNotEmpty) out.setHeaderAttribute('x-tvg-url', epg.join(','));

  final urls = <String>{};
  final ids = <String>{};
  final skipped = <({int source, M3uEntry entry})>[];
  final byUrl = dedup == M3uMergeDedup.url || dedup == M3uMergeDedup.urlOrTvgId;
  final byId =
      dedup == M3uMergeDedup.tvgId || dedup == M3uMergeDedup.urlOrTvgId;
  for (var i = 0; i < docs.length; i++) {
    for (final e in docs[i].entries) {
      final u = _urlKey(e.streamUrl);
      final id = e.tvgId?.trim().toLowerCase();
      final dup = (byUrl && urls.contains(u)) ||
          (byId && id != null && ids.contains(id));
      if (dup) {
        skipped.add((source: i, entry: e));
        continue;
      }
      urls.add(u);
      if (id != null) ids.add(id);
      out.addEntry(M3uEntry([for (final l in e.lines) M3uLine(l.text, eol)]));
    }
  }
  return M3uMergeResult(out, skipped);
}

/// Key of the address: scheme and host ignoring case, the rest as it is (user
/// and password included).
String _urlKey(String url) {
  final u = url.trim();
  final start = u.indexOf('://');
  if (start <= 0) return u;
  var end = u.indexOf(RegExp(r'[/?#]'), start + 3);
  if (end < 0) end = u.length;
  final authority = u.substring(start + 3, end);
  final at = authority.lastIndexOf('@');
  return '${u.substring(0, start).toLowerCase()}://'
      '${authority.substring(0, at + 1)}'
      '${authority.substring(at + 1).toLowerCase()}'
      '${u.substring(end)}';
}
