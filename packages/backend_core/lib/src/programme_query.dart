// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';

import 'safe_pattern.dart';

/// How to compare the title. [regex] is a [SafePattern].
enum TitleMatch { contains, startsWith, exact, regex }

/// Guide search. Unless [caseSensitive], capitals and accents do not count
/// (for [TitleMatch.regex] only capitals: accents stay as written).
final class ProgrammeQuery {
  ProgrammeQuery(
    this.text, {
    this.match = TitleMatch.contains,
    this.everywhere = false,
    this.caseSensitive = false,
  }) : _wanted = caseSensitive ? _plain(text) : fold(text),
       _pattern = match == TitleMatch.regex
           ? SafePattern.tryParse(text, caseSensitive: caseSensitive)
           : null;

  final String text;
  final TitleMatch match;

  /// Also in subtitle and plot (not with [TitleMatch.startsWith] and
  /// [TitleMatch.exact]).
  final bool everywhere;
  final bool caseSensitive;
  final String _wanted;
  final SafePattern? _pattern;

  static const _normalizer = NameNormalizer();
  static final _spaces = RegExp(r'\s+');

  /// Text to compare: no capitals, accents or double spaces.
  static String fold(String s) =>
      _normalizer.fold(s).replaceAll(_spaces, ' ').trim();

  static String _plain(String s) => s.replaceAll(_spaces, ' ').trim();

  /// Nothing to search, or an expression that cannot be read.
  bool get isEmpty =>
      match == TitleMatch.regex ? _pattern == null : _wanted.isEmpty;

  /// What the store can use to skip channels without reading them: nothing
  /// for an expression, which has to see every title.
  String get hint => match == TitleMatch.regex ? '' : text;

  bool _has(String raw) {
    if (_pattern case final p?) return p.hasMatch(raw);
    final s = caseSensitive ? _plain(raw) : fold(raw);
    return switch (match) {
      TitleMatch.contains || TitleMatch.regex => s.contains(_wanted),
      TitleMatch.startsWith => s.startsWith(_wanted),
      TitleMatch.exact => s == _wanted,
    };
  }

  /// The same comparison on a single text, for the filters of a rule.
  bool matchesText(String raw) => !isEmpty && _has(raw);

  bool matches(EpgProgramme p) {
    if (isEmpty) return false;
    for (final t in p.titles) {
      if (_has(t.value)) return true;
    }
    return everywhere &&
        (match == TitleMatch.contains || match == TitleMatch.regex) &&
        [...p.subTitles, ...p.descriptions].any((t) => _has(t.value));
  }
}
