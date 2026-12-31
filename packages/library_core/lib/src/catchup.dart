// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// Catch-up (replay) modes declared with the `catchup` attribute, following the
/// most common conventions in playlists (the same as Kodi clients).
enum CatchupMode {
  /// `catchup-source` is the full address, with the placeholders.
  standard,

  /// `catchup-source` is appended to the channel's address.
  append,

  /// `utc` and `lutc` are added to the query of the channel's address.
  shift,

  /// Flussonic server: the archive sits next to the live stream.
  flussonic,

  /// Like [flussonic], but always in MPEG-TS.
  flussonicTs,

  /// Xtream Codes server: `/timeshift/…` path.
  xtream,

  /// `catchup-source` is an address of its own (video on demand).
  vod,
}

/// A channel's catch-up, read from the entry (and from the default values of
/// the `#EXTM3U` header, if passed).
final class CatchupInfo {
  const CatchupInfo({
    required this.mode,
    this.source,
    this.days,
    this.correction = Duration.zero,
  });

  final CatchupMode mode;

  /// Template of the address (`catchup-source`), with the placeholders.
  final String? source;

  /// Declared days of archive (`catchup-days`); `null` = not stated.
  final int? days;

  /// Time shift (`catchup-correction`, in hours).
  final Duration correction;

  /// Days used when the playlist does not declare them.
  static const defaultDays = 7;
}

/// The catch-up of [entry], or `null` if it is not declared or the mode is
/// unknown. [header] are the attributes of `#EXTM3U` (default values for all
/// channels); the entry's own win.
CatchupInfo? catchupOf(
  M3uEntry entry, {
  Map<String, String> header = const {},
}) {
  String? read(String key) {
    final v = entry.attribute(key)?.trim();
    if (v != null && v.isNotEmpty) return v;
    final h = header[key]?.trim();
    return h == null || h.isEmpty ? null : h;
  }

  final source = read('catchup-source');
  final raw = read('catchup')?.toLowerCase();
  final CatchupMode mode;
  switch (raw) {
    case 'default':
      mode = CatchupMode.standard;
    case 'append':
      mode = CatchupMode.append;
    case 'shift' || 'timeshift':
      mode = CatchupMode.shift;
    case 'flussonic' || 'flussonic-hls':
      mode = CatchupMode.flussonic;
    case 'flussonic-ts' || 'fs':
      mode = CatchupMode.flussonicTs;
    case 'xc':
      mode = CatchupMode.xtream;
    case 'vod':
      mode = CatchupMode.vod;
    case null:
      // Only the template, without a mode: it counts as "default".
      if (source == null) return null;
      mode = CatchupMode.standard;
    default:
      return null;
  }
  if (source == null &&
      (mode == CatchupMode.standard ||
          mode == CatchupMode.append ||
          mode == CatchupMode.vod)) {
    return null;
  }
  final days = int.tryParse(
    read('catchup-days') ?? read('timeshift') ?? read('tvg-rec') ?? '',
  );
  final hours = double.tryParse(read('catchup-correction') ?? '') ?? 0;
  return CatchupInfo(
    mode: mode,
    source: source,
    days: days != null && days > 0 ? days : null,
    correction: Duration(seconds: (hours * 3600).round()),
  );
}

/// `true` if the programme starting at [start] can be replayed now: it has
/// already begun and is no older than the days of archive.
bool canReplay(CatchupInfo info, DateTime start, {required DateTime now}) {
  if (!start.isBefore(now)) return false;
  final days = info.days ?? CatchupInfo.defaultDays;
  return start.isAfter(now.subtract(Duration(days: days)));
}

