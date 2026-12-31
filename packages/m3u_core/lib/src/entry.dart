// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'attributes.dart';
import 'line.dart';

/// Known `#EXTINF` attributes. Everything else ends up in
/// [M3uEntry.unknownAttributes], but stays readable and editable.
const knownAttributeKeys = <String>{
  'tvg-id',
  'tvg-name',
  'tvg-logo',
  'tvg-chno',
  'tvg-shift',
  'tvg-language',
  'tvg-country',
  'tvg-url',
  'tvg-rec',
  'tvg-type',
  'group-title',
  'channel-id',
  'channel-number',
  'catchup',
  'catchup-source',
  'catchup-days',
  'catchup-correction',
  'timeshift',
  'radio',
  'parent-code',
  'audio-track',
  'user-agent',
  'http-referrer',
  'http-user-agent',
};

/// Top-level element of a document.
sealed class M3uNode {
  /// All the lines of the node, in the original order.
  List<M3uLine> get lines;
}

/// "Loose" line that belongs to no channel: header, comments, empty lines,
/// global directives or orphan lines.
class M3uRawNode extends M3uNode {
  M3uRawNode(this.line);

  final M3uLine line;

  @override
  List<M3uLine> get lines => [line];

  bool get isHeader => line.directiveName == 'EXTM3U';
}

/// A directive inside a channel (e.g. `#KODIPROP:inputstream=...`).
class M3uDirective {
  const M3uDirective(this.name, this.value, this.line);

  final String name;
  final String? value;
  final M3uLine line;
}

/// A channel: the directive lines before it plus the URL line.
class M3uEntry extends M3uNode {
  M3uEntry(this._lines, {this.newLineEol = '\n'})
      : assert(_lines.isNotEmpty && _lines.last.kind == M3uLineKind.uri);

