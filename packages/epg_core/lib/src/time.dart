// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

final _xmltvTime = RegExp(
  r'^\s*(\d{4})(\d{2})?(\d{2})?(\d{2})?(\d{2})?(\d{2})?'
  r'\s*(?:([+-])(\d{2}):?(\d{2})|(Z|UTC|GMT))?\s*$',
  caseSensitive: false,
);

/// Converts an XMLTV time (`20261217203000 +0100`) to a UTC [DateTime].
///
/// It accepts truncated forms (`202612172030`), a time zone with or without a
/// colon and the `Z`/`UTC`/`GMT` suffixes. Without a time zone [defaultOffset]
/// is used (the XMLTV standard assumes UTC). Returns `null` if the value is not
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
  if (hour > 23 || minute > 59 || second > 60) return null;
  var offset = defaultOffset;
  if (m.group(7) != null) {
    final sign = m.group(7) == '-' ? -1 : 1;
    offset = Duration(hours: part(8, 0), minutes: part(9, 0)) * sign;
  } else if (m.group(10) != null) {
    offset = Duration.zero;
  }
  final local = DateTime.utc(part(1, 0), month, day, hour, minute, second);
  if (local.day != day) return null; // e.g. 31 April
  return local.subtract(offset);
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
