// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';
import 'duplicates.dart' show streamUrlKey;
import 'model.dart';
import 'normalize.dart';
import 'rules.dart';

/// Raw view and export of the children.

extension DerivedRaw on DerivedState {
  /// Text of the child, just as it would be saved.
  String get rawText => document.toText();

  /// Replaces the document with [text] written by hand. Entries left identical,
  /// or with the same stream (only once), keep their parent: your edits become
  /// edits of the child and keep following the parent in the other fields. The
  /// other entries become independent. Returns how many entries that came from
  /// the parents can no longer be found (removed, or with a changed stream).
  ///
  /// [seen] is the text the user started from: what the parents brought later
  /// is in neither text, so it was not removed by hand and the next
  /// synchronisation brings it back.
  int applyRawText(String text, {String? seen}) {
    final doc = M3uDocument.parseString(text);
    final old = document.entries;
    final byText = <String, List<int>>{};
    final byUrl = <String, List<int>>{};
    for (final (i, e) in old.indexed) {
      if (origins[i] == null) continue;
      (byText[entryText(e)] ??= []).add(i);
      if (streamUrlKey(e.url) case final k?) (byUrl[k] ??= []).add(i);
    }
    final used = <int>{};
    int? take(List<int>? list) {
      for (final i in list ?? const <int>[]) {
        if (used.add(i)) return i;
      }
      return null;
    }

    final entries = doc.entries;
    final next = List<EntryOrigin?>.filled(entries.length, null);
    // First the identical entries, then those with the same stream.
    for (final (j, e) in entries.indexed) {
      if (take(byText[entryText(e)]) case final i?) next[j] = origins[i];
    }
    for (final (j, e) in entries.indexed) {
      if (next[j] != null) continue;
      final k = streamUrlKey(e.url);
      final list = k == null ? null : byUrl[k];
      // Only if the stream is not ambiguous: never attach the wrong entry.
      if (list != null && list.length == 1) {
        if (take(list) case final i?) next[j] = origins[i];
      }
    }
    if (seen != null) {
      final before = M3uDocument.parseString(seen).entries;
      final texts = {for (final e in before) entryText(e)};
      final urls = {for (final e in before) ?streamUrlKey(e.url)};
      // How many more there are now with the same name.
      final more = <String, int>{};
      for (final e in old) {
        more.update(e.title, (n) => n + 1, ifAbsent: () => 1);
      }
      for (final e in before) {
        more.update(e.title, (n) => n - 1, ifAbsent: () => 0);
      }
      for (final (i, e) in old.indexed) {
        final o = origins[i];
        if (o == null ||
            used.contains(i) ||
            more[e.title]! <= 0 ||
            texts.contains(entryText(e)) ||
            urls.contains(streamUrlKey(e.url))) {
          continue;
        }
        // Written as in `syncDerived`.
        known[o.parentId]?.remove('${o.key.ordinal}\u0000${o.key.title}');
      }
    }
    final lost =
        origins.where((o) => o != null).length -
        next.where((o) => o != null).length;
    document.nodes
      ..clear()
      ..addAll(doc.nodes);
    origins
      ..clear()
      ..addAll(next);
    return lost < 0 ? 0 : lost;
  }
}

/// Names of parameters and headers that carry a login.
final _secretParam = RegExp(
  r'token|pass|auth|secret|cookie|sign|api_?key|credential|policy|hdn'
  r'|^(?:user|usr|username|login|pwd|key|sig)$',
  caseSensitive: false,
);

/// The paths of Xtream Codes. `live` is also in those of CDNs
/// (`/live/ch-c5/c5-clr.isml/index.m3u8`): it only counts if a channel number
/// follows, or the free lists would lose channels that work.
final _xtreamLong = RegExp(
  r'^((?:/[^/]+)*?/(?:movie|series|timeshift))/[^/]+/[^/]+(?=/)'
  r'|^((?:/[^/]+)*?/live)/[^/]+/[^/]+(?=/\d+(?:\.\w+)?(?:/|$))',
  caseSensitive: false,
);
final _xtreamShort = RegExp(r'^/[^/]+/[^/]+(?=/\d+(?:\.\w+)?$)');
final _queryParam = RegExp(r'([?&|#;])([^=&?|#;]+)=([^&|#]*)');
final _userInfo = RegExp(r'(://)[^/?#|]+@');
final _address = RegExp(r'^([^?#|]*?://[^/?#|]*)([^?#|]*)');

