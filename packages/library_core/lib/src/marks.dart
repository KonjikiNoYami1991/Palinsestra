// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Marks some lists add to a channel's name, and which are not part of it.
/// Free-TV uses circled letters (Ⓖ blocked by country, Ⓢ not in HD, Ⓨ YouTube),
/// iptv-org writes in brackets (`[Geo-blocked]`, `[Not 24/7]`).
///
/// The mark can be attached to the word before it (`MVM NoticiasⓈ`). A normal G
/// is never touched: it can be in the name (`G TV`, `Canale [G]`). The same
/// rules apply to the LG TV (`tv/webos/service/marks.js`).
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

  /// Visible only from certain countries, says the list.
  static bool geoBlocked(String name) =>
      _geoSymbol.hasMatch(name) || _geoWords.hasMatch(name);

  /// The name to show: `Rai 1 Ⓖ` → `Rai 1`.
  static String clean(String name) {
    if (!_symbols.hasMatch(name) && !_geoWords.hasMatch(name)) return name;
    final out = name
        .replaceAll(_geoWords, ' ')
        .replaceAll(_symbols, ' ')
        .replaceAll(_spaces, ' ')
        .trim();
    return out.isEmpty ? name : out;
  }

  /// The name for comparisons: `[Not 24/7]` goes too, which is useful to
  /// viewers.
  static String bare(String name) => clean(name.replaceAll(_notAlways, ' '));
}
