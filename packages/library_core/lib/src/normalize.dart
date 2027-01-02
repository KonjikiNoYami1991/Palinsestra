// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'marks.dart';

/// Normalisation of channel and group names.
///
/// The name key is **only** for visually grouping the variants in the tree
/// (`Rai 1`, `Rai 1 HD`, `RAI 1 FHD` → one node). On its own it is never enough
/// for failover: that takes equal `tvg-id`s or a confirmation from the user
/// (see `ChannelNode.failoverCandidates`).
///
/// It is deliberately cautious: it only removes quality markers **at the end**
/// or in brackets, and leaves intact everything that tells different channels
/// apart (`+1`, `TGR Lazio`, country prefixes such as `IT:`, `Canal+`).
class NameNormalizer {
  const NameNormalizer({this.qualityTokens = defaultQualityTokens});

  /// Quality or "copy" markers that do not change the channel.
  static const defaultQualityTokens = <String>{
    'sd', 'hd', 'fhd', 'uhd', 'qhd', 'hq', 'lq', //
    '2k', '4k', '8k', 'hdr', 'hevc', 'h264', 'h265', 'avc', 'av1',
    '480p', '576p', '576i', '720p', '1080p', '1080i', '2160p',
    '25fps', '30fps', '50fps', '60fps',
    'backup', 'alt', 'bk',
  };

  final Set<String> qualityTokens;

  static const _charMap = {
    // Superscript letters used to decorate names (ᴴᴰ, ᶠᴴᴰ, ᵁᴴᴰ…).
    'ᴴ': 'h', 'ᴰ': 'd', 'ᶠ': 'f', 'ᵁ': 'u', 'ˢ': 's', 'ᴷ': 'k', 'ᴿ': 'r', //
    '⁰': '0', '¹': '1', '²': '2', '³': '3', '⁴': '4', '⁵': '5', '⁶': '6',
    '⁷': '7', '⁸': '8', '⁹': '9',
    // Most common accents.
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c', 'ß': 'ss',
  };

  static final _brackets = RegExp(r'[(\[{]([^)\]}]*)[)\]}]');
  // Letters and digits of every alphabet: with Latin ones only, «НТВ» and «Матч
  // ТВ» would be left without a name, and would look like the same channel.
  static final _tokens = RegExp(r'[\p{L}\p{M}\p{N}]+|\+\d*', unicode: true);
  static final _letterDigit = RegExp(
    r'(?<=[\p{L}\p{M}])(?=\d)|(?<=\d)(?=\p{L})',
    unicode: true,
  );
  static final _countryPrefix = RegExp(r'^\s*[a-z]{2,3}\s*[:|]\s*(?=\S)');

  /// Words that make no difference between two entries with the same `tvg-id`.
  static const _fillers = {
    'tv',
    'it',
    'ita',
    'italy',
    'live',
    'streaming',
    'bis',
    'riserva',
  };

  static final _one = RegExp(r'(uno|one)$');
  static final _two = RegExp(r'(due|two)$');
  static final _three = RegExp(r'(tre|three)$');

  /// Grouping key of a channel's name.
  String channelKey(String name) {
    var s = _fold(NameMarks.bare(name)).replaceAll(RegExp(r'h\.26'), 'h26');
    // Brackets made only of quality markers: gone; the others stay as normal
    // words (`Rai 3 (TGR Lazio)` = `Rai 3 TGR Lazio`).
    s = s.replaceAllMapped(_brackets, (m) {
      final inner = _tokens.allMatches(m[1]!).map((t) => t[0]!).toList();
      final onlyQuality =
          inner.isNotEmpty && inner.every(qualityTokens.contains);
      return onlyQuality ? ' ' : ' ${m[1]} ';
    });
    final tokens = _tokens.allMatches(s).map((t) => t[0]!).toList();
    while (tokens.length > 1 && qualityTokens.contains(tokens.last)) {
      tokens.removeLast();
    }
    // Symbols only: the name as it is, or it would be confused with others.
    if (tokens.isEmpty) return s.trim();
    // `Rai1` = `Rai 1`: separates letters and digits stuck together.
    return tokens.expand((t) => t.split(_letterDigit)).join(' ');
  }

