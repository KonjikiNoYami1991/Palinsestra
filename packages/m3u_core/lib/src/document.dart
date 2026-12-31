// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'attributes.dart';
import 'codec.dart';
import 'entry.dart';
import 'line.dart';

/// Direttive che descrivono la playlist intera e non un singolo canale.
const _globalDirectives = <String>{
  'EXTM3U',
  'PLAYLIST',
  'EXTENC',
  'EXT-X-VERSION',
  'EXT-X-TARGETDURATION',
  'EXT-X-MEDIA-SEQUENCE',
  'EXT-X-PLAYLIST-TYPE',
  'EXT-X-INDEPENDENT-SEGMENTS',
  'EXT-X-ENDLIST',
};

/// Una playlist M3U/M3U8.
///
/// Garanzia principale: `M3uDocument.parse(bytes).toBytes()` restituisce
/// esattamente `bytes`, qualunque cosa contengano. Le modifiche toccano solo
/// le righe interessate.
class M3uDocument {
  M3uDocument._(this.nodes,
      {required this.hasBom, required this.encoding, required this.eol});

  /// Documento vuoto con intestazione `#EXTM3U`.
  factory M3uDocument.empty({String eol = '\n'}) => M3uDocument._(
        [M3uRawNode(M3uLine('#EXTM3U', eol))],
        hasBom: false,
        encoding: M3uEncoding.utf8,
        eol: eol,
      );

  /// Analizza i byte grezzi di un file.
  factory M3uDocument.parse(List<int> bytes) {
    final decoded = decodeBytes(bytes);
    return _build(decoded.text,
        hasBom: decoded.hasBom, encoding: decoded.encoding);
  }

  /// Analizza testo già decodificato (salvato poi in UTF-8 senza BOM).
  factory M3uDocument.parseString(String text) {
    var t = text;
    var bom = false;
    if (t.startsWith('﻿')) {
      t = t.substring(1);
      bom = true;
    }
    return _build(t, hasBom: bom, encoding: M3uEncoding.utf8);
  }

  static M3uDocument _build(String text,
      {required bool hasBom, required M3uEncoding encoding}) {
    final lines = splitLines(text);
    final eol = _dominantEol(lines);
    final nodes = <M3uNode>[];
    final pending = <M3uLine>[];
    var pendingHasExtinf = false;

    void flushAsRaw() {
      nodes.addAll(pending.map(M3uRawNode.new));
      pending.clear();
      pendingHasExtinf = false;
    }

    for (final line in lines) {
      switch (line.kind) {
        case M3uLineKind.uri:
          pending.add(line);
          nodes.add(M3uEntry(List.of(pending), newLineEol: eol));
          pending.clear();
          pendingHasExtinf = false;
        case M3uLineKind.comment when line.directiveName == 'KODIPROP':
          // Molte liste per Kodi scrivono le proprietà prima di #EXTINF:
          // appartengono comunque al canale che segue.
          pending.add(line);
        case M3uLineKind.blank:
        case M3uLineKind.comment:
          if (pending.isEmpty) {
            nodes.add(M3uRawNode(line));
          } else {
            pending.add(line);
          }
        case M3uLineKind.directive:
          final name = line.directiveName!;
          if (_globalDirectives.contains(name)) {
            flushAsRaw();
            nodes.add(M3uRawNode(line));
          } else if (name == 'EXTINF') {
            // Un secondo #EXTINF senza URL: il precedente era orfano.
            if (pendingHasExtinf) flushAsRaw();
            pending.add(line);
            pendingHasExtinf = true;
          } else {
            pending.add(line);
          }
      }
    }
    flushAsRaw();
    return M3uDocument._(nodes, hasBom: hasBom, encoding: encoding, eol: eol);
  }

  /// Tutti i nodi nell'ordine del file.
  final List<M3uNode> nodes;

  /// `true` se il file iniziava con il BOM UTF-8.
  bool hasBom;

  /// Codifica rilevata; viene mantenuta al salvataggio.
  M3uEncoding encoding;

  /// Terminatore di riga prevalente, usato per le righe nuove.
  String eol;

  // ---------------------------------------------------------------- reading

  /// Solo i canali.
  List<M3uEntry> get entries => nodes.whereType<M3uEntry>().toList();

  /// Prima riga `#EXTM3U`, se presente.
  M3uRawNode? get header {
    for (final n in nodes) {
      if (n is M3uRawNode && n.isHeader) return n;
    }
    return null;
  }

