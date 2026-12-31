// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'derived.dart';
import 'duplicates.dart' show streamUrlKey;
import 'editor.dart';

/// Bulk edits and validator of the child editor. Everything goes through
/// [DerivedEditing.editEntry], so it stays surgical and conflicts with the
/// parents close by themselves when a field becomes equal again.

extension DerivedBulk on DerivedState {
  /// Applies [change] (field → value, `null` = remove it) to the entries
  /// [indexes]; returns how many really changed.
  int _editMany(
    Iterable<int> indexes,
    Map<String, String?>? Function(M3uEntry e) change,
  ) {
    var n = 0;
    final entries = document.entries;
    for (final i in indexes.toSet()) {
      if (i < 0 || i >= entries.length) continue;
      final e = entries[i];
      final c = change(e);
      if (c == null) continue;
      final real = {
        for (final MapEntry(:key, :value) in c.entries)
          if (entryField(e, key) != value) key: value,
      };
      if (real.isEmpty) continue;
      editEntry(i, real);
      n++;
    }
    return n;
  }

  /// Puts all the entries [indexes] in group [group] (empty = no group).
  int setGroupOf(Iterable<int> indexes, String? group) {
    final g = (group == null || group.trim().isEmpty) ? null : group.trim();
    return _editMany(indexes, (_) => {'group': g});
  }

  /// Removes [remove] from the beginning of the name (ignoring case) and then
  /// adds [add] if it is not already there.
  int changePrefix(
    Iterable<int> indexes, {
    String remove = '',
    String add = '',
  }) => _editMany(indexes, (e) {
    var t = e.title;
    if (remove.isNotEmpty && t.toLowerCase().startsWith(remove.toLowerCase())) {
      t = t.substring(remove.length).trimLeft();
    }
    if (add.isNotEmpty && !t.toLowerCase().startsWith(add.toLowerCase())) {
      t = '$add$t';
    }
    return t.trim().isEmpty ? null : {'title': t};
  });

  /// Find and replace in field [field] (`title`, `group`, `url` or
  /// `attr:<name>`). With [regex] the replacement accepts `$1`…`$9`. A name or
  /// address that would become empty is not touched.
  int findReplace(
    Iterable<int> indexes, {
    required String field,
    required String find,
    required String replace,
    bool regex = false,
    bool caseSensitive = false,
  }) {
    if (find.isEmpty) {
      throw ArgumentError(tr('Type what to look for', 'Scrivi cosa cercare'));
    }
    final RegExp re;
    try {
      re = RegExp(
        regex ? find : RegExp.escape(find),
        caseSensitive: caseSensitive,
      );
    } on FormatException catch (e) {
      throw ArgumentError(
        tr(
          'Invalid expression: ${e.message}',
          'Espressione non valida: ${e.message}',
        ),
      );
    }
    final required = field == 'title' || field == 'url';
    return _editMany(indexes, (e) {
      final v = entryField(e, field);
      if (v == null || !re.hasMatch(v)) return null;
      final out = regex
          ? v.replaceAllMapped(re, (m) => _expand(replace, m))
          : v.replaceAll(re, replace);
      if (out.trim().isEmpty) return required ? null : {field: null};
      return {field: out};
    });
  }

  /// Writes the chosen `tvg-id`s (entry → guide id).
  int setTvgIds(Map<int, String> ids) {
    var n = 0;
    for (final MapEntry(:key, :value) in ids.entries) {
      n += _editMany([key], (_) => {'attr:tvg-id': value});
    }
    return n;
  }

  /// Moves after `#EXTINF` the properties written before it (only the order:
  /// the text of the lines does not change). Without [indexes], in all entries.
  int fixDirectiveOrder([Iterable<int>? indexes]) {
    final entries = document.entries;
    var n = 0;
    for (final i in indexes ?? [for (var i = 0; i < entries.length; i++) i]) {
      if (i >= 0 && i < entries.length && entries[i].moveOptionsAfterExtinf()) {
        n++;
      }
    }
    return n;
  }

  /// Removes duplicates (same stream), keeping the first of each.
  int removeDuplicates() {
    final dup = {
      for (final i in validateDocument(document))
        if (i.kind == IssueKind.duplicate) i.index!,
    };
    removeEntries(dup);
    return dup.length;
  }