  /// Name stripped to the bone, to tell whether two entries with the **same**
  /// `tvg-id` are the same channel: `IT: Rai Uno TV` = `Rai 1`. Many lists
  /// repeat an id on different channels (`Sports 1` and `Sports 2`, regional
  /// editions, `+1`): there the key is different and they must not be merged.
  String identityKey(String name) {
    final short = _fold(name).replaceFirst(_countryPrefix, '');
    final tokens = channelKey(short).split(' ');
    final kept = [
      for (final t in tokens)
        if (!_fillers.contains(t) && !qualityTokens.contains(t)) t,
    ];
    return (kept.isEmpty ? tokens : kept)
        .join()
        .replaceFirst(_one, '1')
        .replaceFirst(_two, '2')
        .replaceFirst(_three, '3');
  }

  /// Words of the name, in lower case and without decorations (`RAI 1 ᴴᴰ` →
  /// `rai`, `1`, `hd`): to recognise quality markers.
  List<String> words(String name) => [
    for (final t in _tokens.allMatches(_fold(name))) t[0]!,
  ];

  /// Key of a group segment: lower case and compacted spaces.
  String groupKey(String segment) =>
      _fold(segment).trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Lower-case text with accents and decorative letters simplified, for
  /// comparisons and sorting (it never changes the names shown).
  String fold(String s) => _fold(s);

  String _fold(String s) {
    final lower = s.toLowerCase();
    // Nothing to simplify in most names, and huge lists have many.
    var plain = true;
    for (var i = 0; plain && i < lower.length; i++) {
      plain = lower.codeUnitAt(i) < 0x80;
    }
    if (plain) return lower;
    final out = StringBuffer();
    for (final rune in lower.runes) {
      // Accents written as separate signs.
      if (rune >= 0x300 && rune <= 0x36f) continue;
      final ch = String.fromCharCode(rune);
      out.write(_charMap[ch] ?? ch);
    }
    return out.toString();
  }
}

/// Splits a group's name into hierarchical segments (`Italia | Sport` →
/// `[Italia, Sport]`). Empty segments are discarded.
List<String> splitGroupPath(String? raw, Iterable<String> separators) {
  if (raw == null) return const [];
  var parts = [raw];
  for (final sep in separators) {
    parts = parts.expand((p) => p.split(sep)).toList();
  }
  return parts
      .map((p) => p.trim().replaceAll(RegExp(r'\s+'), ' '))
      .where((p) => p.isNotEmpty)
      .toList();
}

const _heights = {
  'lq': 360, 'sd': 480, '480p': 480, '576p': 576, '576i': 576, //
  'hd': 720, '720': 720, '720p': 720, '720i': 720,
  'fhd': 1080, '1080': 1080, '1080p': 1080, '1080i': 1080,
  'qhd': 1440, '2k': 1440, '1440p': 1440,
  'uhd': 2160, '4k': 2160, '2160p': 2160, '8k': 4320,
};

/// Height promised by a name (`Uno 4K`, `Due FHD`), `null` if it says nothing.
/// Same cases as `declared` in `tv/ui/saver.js`: see
/// `test/declared_heights.json`.
int? declaredHeight(String name) {
  final words = const NameNormalizer().words(name);
  int? found;
  for (final (i, w) in words.indexed) {
    final before = i == 0 ? '' : words[i - 1];
    final own = switch (w) {
      'hd' when before == 'full' => 1080,
      'hd' when before == 'ultra' => 2160,
      _ => _heights[w],
    };
    if (own != null && own > (found ?? 0)) found = own;
  }
  return found;
}