  ParsedDirective? _parseHeader() {
    final h = header;
    if (h == null) return null;
    final t = h.line.text;
    final idx = t.toUpperCase().indexOf('EXTM3U') + 'EXTM3U'.length;
    return parseDirectiveBody(t, idx, readDuration: false, hasTitle: false);
  }

  /// Attributi dell'intestazione (es. `x-tvg-url`, `catchup`).
  Map<String, String> get headerAttributes {
    final p = _parseHeader();
    if (p == null) return const {};
    return {
      for (final a in p.attributes)
        if (a.value != null) a.key: a.value!,
    };
  }

  /// URL delle guide EPG dichiarati in `url-tvg` / `x-tvg-url`.
  List<String> get epgUrls {
    final attrs = headerAttributes;
    final out = <String>[];
    for (final e in attrs.entries) {
      final k = e.key.toLowerCase();
      if (k == 'url-tvg' || k == 'x-tvg-url') {
        out.addAll(
            e.value.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty));
      }
    }
    return out;
  }

  /// Righe di direttiva rimaste senza URL (utile per il validatore).
  List<M3uLine> get orphanLines => [
        for (final n in nodes)
          if (n is M3uRawNode &&
              n.line.kind == M3uLineKind.directive &&
              !_globalDirectives.contains(n.line.directiveName))
            n.line,
      ];

  // -------------------------------------------------------------- modifica

  void setHeaderAttribute(String key, String value) {
    var h = header;
    if (h == null) {
      h = M3uRawNode(M3uLine('#EXTM3U', eol));
      nodes.insert(0, h);
    }
    h.line.text = setAttributeIn(h.line.text, _parseHeader()!, key, value);
  }

  void removeHeaderAttribute(String key) {
    final h = header;
    final p = _parseHeader();
    if (h == null || p == null) return;
    h.line.text = removeAttributeIn(h.line.text, p, key);
  }

  /// Aggiunge un canale in fondo (o in posizione [index] tra i canali).
  void addEntry(M3uEntry entry, {int? index}) {
    entry.newLineEol = eol;
    // Un canale spostato dal fondo del file potrebbe non avere l'a capo
    // finale: senza, si fonderebbe con la riga successiva.
    for (final l in entry.lines) {
      if (l.eol.isEmpty) l.eol = eol;
    }
    if (index == null) {
      _ensureTrailingEol();
      nodes.add(entry);
      return;
    }
    final list = entries;
    if (index >= list.length) {
      addEntry(entry);
    } else {
      nodes.insert(nodes.indexOf(list[index]), entry);
    }
  }

  bool removeEntry(M3uEntry entry) => nodes.remove(entry);

  /// Sposta un canale nella posizione [newIndex] tra i canali.
  void moveEntry(M3uEntry entry, int newIndex) {
    if (!nodes.remove(entry)) {
      throw ArgumentError('Il canale non appartiene a questo documento');
    }
    addEntry(entry, index: newIndex);
  }

  void _ensureTrailingEol() {
    for (var i = nodes.length - 1; i >= 0; i--) {
      final ls = nodes[i].lines;
      if (ls.isEmpty) continue;
      if (ls.last.eol.isEmpty) ls.last.eol = eol;
      return;
    }
  }

  // -------------------------------------------------------------- writing

  /// Testo completo, senza BOM.
  String toText() {
    final sb = StringBuffer();
    for (final n in nodes) {
      for (final l in n.lines) {
        sb
          ..write(l.text)
          ..write(l.eol);
      }
    }
    return sb.toString();
  }

  /// Byte del file. Se il documento è Latin-1 ma ora contiene caratteri non
  /// rappresentabili, passa a UTF-8 (solo in quel caso i byte cambiano).
  List<int> toBytes() {
    final text = toText();
    if (encoding == M3uEncoding.latin1 && !isLatin1Encodable(text)) {
      encoding = M3uEncoding.utf8;
    }
    return encodeText(text, hasBom: hasBom, encoding: encoding);
  }

  static String _dominantEol(List<M3uLine> lines) {
    final counts = <String, int>{};
    for (final l in lines) {
      if (l.eol.isNotEmpty) counts[l.eol] = (counts[l.eol] ?? 0) + 1;
    }
    if (counts.isEmpty) return '\n';
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }
}
