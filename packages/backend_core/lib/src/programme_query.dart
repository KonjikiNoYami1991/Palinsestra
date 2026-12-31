// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';

/// How to compare the title.
enum TitleMatch { contains, startsWith, exact }

/// Guide search: case and accents do not count.
final class ProgrammeQuery {
  ProgrammeQuery(
    this.text, {
    this.match = TitleMatch.contains,
    this.everywhere = false,
  }) : _wanted = fold(text);

  final String text;
  final TitleMatch match;

  /// In subtitle and plot too (only with [TitleMatch.contains]).
  final bool everywhere;
  final String _wanted;

  static const _normalizer = NameNormalizer();

  /// Text to compare: without upper case, accents and double spaces.
  static String fold(String s) =>
      _normalizer.fold(s).replaceAll(RegExp(r'\s+'), ' ').trim();

  bool get isEmpty => _wanted.isEmpty;

  bool matches(EpgProgramme p) {
    if (isEmpty) return false;
    for (final t in p.titles) {
      final title = fold(t.value);
      final ok = switch (match) {
        TitleMatch.contains => title.contains(_wanted),
        TitleMatch.startsWith => title.startsWith(_wanted),
        TitleMatch.exact => title == _wanted,
      };
      if (ok) return true;
    }
    return everywhere &&
        match == TitleMatch.contains &&
        [
          ...p.subTitles,
          ...p.descriptions,
        ].any((t) => fold(t.value).contains(_wanted));
  }
}
