// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

final _xmltvTime = RegExp(
  r'^\s*(\d{4})-?(\d{2})?-?(\d{2})?(?:T|\s+)?(\d{2})?:?(\d{2})?:?(\d{2})?'
  r'(?:\.\d+)?\s*(Z|[A-Z]{3,4})?\s*(?:([+-])(\d{1,2})(?::?(\d{2}))?)?\s*$',
  caseSensitive: false,
);

/// Time zones some guides write by name, in hours. Names used by several
/// countries for different times (`IST`) are left out.
const _zones = {
  'Z': 0, 'UTC': 0, 'GMT': 0, 'WET': 0, 'WEST': 1, 'BST': 1, //
  'CET': 1, 'MET': 1, 'CEST': 2, 'MEST': 2, 'EET': 2, 'EEST': 3, 'MSK': 3,
  'EDT': -4, 'EST': -5, 'CDT': -5, 'CST': -6, 'MDT': -6, 'MST': -7, //
  'PDT': -7, 'PST': -8,
};

/// Converts an XMLTV time (`20261217203000 +0100`) to a UTC [DateTime].
///
/// It accepts truncated forms (`202612172030`), the ISO 8601 ones
/// (`2026-12-17T20:30:00Z`), a time zone with or without a colon or minutes and
/// the best-known names (`UTC`, `CET`). Without a time zone [defaultOffset] is
/// used (the XMLTV standard assumes UTC). Returns `null` if the value is not
/// valid.
DateTime? parseXmltvTime(
  String? value, {
  Duration defaultOffset = Duration.zero,
}) {
  if (value == null) return null;
  final m = _xmltvTime.firstMatch(value);
  if (m == null) return null;
  int part(int i, int fallback) =>
      m.group(i) == null ? fallback : int.parse(m.group(i)!);
  final month = part(2, 1), day = part(3, 1);
  final hour = part(4, 0), minute = part(5, 0), second = part(6, 0);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  // Midnight at the end of the day.
  if (hour > 24 || hour == 24 && (minute > 0 || second > 0)) return null;
  if (minute > 59 || second > 60) return null;
  var offset = defaultOffset;
  if (m.group(7) case final name?) {
    final hours = _zones[name.toUpperCase()];
    if (hours == null) return null;
    offset = Duration(hours: hours);
  }
  if (m.group(8) != null) {
    final sign = m.group(8) == '-' ? -1 : 1;
    offset = Duration(hours: part(9, 0), minutes: part(10, 0)) * sign;
  }
  final midnight = DateTime.utc(part(1, 0), month, day);
  if (midnight.day != day) return null; // e.g. 31 April
  return midnight.add(
    Duration(hours: hour, minutes: minute, seconds: second) - offset,
  );
}

/// Converts the M3U `tvg-shift` (hours, decimals too: `+1`, `-2.5`) to a
/// [Duration]. Returns [Duration.zero] if missing or not valid.
Duration parseTvgShift(String? value) {
  final hours = double.tryParse(value?.trim().replaceAll(',', '.') ?? '');
  if (hours == null || !hours.isFinite || hours.abs() > 48) {
    return Duration.zero;
  }
  return Duration(seconds: (hours * 3600).round());
}
