// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'attributes.dart';
import 'line.dart';

/// Attributi `#EXTINF` noti. Tutto il resto finisce in
/// [M3uEntry.unknownAttributes], ma resta leggibile e modificabile.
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

/// Elemento di primo livello di un documento.
sealed class M3uNode {
  /// Tutte le righe del nodo, nell'ordine originale.
  List<M3uLine> get lines;
}

/// Riga "sciolta" che non appartiene a nessun canale: intestazione,
/// commenti, righe vuote, direttive globali o righe orfane.
class M3uRawNode extends M3uNode {
  M3uRawNode(this.line);

  final M3uLine line;

  @override
  List<M3uLine> get lines => [line];

  bool get isHeader => line.directiveName == 'EXTM3U';
}

/// Una direttiva dentro un canale (es. `#KODIPROP:inputstream=...`).
class M3uDirective {
  const M3uDirective(this.name, this.value, this.line);

  final String name;
  final String? value;
  final M3uLine line;
}

/// Un canale: le righe di direttiva che lo precedono più la riga dell'URL.
class M3uEntry extends M3uNode {
  M3uEntry(this._lines, {this.newLineEol = '\n'})
      : assert(_lines.isNotEmpty && _lines.last.kind == M3uLineKind.uri);

  /// Crea un nuovo canale da zero.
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

  /// Terminatore usato per le righe aggiunte durante le modifiche.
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

  /// Durata grezza (`-1` per i canali live).
  String? get duration => _parseExtinf()?.duration;

  /// Cambia solo il token della durata (es. `-1` → `3600`); il resto della
  /// riga resta identico. Con `null` la durata viene tolta.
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
      // `#EXTINF` senza due punti: si aggiungono, il resto è il titolo.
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
      // Toglie la durata e gli spazi che la separavano dagli attributi.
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

  /// Titolo visualizzato; se manca, si usa `tvg-name` o l'URL.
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

  /// Attributi in ordine, con le chiavi originali.
  Map<String, String> get attributes {
    final p = _parseExtinf();
    if (p == null) return const {};
    return {
      for (final a in p.attributes)
        if (a.value != null) a.key: a.value!,
    };
  }

  /// Attributi non riconosciuti: novità dei provider, preservate intatte.
  Map<String, String> get unknownAttributes => {
        for (final e in attributes.entries)
          if (!knownAttributeKeys.contains(e.key.toLowerCase())) e.key: e.value,
      };

  /// Valore di un attributo (chiave senza distinzione maiuscole/minuscole).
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

  // ----------------------------------------------------------------- gruppo

  M3uLine? get _extgrpLine {
    for (final l in _lines) {
      if (l.directiveName == 'EXTGRP') return l;
    }
    return null;
  }

  /// Gruppo: `group-title`, oppure `#EXTGRP` se l'attributo manca.
  String? get group =>
      _nonEmpty(attribute('group-title')) ??
      _nonEmpty(_extgrpLine?.directiveValue?.trim());

  /// Aggiorna il gruppo mantenendo coerenti `group-title` e `#EXTGRP`.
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

  /// Riga URL così com'è (header `|...` inclusi).
  String get url => urlLine.text.trim();

  set url(String value) => urlLine.text = value;

  /// URL senza gli header in stile Kodi (`url|User-Agent=...`).
  String get streamUrl {
    final u = url;
    final pipe = u.indexOf('|');
    return pipe < 0 ? u : u.substring(0, pipe);
  }

  /// `true` per i link `plugin://` di Kodi (es. WorldLiveTV).
  bool get isPluginUrl => streamUrl.toLowerCase().startsWith('plugin://');

  /// Header HTTP: da `#EXTVLCOPT` e dal suffisso `|` dell'URL (che vince).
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

  // ------------------------------------------------------------- direttive

  /// Tutte le direttive del canale, note e sconosciute.
  List<M3uDirective> get directives => [
        for (final l in _lines)
          if (l.directiveName != null)
            M3uDirective(l.directiveName!, l.directiveValue, l),
      ];

  /// Vero se qualche `#KODIPROP`/`#EXTVLCOPT` sta prima di `#EXTINF`
  /// (valido per Kodi e per questo lettore, ma non per tutti).
  bool get hasOptionsBeforeExtinf {
    final ext = _lines.indexWhere((l) => l.directiveName == 'EXTINF');
    return ext > 0 && _lines.take(ext).any(_isOption);
  }

  /// Sposta subito dopo `#EXTINF` le proprietà scritte prima, nello stesso
  /// ordine e senza cambiarne il testo. Restituisce vero se ha spostato.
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
