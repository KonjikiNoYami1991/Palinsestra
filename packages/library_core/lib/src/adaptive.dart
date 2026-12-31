// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Adaptive update of link playlists.
///
/// The interval chosen by the user ([base]) is the starting point: at every
/// successful check the program looks at whether the content has really changed
/// and adjusts the next interval:
/// - **changed** → checks more often (interval × [faster]);
/// - **same** (304, or the same bytes downloaded again) → less often (interval
///   × [slower]).
///
/// The interval always stays between `base / spread` and `base × spread`, and
/// in any case between [floor] and [ceiling]: a playlist that never changes is
/// not forgotten, one that changes often is not hammered.
///
/// If the server declares how long the response stays valid (`Cache-Control:
/// max-age`, `Expires`) no check happens before then (always within the
/// ceiling): no point asking what the server has already said.
final class AdaptiveRefresh {
  const AdaptiveRefresh({
    this.floor = const Duration(minutes: 30),
    this.ceiling = const Duration(days: 7),
    this.spread = 4,
    this.faster = 0.5,
    this.slower = 1.5,
  });

  /// Absolute limits, whatever interval is chosen.
  final Duration floor;
  final Duration ceiling;

  /// How far the interval can move from the chosen one (up and down).
  final num spread;
  final num faster;
  final num slower;

  /// Shortest and longest intervals allowed for [base].
  ({Duration min, Duration max}) bounds(Duration base) {
    var min = base * (1 / spread);
    var max = base * spread;
    if (min < floor) min = floor;
    if (max > ceiling) max = ceiling;
    // A chosen interval outside the absolute limits is still respected.
    if (min > base) min = base;
    if (max < base) max = base;
    return (min: min, max: max);
  }

  /// Interval to use now: the learned one ([learned]) brought within the limits
  /// of [base] (the user may have changed the interval in the meantime).
  Duration effective(Duration base, Duration? learned) =>
      _clamp(learned ?? base, bounds(base));

  /// Next interval after a successful check.
  Duration next({
    required Duration base,
    required Duration? current,
    required bool changed,
    Duration? serverFresh,
  }) {
    final b = bounds(base);
    final cur = _clamp(current ?? base, b);
    var out = _clamp(cur * (changed ? faster : slower), b);
    if (serverFresh != null && serverFresh > out) {
      out = serverFresh > b.max ? b.max : serverFresh;
    }
    return out;
  }

  static Duration _clamp(Duration d, ({Duration min, Duration max}) b) =>
      d < b.min ? b.min : (d > b.max ? b.max : d);
}

/// For how long the server declares the response valid: `max-age` in
/// `Cache-Control`, otherwise `Expires` relative to `Date` (or to [now]).
/// `null` if it does not say, or if it asks not to keep it (`no-cache`,
/// `no-store`, `must-revalidate` with `max-age=0`).
Duration? serverFreshness({
  String? cacheControl,
  String? expires,
  String? date,
  required DateTime now,
}) {
  if (cacheControl != null) {
    final parts = [
      for (final p in cacheControl.split(',')) p.trim().toLowerCase(),
    ];
    if (parts.contains('no-cache') || parts.contains('no-store')) return null;
    for (final p in parts) {
      // s-maxage is for shared caches, not for us.
      if (p.startsWith('max-age=')) {
        final s = int.tryParse(p.substring(8).replaceAll('"', ''));
        if (s == null) return null;
        return s > 0 ? Duration(seconds: s) : null;
      }
    }
  }
  if (expires == null) return null;
  final exp = _httpDate(expires);
  if (exp == null) return null;
  final ref = (date == null ? null : _httpDate(date)) ?? now;
  final d = exp.difference(ref);
  return d > Duration.zero ? d : null;
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// HTTP date in the standard format (`Sun, 06 Nov 1994 08:49:37 GMT`). Old or
/// wrong formats: `null` (better to ignore them than to guess).
DateTime? _httpDate(String s) {
  final m = RegExp(
    r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
  ).firstMatch(s.trim());
  if (m == null) return null;
  final month = _months[m[2]!.toLowerCase()];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(m[3]!),
    month,
    int.parse(m[1]!),
    int.parse(m[4]!),
    int.parse(m[5]!),
    int.parse(m[6]!),
  );
}