/// Removes the credentials from an address: user and password before `@`,
/// parameters such as `username=`/`password=`/`token=`, Xtream-style paths
/// (`/live/user/password/…`) and `|Authorization=` headers. `xxx` is left in
/// their place, so you can see where to put them back.
///
/// With [path] false the path is not touched (logos, often
/// `/logos/rai/12.png`). The LG TV has the same function in
/// `tv/webos/service/links.js`: the examples in `test/strip_links.json` apply
/// to both.
String stripCredentials(String url, {bool path = true}) {
  var out = url;
  if (!out.startsWith('udp://@') && !out.startsWith('rtp://@')) {
    out = out.replaceFirstMapped(_userInfo, (m) => m[1]!);
  }
  if (path) {
    out = out.replaceFirstMapped(_address, (m) {
      final fixed = m[2]!.replaceFirstMapped(
        _xtreamLong,
        (x) => '${x[1] ?? x[2]}/xxx/xxx',
      );
      return '${m[1]}'
          '${fixed == m[2] ? fixed.replaceFirst(_xtreamShort, '/xxx/xxx') : fixed}';
    });
  }
  return out.replaceAllMapped(
    _queryParam,
    (m) => _secretParam.hasMatch(m[2]!) ? '${m[1]}${m[2]}=xxx' : m[0]!,
  );
}

final _secretOption = RegExp(
  r'^(#EXTVLCOPT:\s*http-(?:cookies?|password|pwd|user)\s*=).+$',
  caseSensitive: false,
);

/// Copy of [doc] without credentials, and how many channels had one in their
/// address or options (0 = the file is the same as the original).
({M3uDocument document, int secrets}) withoutCredentials(M3uDocument doc) {
  final copy = M3uDocument.parse(doc.toBytes());
  var secrets = 0;
  for (final e in copy.entries) {
    var found = false;
    for (final line in e.lines) {
      if (identical(line, e.extinfLine)) continue;
      final clean = stripCredentials(line.text)
          .replaceFirstMapped(_secretOption, (m) => '${m[1]}xxx');
      if (clean == line.text) continue;
      line.text = clean;
      found = true;
    }
    for (final MapEntry(:key, :value) in e.attributes.entries) {
      if (!value.contains('://')) continue;
      final logo = key.toLowerCase().contains('logo');
      final clean = stripCredentials(value, path: !logo);
      if (clean == value) continue;
      e.setAttribute(key, clean);
      found = true;
    }
    if (found) secrets++;
  }
  for (final MapEntry(:key, :value) in copy.headerAttributes.entries) {
    final clean = stripCredentials(value);
    if (clean == value) continue;
    copy.setHeaderAttribute(key, clean);
    if (secrets == 0) secrets = 1;
  }
  return (document: copy, secrets: secrets);
}

/// Text to export: without credentials, unless [withCredentials]. The original
/// file stays as it is (it works on a copy).
String exportText(M3uDocument doc, {bool withCredentials = false}) =>
    withCredentials ? doc.toText() : withoutCredentials(doc).document.toText();

/// Playlist [sourceId] as seen in Palinsestra: only the visible channels, in
/// the chosen order, with the groups given by the rules, the numbers
/// ([numbers], channel key → number) and the guide matches. All the variants
/// stay, one after another. In each entry only what the user changed changes.
///
/// [groupOrder]: parent group (`pathKey`) → keys of the children to bring to
/// the front.
M3uDocument documentAsSeen(
  ChannelLibrary library,
  String sourceId, {
  Map<String, List<String>> groupOrder = const {},
  Map<String, int> numbers = const {},
}) {
  final out = M3uDocument.empty();
  final norm = library.normalizer;
  final separators = const LibraryRules().groupSeparators;
  var header = const <String, String>{};

  void visit(GroupNode g, List<String> names, List<String> keys) {
    for (final c in g.channels) {
      for (final v in c.variants) {
        if (v.source.id != sourceId) continue;
        header = v.playlistDefaults;
        final e = M3uEntry([
          for (final l in v.entry.lines) M3uLine(l.text, out.eol),
        ], newLineEol: out.eol);
        final own = splitGroupPath(e.group, separators).map(norm.groupKey);
        if (own.join('\n') != keys.join('\n')) {
          e.group = names.isEmpty ? null : names.join(' | ');
        }
        if (numbers[c.key.value] case final n?) {
          e.setAttribute('tvg-chno', '$n');
        }
        if (v.epgLinked) e.setAttribute('tvg-id', v.epgId!);
        out.addEntry(e);
      }
    }
    final left = {for (final c in g.groups) c.key: c};
    for (final c in [
      for (final k in groupOrder[g.pathKey] ?? const <String>[])
        ?left.remove(k),
      ...left.values,
    ]) {
      // The folder of a playlist kept separate is not one of its own groups.
      visit(
        c,
        c.unit == null ? [...names, c.name] : names,
        c.unit == null ? [...keys, c.key] : keys,
      );
    }
  }

  visit(library.root, const [], const []);
  header.forEach(out.setHeaderAttribute);
  return out;
}