/// Replay address of the programme from [start] to [end] on channel [entry], or
/// `null` if the playlist does not allow building it. The address's credentials
/// stay inside the address: it must never be shown to the user (use
/// `redactUrl`).
String? catchupUrl(
  M3uEntry entry,
  CatchupInfo info, {
  required DateTime start,
  required DateTime end,
  required DateTime now,
}) {
  final live = entry.streamUrl;
  final String template;
  switch (info.mode) {
    case CatchupMode.standard || CatchupMode.vod:
      template = info.source!;
    case CatchupMode.append:
      template = live + info.source!;
    case CatchupMode.shift:
      template = '$live${live.contains('?') ? '&' : '?'}utc={utc}&lutc={lutc}';
    case CatchupMode.flussonic || CatchupMode.flussonicTs:
      final t = _flussonic(live, ts: info.mode == CatchupMode.flussonicTs);
      if (t == null) return null;
      template = t;
    case CatchupMode.xtream:
      final t = _xtream(live);
      if (t == null) return null;
      template = t;
  }
  return fillCatchup(
    template,
    start: start.add(info.correction),
    end: end.add(info.correction),
    now: now,
  );
}

final _flussonicRe = RegExp(
  r'^(https?://[^/?#]+)/(.+)/([^/?#]*?)(mpegts|\.m3u8)(\?.*)?$',
  caseSensitive: false,
);

String? _flussonic(String url, {required bool ts}) {
  final m = _flussonicRe.firstMatch(url);
  if (m == null) return null;
  final base = '${m[1]}/${m[2]}';
  final query = m[5] ?? '';
  if (ts || m[4]!.toLowerCase() == 'mpegts') {
    return '$base/timeshift_abs-{utc}.ts$query';
  }
  final file = m[3]!.isEmpty ? 'index' : m[3]!;
  return '$base/$file-{utc}-{duration}.m3u8$query';
}

final _xtreamRe = RegExp(
  r'^(https?://[^/?#]+)/(?:live/)?([^/?#]+)/([^/?#]+)/(\d+)(\.[a-z0-9]+)?$',
  caseSensitive: false,
);

String? _xtream(String url) {
  final m = _xtreamRe.firstMatch(url);
  if (m == null) return null;
  final ext = m[5] ?? '.ts';
  return '${m[1]}/timeshift/${m[2]}/${m[3]}/{duration:60}/'
      '{Y}-{m}-{d}:{H}-{M}/${m[4]}$ext';
}

final _placeholder = RegExp(
  r'\$?\{([a-z-]+)(?::([^}]*))?\}',
  caseSensitive: false,
);

/// Replaces the placeholders of a catch-up template. Times in UTC:
/// `{utc}`/`${start}` and `{utcend}`/`${end}` (Unix seconds, or with a format
/// like `{utc:Y-m-d H:M:S}`), `{lutc}`/`${now}`/`${timestamp}`, `{duration}`
/// and `{offset}` (seconds, `{duration:60}` = in minutes), `{Y}` `{m}` `{d}`
/// `{H}` `{M}` `{S}` of the start. Unknown placeholders stay as they are.
String fillCatchup(
  String template, {
  required DateTime start,
  required DateTime end,
  required DateTime now,
}) {
  final s = start.toUtc(), e = end.toUtc(), n = now.toUtc();
  int unix(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
  String two(int v) => v.toString().padLeft(2, '0');
  String format(DateTime t, String f) => f.replaceAllMapped(
    RegExp('[YmdHMS]'),
    (m) => switch (m[0]) {
      'Y' => t.year.toString().padLeft(4, '0'),
      'm' => two(t.month),
      'd' => two(t.day),
      'H' => two(t.hour),
      'M' => two(t.minute),
      _ => two(t.second),
    },
  );
  String divided(int seconds, String? by) {
    final d = int.tryParse(by ?? '') ?? 1;
    return (seconds ~/ (d > 0 ? d : 1)).toString();
  }

  return template.replaceAllMapped(_placeholder, (m) {
    final name = m[1]!, arg = m[2];
    final time = switch (name) {
      'utc' || 'start' => s,
      'utcend' || 'end' => e,
      'lutc' || 'now' || 'timestamp' => n,
      _ => null,
    };
    if (time != null) {
      return arg == null || arg.isEmpty ? '${unix(time)}' : format(time, arg);
    }
    return switch (name) {
      'duration' => divided(unix(e) - unix(s), arg),
      'offset' => divided(unix(n) - unix(s), arg),
      'Y' ||
      'm' ||
      'd' ||
      'H' ||
      'M' ||
      'S' when arg == null => format(s, name),
      _ => m[0]!,
    };
  });
}