  /// HTTP headers as `#EXTVLCOPT` (read by Kodi and libmpv too): `null` leaves
  /// it as is, empty removes it.
  int setHttpHeaders(
    Iterable<int> indexes, {
    String? userAgent,
    String? referrer,
  }) {
    String? v(String s) => s.trim().isEmpty ? null : s.trim();
    return _editMany(
      indexes,
      (_) => {
        if (userAgent != null) 'vlc:http-user-agent': v(userAgent),
        if (referrer != null) 'vlc:http-referrer': v(referrer),
      },
    );
  }
}

String _expand(String template, Match m) =>
    template.replaceAllMapped(RegExp(r'\$(\d)'), (g) {
      final i = int.parse(g[1]!);
      return i <= m.groupCount ? (m[i] ?? '') : g[0]!;
    });

/// Kinds of problem found by the validator.
enum IssueKind {
  duplicate(('Duplicate', 'Doppione')),
  noGuide(('tvg-id without a guide', 'tvg-id senza guida')),
  badUrl(('Invalid address', 'Indirizzo non valido')),
  directiveOrder(('#KODIPROP before #EXTINF', '#KODIPROP prima di #EXTINF')),
  orphan(('Orphan line', 'Riga orfana'));

  const IssueKind(this._label);
  final (String, String) _label;
  String get label => trPair(_label);
}

/// A problem: [index] is the entry (`null` for orphan lines).
final class EditorIssue {
  const EditorIssue(this.kind, this.index, this.detail);

  final IssueKind kind;
  final int? index;
  final String detail;

  @override
  String toString() => '${kind.label}: $detail';
}

const _schemes = {
  'http', 'https', 'rtmp', 'rtmps', 'rtmpe', 'rtsp', 'rtsps', 'rtp', 'udp', //
  'mms', 'mmsh', 'srt', 'hls', 'plugin', 'file', 'smb', 'ftp', 'sftp',
};

/// True if [url] (without `|...` headers) looks like a playable address.
bool looksPlayable(String url) {
  if (url.isEmpty || url.contains(RegExp(r'\s'))) return false;
  final u = Uri.tryParse(url);
  if (u == null || !_schemes.contains(u.scheme.toLowerCase())) return false;
  return switch (u.scheme.toLowerCase()) {
    'plugin' || 'file' => u.path.isNotEmpty || u.host.isNotEmpty,
    _ => u.host.isNotEmpty,
  };
}

/// Checks a document: duplicates (same stream), `tvg-id`s the guide does not
/// know (only if [guideIds] is given, ignoring case), malformed addresses,
/// `#KODIPROP` before `#EXTINF` and orphan lines.
List<EditorIssue> validateDocument(M3uDocument doc, {Set<String>? guideIds}) {
  final out = <EditorIssue>[];
  final entries = doc.entries;
  final guide = guideIds?.map((s) => s.toLowerCase()).toSet();
  final firstByUrl = <String, int>{};
  // `#KODIPROP` without a channel after it (the others belong to the channel).
  final loose = [
    for (final n in doc.nodes)
      if (n is M3uRawNode && n.line.directiveName == 'KODIPROP') n.line,
  ];
  for (final (i, e) in entries.indexed) {
    final url = e.streamUrl;
    if (!looksPlayable(url)) {
      out.add(EditorIssue(IssueKind.badUrl, i, _short(url)));
    } else if (streamUrlKey(url) case final k?) {
      if (firstByUrl[k] case final j?) {
        out.add(
          EditorIssue(
            IssueKind.duplicate,
            i,
            tr(
              'same stream as “${entries[j].title}” (no. ${j + 1})',
              'stesso stream di «${entries[j].title}» (n. ${j + 1})',
            ),
          ),
        );
      } else {
        firstByUrl[k] = i;
      }
    }
    final id = e.tvgId;
    if (guide != null && id != null && !guide.contains(id.toLowerCase())) {
      out.add(EditorIssue(IssueKind.noGuide, i, id));
    }
    if (e.hasOptionsBeforeExtinf) {
      out.add(
        EditorIssue(
          IssueKind.directiveOrder,
          i,
          tr(
            'it works here and in Kodi, but some players ignore them',
            'qui e in Kodi funziona, ma alcuni lettori le ignorano',
          ),
        ),
      );
    }
  }
  for (final l in loose) {
    out.add(EditorIssue(IssueKind.orphan, null, _short(l.text)));
  }
  for (final l in doc.orphanLines) {
    out.add(EditorIssue(IssueKind.orphan, null, _short(l.text)));
  }
  return out;
}

/// Shortens and removes the part after `?` (it often has credentials).
String _short(String s) {
  final q = s.indexOf('?');
  final t = q < 0 ? s : '${s.substring(0, q)}?…';
  return t.length <= 80 ? t : '${t.substring(0, 79)}…';
}
