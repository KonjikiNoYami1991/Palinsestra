// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'editor.dart';
import 'normalize.dart';

/// Abbinamento alla guida per nome, anche approssimato, per scrivere il
/// `tvg-id` nelle voci di una figlia. Si propone e basta: decide sempre
/// l'utente (in massa), e due nomi con numeri diversi non si abbinano mai
/// (`Rai 1` non è `Rai 2`).

/// Un canale della guida: id e nomi.
typedef GuideEntry = ({String id, List<String> names});

/// Proposta per la voce [index].
final class TvgSuggestion {
  const TvgSuggestion({
    required this.index,
    required this.title,
    required this.current,
    required this.id,
    required this.name,
    required this.score,
  });

  final int index;
  final String title;

  /// `tvg-id` attuale (sconosciuto alla guida), o `null`.
  final String? current;
  final String id;
  final String name;

  /// Somiglianza da 0 a 1; 1 = stesso nome e un solo canale possibile.
  final double score;

  bool get sure => score >= 1;
}

/// Chiave del nome: senza qualità, spazi, segni e maiuscole.
String matchKey(String s, NameNormalizer n) => n
    .channelKey(s)
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}+]', unicode: true), '');

Set<String> _bigrams(String k) => {
  if (k.length < 2) k,
  for (var i = 0; i + 1 < k.length; i++) k.substring(i, i + 2),
};

String _digits(String k) => k.replaceAll(RegExp(r'\D'), '');

/// Proposte per le righe senza `tvg-id` o con uno che la guida non conosce.
List<TvgSuggestion> suggestTvgIds(
  List<EditorRow> rows,
  List<GuideEntry> guide, {
  NameNormalizer normalizer = const NameNormalizer(),
  double minScore = 0.75,
}) {
  final known = {for (final g in guide) g.id.toLowerCase()};
  final byKey = <String, Map<String, String>>{};
  for (final g in guide) {
    final label = g.names.firstOrNull ?? g.id;
    final dot = g.id.indexOf('.');
    for (final n in [...g.names, dot > 0 ? g.id.substring(0, dot) : g.id]) {
      final k = matchKey(n, normalizer);
      if (k.isNotEmpty) (byKey[k] ??= {})[g.id] = label;
    }
  }
  // Indice per coppie di lettere: confronta solo le chiavi vicine.
  final byBigram = <String, List<String>>{};
  for (final k in byKey.keys) {
    for (final b in _bigrams(k)) {
      (byBigram[b] ??= []).add(k);
    }
  }

  final out = <TvgSuggestion>[];
  for (final r in rows) {
    final current = r.fields['attr:tvg-id'];
    if (current != null &&
        current.isNotEmpty &&
        known.contains(current.toLowerCase())) {
      continue;
    }
    final names = [r.title, ?r.fields['attr:tvg-name']];
    ({String id, String name, double score})? best;
    for (final n in names) {
      final k = matchKey(n, normalizer);
      if (k.isEmpty) continue;
      if (byKey[k] case final hits?) {
        final MapEntry(key: id, value: name) = hits.entries.first;
        // Più canali con lo stesso nome: proposta, ma non sicura.
        final s = hits.length == 1 ? 1.0 : 0.9;
        if (best == null || s > best.score) {
          best = (id: id, name: name, score: s);
        }
        continue;
      }
      final mine = _bigrams(k);
      final shared = <String, int>{};
      for (final b in mine) {
        for (final other in byBigram[b] ?? const <String>[]) {
          shared[other] = (shared[other] ?? 0) + 1;
        }
      }
      for (final MapEntry(key: other, value: common) in shared.entries) {
        final s = 2 * common / (mine.length + _bigrams(other).length);
        if (s < minScore || _digits(other) != _digits(k)) continue;
        if (best != null && s <= best.score) continue;
        final MapEntry(key: id, value: name) = byKey[other]!.entries.first;
        best = (id: id, name: name, score: s >= 1 ? 0.99 : s);
      }
    }
    if (best != null) {
      out.add(
        TvgSuggestion(
          index: r.index,
          title: r.title,
          current: (current?.isEmpty ?? true) ? null : current,
          id: best.id,
          name: best.name,
          score: best.score,
        ),
      );
    }
  }
  return out;
}
