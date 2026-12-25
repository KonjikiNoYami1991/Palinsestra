// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'normalize.dart';
import 'sort.dart';

/// Ricerca dei canali mentre si scrive: senza maiuscole né accenti, con le
/// parole in qualsiasi ordine, in nome, `tvg-name`, gruppo e numero, e
/// tollerante ai refusi (una lettera sbagliata nelle parole da 4 lettere in
/// su, due da 8 in su).
///
/// [score] dice quanto un canale corrisponde (più basso = meglio, `null` =
/// non corrisponde): 0 nome identico o numero, 1 nome che inizia così,
/// 2 tutte le parole nel nome, 3 parole sparse tra nome, `tvg-name` e
/// gruppo, 4 con refusi.
class ChannelSearch {
  ChannelSearch(
    String text, {
    this.normalizer = const NameNormalizer(),
    this.numberOf = channelNumber,
  }) : _text = _clean(normalizer.fold(text)),
       _number = num.tryParse(text.trim()) {
    _tokens = _words(_text);
  }

  final NameNormalizer normalizer;
  final num? Function(ChannelNode c) numberOf;
  final String _text;
  final num? _number;
  late final List<String> _tokens;

  bool get isEmpty => _tokens.isEmpty;

  static String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static final _wordSplit = RegExp(r'[^\p{L}\p{N}+]+', unicode: true);

  static List<String> _words(String s) =>
      s.split(_wordSplit).where((w) => w.isNotEmpty).toList();

  int? score(ChannelNode c) {
    if (isEmpty) return 0;
    if (_number != null && numberOf(c) == _number) return 0;
    final name = _clean(normalizer.fold(c.name));
    if (name == _text) return 0;
    if (name.startsWith(_text)) return 1;
    if (_tokens.every(name.contains)) return 2;

    final fields = <String>{name};
    for (final v in c.variants) {
      fields.add(_clean(normalizer.fold(v.title)));
      if (v.entry.tvgName case final n?) fields.add(normalizer.fold(n));
      if (v.entry.group case final g?) fields.add(normalizer.fold(g));
    }
    final all = fields.join(' ');
    if (_tokens.every(all.contains)) return 3;

    final words = _words(all);
    for (final t in _tokens) {
      if (all.contains(t)) continue;
      final max = t.length >= 8 ? 2 : (t.length >= 4 ? 1 : 0);
      if (max == 0 || !words.any((w) => _near(t, w, max))) return null;
    }
    return 4;
  }

  /// Filtra e ordina per corrispondenza; a parità resta l'ordine di
  /// partenza (quello della vista).
  List<ChannelNode> rank(Iterable<ChannelNode> channels) {
    final scored = <(int, int, ChannelNode)>[];
    var i = 0;
    for (final c in channels) {
      final s = score(c);
      if (s != null) scored.add((s, i, c));
      i++;
    }
    scored.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    return [for (final (_, _, c) in scored) c];
  }

  /// Distanza di modifica ≤ [max] tra [t] e il pezzo iniziale di [w] lungo
  /// circa quanto [t] (così "rai" trova anche "raiuno").
  static bool _near(String t, String w, int max) {
    if (_distance(t, w, max) <= max) return true;
    return w.length > t.length &&
        _distance(t, w.substring(0, t.length), max) <= max;
  }

  /// Levenshtein con uscita anticipata oltre [max].
  static int _distance(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      var best = cur[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        cur[j] = [
          prev[j] + 1,
          cur[j - 1] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
        if (cur[j] < best) best = cur[j];
      }
      if (best > max) return max + 1;
      prev = cur;
    }
    return prev[b.length];
  }
}
