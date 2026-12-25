// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'normalize.dart';

/// Ordinamento della vista dei canali. Il predefinito resta sempre l'ordine
/// della playlist: gli altri si usano solo se l'utente li sceglie, e non
/// cambiano né la playlist né l'ordine personalizzato salvato.
enum ChannelSort {
  /// Ordine della playlist (o personalizzato, se salvato).
  playlist,

  /// Alfabetico, senza maiuscole né accenti, con i numeri in ordine
  /// naturale (`Rai 2` prima di `Rai 10`).
  name,

  /// Per numero di canale (`tvg-chno`); chi non ce l'ha va in fondo.
  number,
}

/// Ordina [channels] secondo [sort]. L'ordinamento è **stabile**: a parità
/// di criterio resta l'ordine di partenza (quello della playlist).
List<ChannelNode> sortChannels(
  Iterable<ChannelNode> channels,
  ChannelSort sort, {
  NameNormalizer normalizer = const NameNormalizer(),
  num? Function(ChannelNode c) numberOf = channelNumber,
}) {
  final list = channels.toList();
  switch (sort) {
    case ChannelSort.playlist:
      return list;
    case ChannelSort.name:
      final keys = {
        for (final c in list) c: _nameParts(normalizer.fold(c.name).trim()),
      };
      return _stableSort(list, (a, b) => _compareParts(keys[a]!, keys[b]!));
    case ChannelSort.number:
      final nums = {for (final c in list) c: numberOf(c)};
      return _stableSort(list, (a, b) {
        final x = nums[a], y = nums[b];
        if (x == null || y == null) {
          return x == null ? (y == null ? 0 : 1) : -1;
        }
        return x.compareTo(y);
      });
  }
}

/// Numero di canale: il `tvg-chno` della prima variante che ne ha uno
/// valido (anche decimale, es. `5.1`). `null` se nessuna ce l'ha. I numeri
/// dati dall'utente stanno nell'app: chi li conosce passa il suo `numberOf`.
num? channelNumber(ChannelNode c) {
  for (final v in c.variants) {
    final raw = v.entry.tvgChno?.trim();
    if (raw == null) continue;
    final n = num.tryParse(raw.replaceAll(',', '.'));
    if (n != null && n.isFinite) return n;
  }
  return null;
}

List<ChannelNode> _stableSort(
  List<ChannelNode> list,
  int Function(ChannelNode, ChannelNode) compare,
) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, c) in indexed) c];
}

final _parts = RegExp(r'\d+|\D+');

/// Nome diviso in pezzi di cifre (confrontati come numeri) e di testo.
List<Object> _nameParts(String name) => [
  for (final m in _parts.allMatches(name))
    if (m[0]!.codeUnitAt(0) >= 0x30 && m[0]!.codeUnitAt(0) <= 0x39)
      BigInt.parse(m[0]!)
    else
      m[0]!,
];

int _compareParts(List<Object> a, List<Object> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final x = a[i], y = b[i];
    final int c;
    if (x is BigInt && y is BigInt) {
      c = x.compareTo(y);
    } else if (x is BigInt) {
      c = -1; // le cifre prima delle lettere
    } else if (y is BigInt) {
      c = 1;
    } else {
      c = (x as String).compareTo(y as String);
    }
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}
