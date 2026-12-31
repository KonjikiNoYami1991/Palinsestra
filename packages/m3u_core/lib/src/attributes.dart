// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// A `key=value` attribute found in an `#EXTINF` or `#EXTM3U` line, with the
/// exact positions in the text so it can be edited surgically.
class AttributeToken {
  const AttributeToken({
    required this.key,
    required this.value,
    required this.start,
    required this.end,
    required this.quote,
    required this.terminated,
  });

  /// Key with its original spelling (e.g. `tvg-ID`).
  final String key;

  /// Value without quotes; `null` for a word without `=`.
  final String? value;

  /// Start (inclusive) and end (exclusive) of the whole token in the line's
  /// text.
  final int start;
  final int end;

  /// Quote character used (`"`, `'`) or empty string.
  final String quote;

  /// `false` if the opened quotes are never closed.
  final bool terminated;
}

/// Result of parsing the body of a directive.
class ParsedDirective {
  ParsedDirective({
    required this.duration,
    required this.attributes,
    required this.titleSeparator,
  });

  /// Raw duration of `#EXTINF` (e.g. `-1`), if present.
  final String? duration;

  final List<AttributeToken> attributes;

  /// Index of the comma that separates the attributes from the title, or
  /// `null`.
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

/// Tolerantly parses the attributes starting at [from].
///
/// It handles double, single or missing quotes, unclosed quotes, attributes
/// stuck together (`a="1"b="2"`), commas inside quotes. With [hasTitle] the
/// first comma outside quotes separates the title.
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
      i = start; // no duration: it is already an attribute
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
      i++; // skips '='
      if (i < n && (s[i] == '"' || s[i] == "'")) {
        final q = s[i];
        final vs = i + 1;
        final close = s.indexOf(q, vs);
        if (close < 0) {
          // Quotes never closed: the value goes up to the title's comma (if
          // expected) or to the end of the line.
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
      i++; // safety: always move forward
    }
  }

  return ParsedDirective(
    duration: duration,
    attributes: attrs,
    titleSeparator: sep,
  );
}

/// Returns [s] with attribute [key] set to [value], touching only the token
/// concerned. If it is missing, it is added before the title.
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

/// Returns [s] without attribute [key] (and without the space before it).
String removeAttributeIn(String s, ParsedDirective parsed, String key) {
  final existing = parsed.find(key);
  if (existing == null) return s;
  var start = existing.start;
  while (start > 0 && _isWs(s.codeUnitAt(start - 1))) {
    start--;
  }
  return s.replaceRange(start, existing.end, '');
}

/// Formats `key="value"` choosing safe quotes.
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
