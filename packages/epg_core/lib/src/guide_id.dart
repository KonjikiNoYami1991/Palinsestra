// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// The guide's channel ids, looked up the way playlists write them.
///
/// The same id always wins (ignoring case). Failing that, ids that differ only
/// in how they are spelled match: spaces and punctuation (`rai1` = `Rai 1`)
/// and a country the playlist does not state (`rai1` = `Rai1.it`), as long as
/// the guide has that channel for one country only. Everything else tells
/// channels apart: `+1`, `HD`, regional editions, another country. No guide is
/// better than another channel's guide.
///
/// The TV app has the same rule in `tv/webos/service/guide.js`.
final class GuideIds {
  final _exact = <String>{};
  final _spelled = <String, String>{};
  final _countries = <String, Map<String, String>>{};

  static final _country = RegExp(r'^(.*[^.\s])\.([a-z]{2})$');
  static final _betweenDigits = RegExp(
    r'(?<=\p{N})[^\p{L}\p{M}\p{N}+&]+(?=\p{N})',
    unicode: true,
  );
  static final _signs = RegExp(r'[^\p{L}\p{M}\p{N}+&.]+', unicode: true);
  static final _dots = RegExp(r'(?<!\p{N})\.|\.(?!\p{N})', unicode: true);
  static final _letter = RegExp(r'\p{L}', unicode: true);

  /// Name and country of an id, or `null` if it has no letters: numbers only
  /// match when they are written the same.
  static ({String name, String country})? _parse(String lower) {
    final m = _country.firstMatch(lower);
    // `.tv` is part of the name far more often than it is Tuvalu.
    final country = m == null || m[2] == 'tv' ? '' : m[2]!;
    final base = country.isEmpty ? lower : m![1]!;
    final name = base
        // `102.5` is not `1025`, and `4 4K` is not `44K`.
        .replaceAll(_betweenDigits, '.')
        .replaceAll(_signs, '')
        .replaceAll(_dots, '');
    return _letter.hasMatch(name) ? (name: name, country: country) : null;
  }

  /// Adds an id of the guide. Of several with the same spelling, the first
  /// one stays.
  void add(String id) {
    final lower = id.toLowerCase();
    if (!_exact.add(lower)) return;
    final p = _parse(lower);
    if (p == null) return;
    _spelled.putIfAbsent('${p.name} ${p.country}', () => lower);
    if (p.country.isNotEmpty) {
      (_countries[p.name] ??= {}).putIfAbsent(p.country, () => lower);
    }
  }

  /// The guide's id (lower case) for a playlist's [id], or `null`.
  String? find(String id) {
    final lower = id.toLowerCase();
    if (_exact.contains(lower)) return lower;
    final p = _parse(lower);
    if (p == null) return null;
    if (_spelled['${p.name} ${p.country}'] case final same?) return same;
    final countries = p.country.isEmpty ? _countries[p.name] : null;
    return countries?.length == 1 ? countries!.values.first : null;
  }
}
