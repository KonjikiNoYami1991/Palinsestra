// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'sort.dart';

/// Numeri dei canali, da digitare con tastiera o telecomando.
///
/// Regola, uguale ovunque:
/// 1. il numero dato dall'utente ([own], chiave del canale → numero);
/// 2. il `tvg-chno` della playlist; se due canali hanno lo stesso, vince il
///    primo nell'elenco in vista, poi il primo nella libreria;
/// 3. la posizione nell'elenco in vista (da 1), ma solo se nella libreria
///    nessun canale ha un `tvg-chno`: altrimenti chi non ha un numero ne
///    resta senza.
class ChannelNumbers {
  const ChannelNumbers([this.own = const {}]);

  final Map<String, int> own;

  /// Numero dell'utente o della playlist (`null` se non ne ha).
  num? of(ChannelNode c) => own[c.key.value] ?? channelNumber(c);

  /// Il canale che risponde a [n]: [visible] è l'elenco in vista, [all] tutta
  /// la libreria. `null` se non c'è.
  ChannelNode? find(
    int n, {
    required List<ChannelNode> visible,
    required Iterable<ChannelNode> all,
  }) {
    if (n <= 0) return null;
    for (final mine in [true, false]) {
      if (mine && !own.containsValue(n)) continue;
      for (final c in visible.followedBy(all)) {
        final given = own[c.key.value];
        if (mine ? given == n : given == null && channelNumber(c) == n) {
          return c;
        }
      }
    }
    final numbered = all.any((c) => channelNumber(c) != null);
    return !numbered && n <= visible.length ? visible[n - 1] : null;
  }
}
