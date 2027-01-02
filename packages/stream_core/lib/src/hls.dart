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
  final named = text.contains('#EXT-X-DEFINE') ? _variables(text, base) : null;
  String? map(String raw) {
    final Uri target;
    try {
      target = base.resolve(
        named == null
            ? raw.trim()
            : raw.trim().replaceAllMapped(
                _variable,
                (m) => named[m[1]] ?? m[0]!,
              ),
      );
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
        // Waiting for a piece that is not there yet is between the player and
        // the source: here whoever asks gets the playlist of now.
        if (body.startsWith('#EXT-X-SERVER-CONTROL:')) {
          return line.replaceFirst(_blocking, '');
        }
        return line.replaceAllMapped(_uriAttribute, (m) {
          final to = m[1]!.isEmpty ? null : map(m[1]!);
          return to == null ? m[0]! : 'URI="$to"';
        });
      })
      .join('\n');
}

final _variable = RegExp(r'\{\$([a-zA-Z0-9_-]+)\}');
final _blocking = RegExp(
  r'(?<=:)CAN-BLOCK-RELOAD=YES,?|,CAN-BLOCK-RELOAD=YES(?=,|\s|$)',
);

/// The names a playlist gives to pieces of its addresses (`#EXT-X-DEFINE`), from
/// its own text or from its own address.
Map<String, String> _variables(String text, Uri base) {
  final query = base.query.isEmpty ? const <String, String>{} : _query(base);
  return {
    for (final line in text.split('\n'))
      if (line.startsWith('#EXT-X-DEFINE:'))
        if ({
              for (final m in _attribute.allMatches(line.substring(14)))
                m[1]!: m[2]!.trim().replaceAll('"', ''),
            }
            case final a)
          ?(a['NAME'] ?? a['QUERYPARAM']): ?(a['NAME'] == null
              ? query[a['QUERYPARAM']]
              : a['VALUE']),
  };
}

Map<String, String> _query(Uri u) {
  try {
    return u.queryParameters;
  } on Object {
    return const {};
  }
}

final _attribute = RegExp('([A-Z0-9-]+)=("[^"]*"|[^,]*)');
final _size = RegExp(r'^(\d+)x(\d+)$', caseSensitive: false);
final _sound = RegExp(
  '^(mp4a|ac-3|ec-3|ac-4|opus|flac|mp3)',
  caseSensitive: false,
);

/// Data saving: the main playlist [text] with only the qualities up to [max]
/// lines high (0 = only the lightest; if none is within it, the lightest). With
/// nothing to choose from it stays identical.
///
/// Same rules as `limited` in `tv/webos/service/limit.js`: every new case goes
/// into `test/hls_limits.json`.
String limitHls(String text, int max) => _limited(text, max).text;

/// For a player that does not change quality by itself: only the best quality
/// within [max], with every address complete. [only]: its address, when nothing
/// else (sound, subtitles) is listed apart. `null` = nothing to choose from.
({String text, int choices, Uri? only})? pickHls(
  String text,
  Uri base,
  int max,
) {
  final found = _limited(text, max, one: true);
  if (found.choices < 2) return null;
  final whole = rewriteHls(found.text, base, (to) => '$to');
  final lines = [for (final l in whole.split('\n')) l.trim()];
  final address = lines
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .firstOrNull;
  final apart = lines.any(
    (l) =>
        l.startsWith('#EXT-X-MEDIA:') &&
        !l.contains('TYPE=CLOSED-CAPTIONS') &&
        l.contains('URI='),
  );
  return (
    text: whole,
    choices: found.choices,
    only: apart || address == null ? null : Uri.tryParse(address),
  );
}

({String text, int choices}) _limited(
  String text,
  int max, {
  bool one = false,
}) {
  final lines = text.split('\n');
  final all = <({int from, int to, int bandwidth, int level})>[];
  final sound = <({int from, int to, int bandwidth, int level})>[];
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
    var at = i + 1;
    while (at < lines.length &&
        (lines[at].trim().isEmpty || lines[at].startsWith('#'))) {
      at++;
    }
    if (at >= lines.length) break;
    final a = {
      for (final m in _attribute.allMatches(
        lines[i].substring('#EXT-X-STREAM-INF:'.length),
      ))
        m[1]!: m[2]!.replaceAll('"', '').trim(),
    };
    final bandwidth = int.tryParse(a['BANDWIDTH'] ?? '') ?? 0;
    final codecs = a['CODECS'] ?? '';
    final onlySound =
        a['RESOLUTION'] == null &&
        codecs.isNotEmpty &&
        codecs.split(',').every((c) => _sound.hasMatch(c.trim()));
    (onlySound ? sound : all).add((
      from: i,
      to: at,
      bandwidth: bandwidth,
      level: _level(a['RESOLUTION'], bandwidth),
    ));
  }
  if (all.length < 2) return (text: text, choices: all.length);
  var kept = [
    for (final v in all)
      if (max > 0 && v.level <= max) v,
  ];
  if (kept.isEmpty) {
    kept = [
      all.reduce(
        (a, b) =>
            b.level < a.level || b.level == a.level && b.bandwidth < a.bandwidth
            ? b
            : a,
      ),
    ];
  }
  if (one) {
    kept = [
      kept.reduce(
        (a, b) =>
            b.level > a.level || b.level == a.level && b.bandwidth > a.bandwidth
            ? b
            : a,
      ),
    ];
  }
  final gone = {
    for (final v in all.followedBy(sound))
      if (!kept.contains(v)) ...[v.from, v.to],
  };
  final left = [
    for (var i = 0; i < lines.length; i++)
      if (!gone.contains(i)) lines[i],
  ].join('\n');
  return (text: left, choices: all.length);
}

/// Height a quality is worth: a film in 1280×536 is a 720. Without the size, a
/// guess from the bandwidth.
int _level(String? resolution, int bandwidth) {
  final m = _size.firstMatch(resolution ?? '');
  if (m != null) {
    final wide = int.parse(m[1]!) * 9 ~/ 16, high = int.parse(m[2]!);
    return wide > high ? wide : high;
  }
  return switch (bandwidth) {
    <= 1200000 => 360,
    <= 2200000 => 480,
    <= 4500000 => 720,
    _ => 1080,
  };
}
