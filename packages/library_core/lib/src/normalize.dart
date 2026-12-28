// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'marks.dart';

/// Normalizzazione dei nomi di canali e gruppi.
///
/// La chiave del nome serve **solo** al raggruppamento visivo delle varianti
/// nell'albero (`Rai 1`, `Rai 1 HD`, `RAI 1 FHD` → un nodo). Non basta mai
/// da sola per il failover: per quello servono `tvg-id` uguali o una
/// conferma dell'utente (vedi `ChannelNode.failoverCandidates`).
///
/// È volutamente prudente: toglie solo i marcatori di qualità **in coda** o
/// tra parentesi, e lascia intatto tutto ciò che distingue canali diversi
/// (`+1`, `TGR Lazio`, prefissi di paese come `IT:`, `Canal+`).
class NameNormalizer {
  const NameNormalizer({this.qualityTokens = defaultQualityTokens});

  /// Marcatori di qualità o di "copia" che non cambiano il canale.
  static const defaultQualityTokens = <String>{
    'sd', 'hd', 'fhd', 'uhd', 'qhd', 'hq', 'lq', //
    '2k', '4k', '8k', 'hdr', 'hevc', 'h264', 'h265', 'avc', 'av1',
    '480p', '576p', '576i', '720p', '1080p', '1080i', '2160p',
    '25fps', '30fps', '50fps', '60fps',
    'backup', 'alt', 'bk',
  };

  final Set<String> qualityTokens;

  static const _charMap = {
    // Lettere in apice usate per decorare i nomi (ᴴᴰ, ᶠᴴᴰ, ᵁᴴᴰ…).
    'ᴴ': 'h', 'ᴰ': 'd', 'ᶠ': 'f', 'ᵁ': 'u', 'ˢ': 's', 'ᴷ': 'k', 'ᴿ': 'r', //
    '⁰': '0', '¹': '1', '²': '2', '³': '3', '⁴': '4', '⁵': '5', '⁶': '6',
    '⁷': '7', '⁸': '8', '⁹': '9',
    // Accenti più comuni.
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c', 'ß': 'ss',
  };

  static final _brackets = RegExp(r'[(\[{]([^)\]}]*)[)\]}]');
  // Lettere e cifre di ogni alfabeto: con le sole latine «НТВ» e «Матч ТВ»
  // resterebbero senza nome, e sembrerebbero lo stesso canale.
  static final _tokens = RegExp(r'[\p{L}\p{M}\p{N}]+|\+\d*', unicode: true);
  static final _letterDigit = RegExp(
    r'(?<=[\p{L}\p{M}])(?=\d)|(?<=\d)(?=\p{L})',
    unicode: true,
  );
  static final _countryPrefix = RegExp(r'^\s*[a-z]{2,3}\s*[:|]\s*(?=\S)');

  /// Parole che, tra due voci con lo stesso `tvg-id`, non fanno differenza.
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

  /// Chiave di raggruppamento del nome di un canale.
  String channelKey(String name) {
    var s = _fold(NameMarks.bare(name)).replaceAll(RegExp(r'h\.26'), 'h26');
    // Parentesi composte solo da marcatori di qualità: via; le altre restano
    // come parole normali (`Rai 3 (TGR Lazio)` = `Rai 3 TGR Lazio`).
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
    // Solo simboli: il nome com'è, o si confonderebbe con altri.
    if (tokens.isEmpty) return s.trim();
    // `Rai1` = `Rai 1`: separa lettere e cifre attaccate.
    return tokens.expand((t) => t.split(_letterDigit)).join(' ');
  }

  /// Nome ridotto all'osso, per capire se due voci con lo **stesso**
  /// `tvg-id` sono lo stesso canale: `IT: Rai Uno TV` = `Rai 1`. Molte liste
  /// ripetono un id su canali diversi (`Sports 1` e `Sports 2`, edizioni
  /// regionali, `+1`): lì la chiave è diversa e non vanno uniti.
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

  /// Parole del nome, in minuscolo e senza decorazioni (`RAI 1 ᴴᴰ` →
  /// `rai`, `1`, `hd`): per riconoscere i marcatori di qualità.
  List<String> words(String name) => [
    for (final t in _tokens.allMatches(_fold(name))) t[0]!,
  ];

  /// Chiave di un segmento di gruppo: minuscole e spazi compattati.
  String groupKey(String segment) =>
      _fold(segment).trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Testo in minuscolo con accenti e lettere decorative semplificati, per
  /// confronti e ordinamenti (non cambia mai i nomi mostrati).
  String fold(String s) => _fold(s);

  String _fold(String s) {
    final lower = s.toLowerCase();
    final out = StringBuffer();
    for (final rune in lower.runes) {
      // Accenti scritti come segni a parte.
      if (rune >= 0x300 && rune <= 0x36f) continue;
      final ch = String.fromCharCode(rune);
      out.write(_charMap[ch] ?? ch);
    }
    return out.toString();
  }
}

/// Divide il nome di un gruppo in segmenti gerarchici
/// (`Italia | Sport` → `[Italia, Sport]`). Segmenti vuoti scartati.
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
