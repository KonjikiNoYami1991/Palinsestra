// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

final _uriAttribute = RegExp(r'\bURI="([^"]*)"', caseSensitive: false);

/// True if [head] is the beginning of an HLS (or M3U) playlist.
bool looksLikePlaylist(List<int> head) {
  final text = latin1.decode(head.take(64).toList());
  return text
      .replaceFirst('\u00ef\u00bb\u00bf', '')
      .trimLeft()
      .toUpperCase()
      .startsWith('#EXTM3U');
}

/// Rewrites an HLS playlist passing every http(s) address through [link].
/// Everything else (unknown tags included) stays identical.
///
/// It concerns the lines with an address and the `URI="…"` attributes of keys,
/// tracks, maps and parts. Addresses of other kinds (`data:`, `skd:`) are not
/// touched.
String rewriteHls(String text, Uri base, String Function(Uri target) link) {
  String? map(String raw) {
    final Uri target;
    try {
      target = base.resolve(raw.trim());
    } on FormatException {
      return null;
    }
    if (!target.isScheme('http') && !target.isScheme('https')) return null;
    return link(target);
  }

  return text
      .split('\n')
      .map((line) {
        final body = line.trim();
        if (body.isEmpty) return line;
        final end = line.endsWith('\r') ? '\r' : '';
        if (!body.startsWith('#')) return '${map(body) ?? body}$end';
        if (!body.toUpperCase().startsWith('#EXT')) return line;
        return line.replaceAllMapped(_uriAttribute, (m) {
          final to = m[1]!.isEmpty ? null : map(m[1]!);
          return to == null ? m[0]! : 'URI="$to"';
        });
      })
      .join('\n');
}
