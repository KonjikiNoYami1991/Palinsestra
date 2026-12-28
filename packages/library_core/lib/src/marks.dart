// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Segni che alcune liste aggiungono al nome di un canale, e che non ne fanno
/// parte. Free-TV usa lettere cerchiate (Ⓖ bloccato per Paese, Ⓢ non in HD, Ⓨ
/// YouTube), iptv-org scritte tra parentesi (`[Geo-blocked]`, `[Not 24/7]`).
///
/// Il segno può essere attaccato alla parola prima (`MVM NoticiasⓈ`).
/// Una G normale non si tocca mai: può essere nel nome (`G TV`, `Canale [G]`).
/// Le stesse regole valgono per la TV LG (`tv/webos/service/marks.js`).
abstract final class NameMarks {
  static const _circled =
      r'[\u24b6-\u24e9\u{1f110}-\u{1f12b}\u{1f130}-\u{1f149}'
      r'\u{1f150}-\u{1f169}\u{1f170}-\u{1f189}]';
  static final _symbols = RegExp('$_circled+(?=\\s|\$)', unicode: true);
  static final _geoSymbol = RegExp(
    '$_circled*'
    r'[\u24bc\u24d6\u{1f116}\u{1f136}\u{1f156}\u{1f176}]'
    '$_circled*(?=\\s|\$)',
    unicode: true,
  );
  static final _geoWords = RegExp(
    r'[\[(]\s*geo[\s-]*(blocked|block|restricted|locked|bloccato)?\s*[\])]'
    r'|(?<=\s)geo[\s-]?(blocked|restricted|bloccato)\s*$',
    caseSensitive: false,
  );
  static final _notAlways = RegExp(r'\[\s*not 24/7\s*\]', caseSensitive: false);
  static final _spaces = RegExp(r'\s+');

  /// Visibile solo da certi Paesi, dice la lista.
  static bool geoBlocked(String name) =>
      _geoSymbol.hasMatch(name) || _geoWords.hasMatch(name);

  /// Il nome da mostrare: `Rai 1 Ⓖ` → `Rai 1`.
  static String clean(String name) {
    if (!_symbols.hasMatch(name) && !_geoWords.hasMatch(name)) return name;
    final out = name
        .replaceAll(_geoWords, ' ')
        .replaceAll(_symbols, ' ')
        .replaceAll(_spaces, ' ')
        .trim();
    return out.isEmpty ? name : out;
  }

  /// Il nome per i confronti: via anche `[Not 24/7]`, che a chi guarda serve.
  static String bare(String name) => clean(name.replaceAll(_notAlways, ' '));
}
