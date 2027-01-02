// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'attributes.dart';
import 'codec.dart';
import 'entry.dart';
import 'line.dart';

/// Directives that describe the whole playlist and not a single channel.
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

/// An M3U/M3U8 playlist.
///
/// Main guarantee: `M3uDocument.parse(bytes).toBytes()` returns exactly
/// `bytes`, whatever they contain. Edits only touch the lines concerned.
class M3uDocument {
  M3uDocument._(this.nodes,
      {required this.hasBom, required this.encoding, required this.eol});

  /// Empty document with an `#EXTM3U` header.
  factory M3uDocument.empty({String eol = '\n'}) => M3uDocument._(
        [M3uRawNode(M3uLine('#EXTM3U', eol))],
        hasBom: false,
        encoding: M3uEncoding.utf8,
        eol: eol,
      );

  /// Parses the raw bytes of a file.
  factory M3uDocument.parse(List<int> bytes) {
    final decoded = decodeBytes(bytes);
    return _build(decoded.text,
        hasBom: decoded.hasBom, encoding: decoded.encoding);
  }

  /// Parses already decoded text (then saved in UTF-8 without BOM).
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
          // Many lists for Kodi write the properties before #EXTINF:
          // they still belong to the channel that follows.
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
            // A second #EXTINF without a URL: the previous one was an orphan.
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

  /// All the nodes in file order.
  final List<M3uNode> nodes;

  /// `true` if the file began with the UTF-8 BOM.
  bool hasBom;

  /// Detected encoding; it is kept when saving.
  M3uEncoding encoding;

  /// Prevailing line terminator, used for new lines.
  String eol;

  // ---------------------------------------------------------------- reading

  /// Channels only.
  List<M3uEntry> get entries => nodes.whereType<M3uEntry>().toList();

  /// First `#EXTM3U` line, if present.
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

  /// Attributes of the header (e.g. `x-tvg-url`, `catchup`).
  Map<String, String> get headerAttributes {
    final p = _parseHeader();
    if (p == null) return const {};
    return {
      for (final a in p.attributes)
        if (a.value != null) a.key: a.value!,
    };
  }

  /// URLs of the EPG guides declared in `url-tvg` / `x-tvg-url`.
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

  /// Directive lines left without a URL (useful for the validator).
  List<M3uLine> get orphanLines => [
        for (final n in nodes)
          if (n is M3uRawNode &&
              n.line.kind == M3uLineKind.directive &&
              !_globalDirectives.contains(n.line.directiveName))
            n.line,
      ];

  // --------------------------------------------------------------- editing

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

  /// Line breaks of this file for a channel that is about to enter it. One moved
  /// from the end of a file may lack the final one: without it, it would merge
  /// with the next line.
  void _prepare(M3uEntry entry) {
    entry.newLineEol = eol;
    for (final l in entry.lines) {
      if (l.eol.isEmpty) l.eol = eol;
    }
  }

  /// Adds a channel at the end (or at position [index] among the channels).
  void addEntry(M3uEntry entry, {int? index}) {
    _prepare(entry);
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

  /// Adds several channels together, in the given order, at the end (or from
  /// position [index] among the channels): the place is looked up only once.
  void addEntries(List<M3uEntry> added, {int? index}) {
    if (added.isEmpty) return;
    final list = index == null ? const <M3uEntry>[] : entries;
    if (index == null || index >= list.length) {
      for (final e in added) {
        addEntry(e);
      }
      return;
    }
    for (final e in added) {
      _prepare(e);
    }
    nodes.insertAll(nodes.indexOf(list[index]), added);
  }

  bool removeEntry(M3uEntry entry) => nodes.remove(entry);

  /// Removes several channels together.
  void removeEntries(Iterable<M3uEntry> removed) {
    final gone = Set<M3uNode>.identity()..addAll(removed);
    if (gone.isNotEmpty) nodes.removeWhere(gone.contains);
  }

  /// Moves a channel to position [newIndex] among the channels.
  void moveEntry(M3uEntry entry, int newIndex) {
    if (!nodes.remove(entry)) {
      throw ArgumentError('The channel does not belong to this document');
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

  /// Full text, without BOM.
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

  /// Bytes of the file. If the document is Latin-1 but now contains characters
  /// that cannot be represented, it switches to UTF-8 (only in that case do the
  /// bytes change).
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
