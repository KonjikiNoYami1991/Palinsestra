// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';
import 'normalize.dart';

/// Con che ordine si vede «Tutti» in una playlist.
enum AllOrder {
  /// Numeri della TV: per la playlist è scelto un Paese o una regione.
  lcn,

  /// Nessun LCN scelto: i numeri della playlist e quelli dati a mano.
  number,

  /// Nessun canale ha un numero: resta l'ordine della playlist.
  list,
}

/// «Tutti»: i canali di una playlist, ognuno una volta sola, per numero; chi
/// non ha un numero resta in fondo, nell'ordine della playlist.
///
/// [numbered] dice chi ha un numero che conta: in ordine LCN un `tvg-chno`
/// che non è un LCN non basta. Ogni elemento del risultato sono le presenze
/// dello stesso canale in gruppi diversi (di solito una sola): si uniscono con
/// [JoinedChannel].
///
/// Stesse regole di `everyChannel` in `tv/webos/service/view.js`.
List<List<T>> allInOrder<T>(
  Iterable<T> channels, {
  required ChannelNode Function(T c) node,
  required num? Function(ChannelNode c) numberOf,
  bool Function(ChannelNode c)? numbered,
  NameNormalizer normalizer = const NameNormalizer(),
}) {
  final byKey = <String, List<List<T>>>{};
  final all = <List<T>>[];
  for (final c in channels) {
    final n = node(c);
    final same = byKey[n.key.value] ??= [];
    // Lo stesso `tvg-id` su nomi diversi è un errore della lista: sono canali
    // diversi, come in `LibraryBuilder`.
    final found = same.isEmpty
        ? null
        : same
              .where((s) => _sameName(node(s.first), n, normalizer))
              .firstOrNull;
    if (found != null) {
      found.add(c);
    } else {
      final fresh = [c];
      same.add(fresh);
      all.add(fresh);
    }
  }
  final first = <(num, int, List<T>)>[];
  final rest = <List<T>>[];
  for (final (i, c) in all.indexed) {
    final n = node(c.first);
    final number = numbered?.call(n) ?? true ? numberOf(n) : null;
    if (number == null) {
      rest.add(c);
    } else {
      first.add((number, i, c));
    }
  }
  first.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return [for (final (_, _, c) in first) c, ...rest];
}

bool _sameName(ChannelNode a, ChannelNode b, NameNormalizer norm) =>
    a.primary.nameKey == b.primary.nameKey ||
    norm.identityKey(a.name) == norm.identityKey(b.name);

/// Lo stesso canale preso da più gruppi, con le varianti di tutti.
class JoinedChannel extends ChannelNode {
  JoinedChannel(this.parts)
    : super(parts.first.key, [
        for (final blocked in [false, true])
          for (final p in parts)
            for (final v in p.variants)
              if (v.geoBlocked == blocked) v,
      ]);

  final List<ChannelNode> parts;

  /// Le classi di failover valgono dentro un gruppo: tra gruppi diversi la
  /// certezza la dà solo lo stesso `tvg-id`.
  @override
  List<ChannelVariant> failoverCandidates(ChannelVariant current) {
    final own = parts.where((p) => p.variants.contains(current)).firstOrNull;
    final safe = {...?own?.failoverCandidates(current)};
    return [
      for (final v in variants)
        if (safe.contains(v) ||
            (own != null &&
                current.tvgId != null &&
                v.tvgId == current.tvgId &&
                !v.excludedFromFailover &&
                !own.variants.contains(v)))
          v,
    ];
  }
}