  /// Creates a new channel from scratch.
  factory M3uEntry.create({
    required String title,
    required String url,
    Map<String, String> attributes = const {},
    String eol = '\n',
  }) {
    final attrs = attributes.entries
        .map((e) => ' ${renderAttribute(e.key, e.value, '"')}');
    return M3uEntry([
      M3uLine('#EXTINF:-1${attrs.join()},$title', eol),
      M3uLine(url, eol),
    ], newLineEol: eol);
  }

  final List<M3uLine> _lines;

  /// Terminator used for the lines added while editing.
  String newLineEol;

  @override
  List<M3uLine> get lines => List.unmodifiable(_lines);

  M3uLine get urlLine => _lines.last;

  M3uLine? get extinfLine {
    for (final l in _lines) {
      if (l.directiveName == 'EXTINF') return l;
    }
    return null;
  }

  // ---------------------------------------------------------------- EXTINF

  ParsedDirective? _parseExtinf() {
    final l = extinfLine;
    if (l == null) return null;
    final colon = l.text.indexOf(':');
    if (colon < 0) {
      return ParsedDirective(
          duration: null, attributes: const [], titleSeparator: null);
    }
    return parseDirectiveBody(l.text, colon + 1,
        readDuration: true, hasTitle: true);
  }

  M3uLine _ensureExtinf() {
    final existing = extinfLine;
    if (existing != null) return existing;
    final line = M3uLine('#EXTINF:-1,', newLineEol);
    _lines.insert(0, line);
    return line;
  }

  /// Raw duration (`-1` for live channels).
  String? get duration => _parseExtinf()?.duration;

  /// Changes only the duration token (e.g. `-1` → `3600`); the rest of the line
  /// stays identical. With `null` the duration is removed.
  set duration(String? value) {
    if (value != null &&
        (value.isEmpty ||
            value.contains(RegExp(r'[\s,="]')) ||
            value.contains("'"))) {
      throw ArgumentError.value(value, 'duration', 'durata non valida');
    }
    final l = _ensureExtinf();
    final colon = l.text.indexOf(':');
    if (colon < 0) {
      if (value == null) return;
      // `#EXTINF` without a colon: it is added, the rest is the title.
      const n = '#EXTINF'.length;
      l.text = '${l.text.substring(0, n)}:$value,${l.text.substring(n)}';
      return;
    }
    var start = colon + 1;
    while (start < l.text.length &&
        (l.text.codeUnitAt(start) == 0x20 ||
            l.text.codeUnitAt(start) == 0x09)) {
      start++;
    }
    final old = _parseExtinf()!.duration;
    if (old != null) {
      final end = start + old.length;
      if (value != null) {
        l.text = l.text.replaceRange(start, end, value);
        return;
      }
      // Removes the duration and the spaces that separated it from the
      // attributes.
      var after = end;
      while (after < l.text.length &&
          (l.text.codeUnitAt(after) == 0x20 ||
              l.text.codeUnitAt(after) == 0x09)) {
        after++;
      }
      l.text = l.text.replaceRange(colon + 1, after, '');
      return;
    }
    if (value == null) return;
    final next = start < l.text.length ? l.text[start] : '';
    l.text = l.text.replaceRange(
        start, start, next.isEmpty || next == ',' ? value : '$value ');
  }

  /// Displayed title; if missing, `tvg-name` or the URL is used.
  String get title {
    final l = extinfLine;
    final p = _parseExtinf();
    final sep = p?.titleSeparator;
    if (l != null && sep != null) {
      final t = l.text.substring(sep + 1).trim();
      if (t.isNotEmpty) return t;
    }
    return attribute('tvg-name') ?? streamUrl;
  }

  set title(String value) {
    final l = _ensureExtinf();
    final sep = _parseExtinf()!.titleSeparator;
    l.text = sep == null
        ? '${l.text},$value'
        : l.text.replaceRange(sep + 1, l.text.length, value);
  }

  /// Attributes in order, with the original keys.
  Map<String, String> get attributes {
    final p = _parseExtinf();
    if (p == null) return const {};
    return {
      for (final a in p.attributes)
        if (a.value != null) a.key: a.value!,
    };
  }

  /// Unrecognised attributes: providers' novelties, preserved intact.
  Map<String, String> get unknownAttributes => {
        for (final e in attributes.entries)
          if (!knownAttributeKeys.contains(e.key.toLowerCase())) e.key: e.value,
      };

  /// Value of an attribute (case-insensitive key).
  String? attribute(String key) => _parseExtinf()?.find(key)?.value;

  void setAttribute(String key, String value) {
    final l = _ensureExtinf();
    l.text = setAttributeIn(l.text, _parseExtinf()!, key, value);
  }

  void removeAttribute(String key) {
    final l = extinfLine;
    final p = _parseExtinf();
    if (l == null || p == null) return;
    l.text = removeAttributeIn(l.text, p, key);
  }

  String? get tvgId => _nonEmpty(attribute('tvg-id'));
  String? get tvgName => _nonEmpty(attribute('tvg-name'));
  String? get tvgLogo => _nonEmpty(attribute('tvg-logo'));
  String? get tvgChno => _nonEmpty(attribute('tvg-chno'));

  // ------------------------------------------------------------------ group

  M3uLine? get _extgrpLine {
    for (final l in _lines) {
      if (l.directiveName == 'EXTGRP') return l;
    }
    return null;
  }

  /// Group: `group-title`, or `#EXTGRP` if the attribute is missing.
  String? get group =>
      _nonEmpty(attribute('group-title')) ??
      _nonEmpty(_extgrpLine?.directiveValue?.trim());

  /// Updates the group keeping `group-title` and `#EXTGRP` consistent.
  set group(String? value) {
    final grp = _extgrpLine;
    if (value == null) {
      removeAttribute('group-title');
      if (grp != null) _lines.remove(grp);
      return;
    }
    if (grp != null) grp.text = '#EXTGRP:$value';
    if (grp == null || attribute('group-title') != null) {
      setAttribute('group-title', value);
    }
  }

  // -------------------------------------------------------------------- URL

  /// URL line as it is (`|...` headers included).
  String get url => urlLine.text.trim();

  set url(String value) => urlLine.text = value;

  /// URL without the Kodi-style headers (`url|User-Agent=...`).
  String get streamUrl {
    final u = url;
    final pipe = u.indexOf('|');
    return pipe < 0 ? u : u.substring(0, pipe);
  }

  /// `true` for Kodi's `plugin://` links (e.g. WorldLiveTV).
  bool get isPluginUrl => streamUrl.toLowerCase().startsWith('plugin://');

  /// HTTP headers: from `#EXTVLCOPT` and from the URL's `|` suffix (which
  /// wins).
  Map<String, String> get httpHeaders {
    final headers = <String, String>{};
    final vlc = vlcOptions;
    final ua = vlc['http-user-agent'];
    final ref = vlc['http-referrer'] ?? vlc['http-referer'];
    if (ua != null) headers['User-Agent'] = ua;
    if (ref != null) headers['Referer'] = ref;

    final u = url;
    final pipe = u.indexOf('|');
    if (pipe >= 0) {
      for (final part in u.substring(pipe + 1).split('&')) {
        final eq = part.indexOf('=');
        if (eq <= 0) continue;
        headers[_decode(part.substring(0, eq))] =
            _decode(part.substring(eq + 1));
      }
    }
    return headers;
  }

  // ------------------------------------------------------------ directives

  /// All the channel's directives, known and unknown.
  List<M3uDirective> get directives => [
        for (final l in _lines)
          if (l.directiveName != null)
            M3uDirective(l.directiveName!, l.directiveValue, l),
      ];

  /// True if any `#KODIPROP`/`#EXTVLCOPT` is before `#EXTINF` (valid for Kodi
  /// and for this player, but not for all).
  bool get hasOptionsBeforeExtinf {
    final ext = _lines.indexWhere((l) => l.directiveName == 'EXTINF');
    return ext > 0 && _lines.take(ext).any(_isOption);
  }

  /// Moves right after `#EXTINF` the properties written before it, in the same
  /// order and without changing their text. Returns true if it moved any.
  bool moveOptionsAfterExtinf() {
    if (!hasOptionsBeforeExtinf) return false;
    final ext = extinfLine!;
    final moved = [
      for (final l in _lines.take(_lines.indexOf(ext)))
        if (_isOption(l)) l,
    ];
    _lines.removeWhere(moved.contains);
    _lines.insertAll(_lines.indexOf(ext) + 1, moved);
    return true;
  }

  static bool _isOption(M3uLine l) =>
      l.directiveName == 'KODIPROP' || l.directiveName == 'EXTVLCOPT';

  Map<String, String> get kodiProps => _keyValues('KODIPROP');
  Map<String, String> get vlcOptions => _keyValues('EXTVLCOPT');

  void setKodiProp(String key, String value) =>
      _setKeyValue('KODIPROP', key, value);
  void removeKodiProp(String key) => _removeKeyValue('KODIPROP', key);
  void setVlcOption(String key, String value) =>
      _setKeyValue('EXTVLCOPT', key, value);
  void removeVlcOption(String key) => _removeKeyValue('EXTVLCOPT', key);

  Map<String, String> _keyValues(String directive) {
    final out = <String, String>{};
    for (final l in _lines) {
      if (l.directiveName != directive) continue;
      final kv = _splitKv(l.directiveValue);
      if (kv != null) out[kv.$1] = kv.$2;
    }
    return out;
  }

  M3uLine? _findKv(String directive, String key) {
    for (final l in _lines) {
      if (l.directiveName != directive) continue;
      if (_splitKv(l.directiveValue)?.$1 == key) return l;
    }
    return null;
  }

  void _setKeyValue(String directive, String key, String value) {
    final text = '#$directive:$key=$value';
    final existing = _findKv(directive, key);
    if (existing != null) {
      existing.text = text;
    } else {
      _lines.insert(_lines.length - 1, M3uLine(text, newLineEol));
    }
  }

  void _removeKeyValue(String directive, String key) {
    final existing = _findKv(directive, key);
    if (existing != null) _lines.remove(existing);
  }

  @override
  String toString() => 'M3uEntry($title, $url)';
}

(String, String)? _splitKv(String? v) {
  if (v == null) return null;
  final eq = v.indexOf('=');
  if (eq <= 0) return null;
  return (v.substring(0, eq).trim(), v.substring(eq + 1).trim());
}

String? _nonEmpty(String? s) => (s == null || s.trim().isEmpty) ? null : s;

String _decode(String s) {
  try {
    return Uri.decodeComponent(s);
  } on ArgumentError {
    return s;
  } on FormatException {
    return s;
  }
}
