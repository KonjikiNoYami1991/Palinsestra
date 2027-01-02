// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'normalize.dart';
import 'sort.dart';

/// Search of channels while typing: ignoring case and accents, with the words
/// in any order, in name, `tvg-name`, group and number, and tolerant of typos
/// (one wrong letter in words of 4 letters and up, two from 8 up).
///
/// [score] says how well a channel matches (lower = better, `null` = no match):
/// 0 identical name or number, 1 name that starts like this, 2 all the words in
/// the name, 3 words scattered among name, `tvg-name` and group, 4 with typos.
class ChannelSearch {
  ChannelSearch(
    String text, {
    this.normalizer = const NameNormalizer(),
    this.numberOf = channelNumber,
  }) : _text = _clean(normalizer.fold(text)),
       _number = num.tryParse(text.trim()) {
    _tokens = _words(_text);
  }

  /// Simplified texts of the channels already searched: working them out is
  /// most of the time, and the same channels are searched at every letter.
  static final _texts = Expando<_Texts>();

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
    var texts = _texts[c];
    if (texts == null || !identical(texts.normalizer, normalizer)) {
      _texts[c] = texts = _Texts(c, normalizer);
    }
    final name = texts.name;
    if (name == _text) return 0;
    if (name.startsWith(_text)) return 1;
    if (_tokens.every(name.contains)) return 2;

    final all = texts.all;
    if (_tokens.every(all.contains)) return 3;

    final words = texts.words;
    for (final t in _tokens) {
      if (all.contains(t)) continue;
      final max = t.length >= 8 ? 2 : (t.length >= 4 ? 1 : 0);
      if (max == 0 || !words.any((w) => _near(t, w, max))) return null;
    }
    return 4;
  }

  /// Filters and sorts by match; on a tie the starting order stays (that of the
  /// view).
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

  /// Edit distance ≤ [max] between [t] and the initial piece of [w] about as
  /// long as [t] (so "rai" finds "raiuno" too).
  static bool _near(String t, String w, int max) {
    if (_distance(t, w, max) <= max) return true;
    return w.length > t.length &&
        _distance(t, w.substring(0, t.length), max) <= max;
  }

  /// Levenshtein with early exit beyond [max].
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

/// The texts of a channel that the search looks at.
class _Texts {
  _Texts(this._channel, this.normalizer)
    : name = ChannelSearch._clean(normalizer.fold(_channel.name));

  final ChannelNode _channel;
  final NameNormalizer normalizer;
  final String name;

  late final String all = {
    name,
    for (final v in _channel.variants) ...[
      ChannelSearch._clean(normalizer.fold(v.title)),
      if (v.entry.tvgName case final n?) normalizer.fold(n),
      if (v.entry.group case final g?) normalizer.fold(g),
    ],
  }.join(' ');

  late final List<String> words = ChannelSearch._words(all);
}
