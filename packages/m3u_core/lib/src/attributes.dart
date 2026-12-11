// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Un attributo `chiave=valore` trovato in una riga `#EXTINF` o `#EXTM3U`,
/// con le posizioni esatte nel testo per poterlo modificare chirurgicamente.
class AttributeToken {
  const AttributeToken({
    required this.key,
    required this.value,
    required this.start,
    required this.end,
    required this.quote,
    required this.terminated,
  });

  /// Chiave con la grafia originale (es. `tvg-ID`).
  final String key;

  /// Valore senza virgolette; `null` per una parola senza `=`.
  final String? value;

  /// Inizio (incluso) e fine (esclusa) dell'intero token nel testo della riga.
  final int start;
  final int end;

  /// Carattere di virgolette usato (`"`, `'`) o stringa vuota.
  final String quote;

  /// `false` se le virgolette aperte non vengono mai chiuse.
  final bool terminated;
}

/// Risultato dell'analisi del corpo di una direttiva.
class ParsedDirective {
  ParsedDirective({
    required this.duration,
    required this.attributes,
    required this.titleSeparator,
  });

  /// Durata grezza di `#EXTINF` (es. `-1`), se presente.
  final String? duration;

  final List<AttributeToken> attributes;

  /// Indice della virgola che separa gli attributi dal titolo, o `null`.
  final int? titleSeparator;

  AttributeToken? find(String key) {
    final k = key.toLowerCase();
    for (final a in attributes) {
      if (a.value != null && a.key.toLowerCase() == k) return a;
    }
    return null;
  }
}

bool _isWs(int c) => c == 0x20 || c == 0x09;

/// Analizza in modo tollerante gli attributi a partire da [from].
///
/// Gestisce virgolette doppie, singole o assenti, virgolette non chiuse,
/// attributi attaccati (`a="1"b="2"`), virgole dentro le virgolette.
/// Con [hasTitle] la prima virgola fuori dalle virgolette separa il titolo.
ParsedDirective parseDirectiveBody(
  String s,
  int from, {
  required bool readDuration,
  required bool hasTitle,
}) {
  final n = s.length;
  var i = from;
  String? duration;
  final attrs = <AttributeToken>[];
  int? sep;

  void skipWs() {
    while (i < n && _isWs(s.codeUnitAt(i))) {
      i++;
    }
  }

  bool isStop(int c) => _isWs(c) || (hasTitle && c == 0x2C /* , */);

  skipWs();
  if (readDuration) {
    final start = i;
    while (i < n && !isStop(s.codeUnitAt(i))) {
      i++;
    }
    final token = s.substring(start, i);
    if (token.contains('=')) {
      i = start; // nessuna durata: è già un attributo
    } else if (token.isNotEmpty) {
      duration = token;
    }
  }

  while (true) {
    skipWs();
    if (i >= n) break;
    final c = s.codeUnitAt(i);
    if (hasTitle && c == 0x2C) {
      sep = i;
      break;
    }

    final keyStart = i;
    while (i < n) {
      final k = s.codeUnitAt(i);
      if (isStop(k) || k == 0x3D /* = */) break;
      i++;
    }
    final key = s.substring(keyStart, i);

    if (i < n && s.codeUnitAt(i) == 0x3D) {
      i++; // salta '='
      if (i < n && (s[i] == '"' || s[i] == "'")) {
        final q = s[i];
        final vs = i + 1;
        final close = s.indexOf(q, vs);
        if (close < 0) {
          // Virgolette mai chiuse: il valore arriva fino alla virgola del
          // titolo (se prevista) o a fine riga.
          final comma = hasTitle ? s.indexOf(',', vs) : -1;
          final ve = comma < 0 ? n : comma;
          attrs.add(AttributeToken(
            key: key,
            value: s.substring(vs, ve),
            start: keyStart,
            end: ve,
            quote: q,
            terminated: false,
          ));
          i = ve;
        } else {
          attrs.add(AttributeToken(
            key: key,
            value: s.substring(vs, close),
            start: keyStart,
            end: close + 1,
            quote: q,
            terminated: true,
          ));
          i = close + 1;
        }
      } else {
        final vs = i;
        while (i < n && !isStop(s.codeUnitAt(i))) {
          i++;
        }
        attrs.add(AttributeToken(
          key: key,
          value: s.substring(vs, i),
          start: keyStart,
          end: i,
          quote: '',
          terminated: true,
        ));
      }
    } else if (key.isNotEmpty) {
      attrs.add(AttributeToken(
        key: key,
        value: null,
        start: keyStart,
        end: i,
        quote: '',
        terminated: true,
      ));
    } else {
      i++; // sicurezza: avanza sempre
    }
  }

  return ParsedDirective(
    duration: duration,
    attributes: attrs,
    titleSeparator: sep,
  );
}

/// Restituisce [s] con l'attributo [key] impostato a [value], toccando solo
/// il token interessato. Se manca, viene aggiunto prima del titolo.
String setAttributeIn(
    String s, ParsedDirective parsed, String key, String value) {
  final existing = parsed.find(key);
  if (existing != null) {
    final rendered = renderAttribute(existing.key, value, existing.quote);
    return s.replaceRange(existing.start, existing.end, rendered);
  }
  final pos = parsed.titleSeparator ?? s.length;
  final before = pos > 0 ? s.codeUnitAt(pos - 1) : 0x20;
  final rendered = renderAttribute(key, value, '"');
  final insertion = _isWs(before) ? '$rendered ' : ' $rendered';
  return s.replaceRange(pos, pos, insertion);
}

/// Restituisce [s] senza l'attributo [key] (e senza lo spazio che lo precede).
String removeAttributeIn(String s, ParsedDirective parsed, String key) {
  final existing = parsed.find(key);
  if (existing == null) return s;
  var start = existing.start;
  while (start > 0 && _isWs(s.codeUnitAt(start - 1))) {
    start--;
  }
  return s.replaceRange(start, existing.end, '');
}

/// Formatta `chiave="valore"` scegliendo virgolette sicure.
String renderAttribute(String key, String value, String preferredQuote) {
  var q = preferredQuote;
  final needsQuotes =
      value.isEmpty || value.contains(RegExp(r'[\s,"' "'" r']'));
  if (q.isEmpty && needsQuotes) q = '"';
  if (q.isNotEmpty && value.contains(q)) {
    final other = q == '"' ? "'" : '"';
    if (!value.contains(other)) {
      q = other;
    } else {
      value = value.replaceAll('"', "'");
      q = '"';
    }
  }
  return '$key=$q$value$q';
}
