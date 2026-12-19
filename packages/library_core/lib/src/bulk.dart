// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';
import 'duplicates.dart' show streamUrlKey;
import 'editor.dart';

/// Modifiche in massa e validatore dell'editor delle figlie. Tutto passa da
/// [DerivedEditing.editEntry], quindi resta chirurgico e i conflitti con le
/// madri si chiudono da soli quando un campo torna uguale.

extension DerivedBulk on DerivedState {
  /// Applica [change] (campo → valore, `null` = toglilo) alle voci
  /// [indexes]; restituisce quante sono cambiate davvero.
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

  /// Mette tutte le voci [indexes] nel gruppo [group] (vuoto = senza gruppo).
  int setGroupOf(Iterable<int> indexes, String? group) {
    final g = (group == null || group.trim().isEmpty) ? null : group.trim();
    return _editMany(indexes, (_) => {'group': g});
  }

  /// Toglie [remove] dall'inizio del nome (senza badare alle maiuscole) e
  /// poi aggiunge [add] se non c'è già.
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

  /// Trova e sostituisci nel campo [field] (`title`, `group`, `url` o
  /// `attr:<nome>`). Con [regex] la sostituzione accetta `$1`…`$9`. Un nome
  /// o un indirizzo che diventerebbe vuoto non si tocca.
  int findReplace(
    Iterable<int> indexes, {
    required String field,
    required String find,
    required String replace,
    bool regex = false,
    bool caseSensitive = false,
  }) {
    if (find.isEmpty) throw ArgumentError('Scrivi cosa cercare');
    final RegExp re;
    try {
      re = RegExp(
        regex ? find : RegExp.escape(find),
        caseSensitive: caseSensitive,
      );
    } on FormatException catch (e) {
      throw ArgumentError('Espressione non valida: ${e.message}');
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

  /// Scrive i `tvg-id` scelti (voce → id della guida).
  int setTvgIds(Map<int, String> ids) {
    var n = 0;
    for (final MapEntry(:key, :value) in ids.entries) {
      n += _editMany([key], (_) => {'attr:tvg-id': value});
    }
    return n;
  }

  /// Sposta dopo `#EXTINF` le proprietà scritte prima (solo l'ordine: il
  /// testo delle righe non cambia). Senza [indexes], in tutte le voci.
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

  /// Toglie i doppioni (stesso stream), tenendo il primo di ognuno.
  int removeDuplicates() {
    final dup = {
      for (final i in validateDocument(document))
        if (i.kind == IssueKind.duplicate) i.index!,
    };
    removeEntries(dup);
    return dup.length;
  }

  /// Header HTTP come `#EXTVLCOPT` (letti anche da Kodi e libmpv): `null`
  /// lascia com'è, vuoto toglie.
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

/// Tipi di problema trovati dal validatore.
enum IssueKind {
  duplicate('Doppione'),
  noGuide('tvg-id senza guida'),
  badUrl('Indirizzo non valido'),
  directiveOrder('#KODIPROP prima di #EXTINF'),
  orphan('Riga orfana');

  const IssueKind(this.label);
  final String label;
}

/// Un problema: [index] è la voce (`null` per le righe orfane).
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

/// Vero se [url] (senza header `|...`) sembra un indirizzo riproducibile.
bool looksPlayable(String url) {
  if (url.isEmpty || url.contains(RegExp(r'\s'))) return false;
  final u = Uri.tryParse(url);
  if (u == null || !_schemes.contains(u.scheme.toLowerCase())) return false;
  return switch (u.scheme.toLowerCase()) {
    'plugin' || 'file' => u.path.isNotEmpty || u.host.isNotEmpty,
    _ => u.host.isNotEmpty,
  };
}

/// Controlla un documento: doppioni (stesso stream), `tvg-id` che la guida
/// non conosce (solo se [guideIds] è dato, senza badare alle maiuscole),
/// indirizzi malformati, `#KODIPROP` prima di `#EXTINF` e righe orfane.
List<EditorIssue> validateDocument(M3uDocument doc, {Set<String>? guideIds}) {
  final out = <EditorIssue>[];
  final entries = doc.entries;
  final guide = guideIds?.map((s) => s.toLowerCase()).toSet();
  final firstByUrl = <String, int>{};
  // `#KODIPROP` senza un canale dopo (gli altri appartengono al canale).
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
            'stesso stream di «${entries[j].title}» (n. ${j + 1})',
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
          'qui e in Kodi funziona, ma alcuni lettori le ignorano',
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

/// Accorcia e toglie la parte dopo `?` (spesso ci sono credenziali).
String _short(String s) {
  final q = s.indexOf('?');
  final t = q < 0 ? s : '${s.substring(0, q)}?…';
  return t.length <= 80 ? t : '${t.substring(0, 79)}…';
}
