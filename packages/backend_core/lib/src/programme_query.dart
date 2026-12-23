// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';

/// Come confrontare il titolo.
enum TitleMatch { contains, startsWith, exact }

/// Ricerca nella guida: maiuscole e accenti non contano.
final class ProgrammeQuery {
  ProgrammeQuery(
    this.text, {
    this.match = TitleMatch.contains,
    this.everywhere = false,
  }) : _wanted = fold(text);

  final String text;
  final TitleMatch match;

  /// Anche in sottotitolo e trama (solo con [TitleMatch.contains]).
  final bool everywhere;
  final String _wanted;

  static const _normalizer = NameNormalizer();

  /// Testo da confrontare: senza maiuscole, accenti e spazi doppi.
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
