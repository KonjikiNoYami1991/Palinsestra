// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';

/// Perché un insieme di voci è considerato doppione.
enum DuplicateReason {
  /// Stesso indirizzo dello stream: certamente la stessa cosa.
  sameUrl,

  /// Stesso `tvg-id` in gruppi diversi: certamente lo stesso canale.
  sameTvgId,

  /// Stesso nome normalizzato, senza `tvg-id` che lo confermi: **solo una
  /// proposta**, mai da unire senza la conferma dell'utente.
  similarName;

  /// I doppioni certi si possono nascondere in blocco; i simili no.
  bool get isCertain => this != similarName;
}

/// Una voce della libreria con il gruppo in cui si trova.
class DuplicateMember {
  const DuplicateMember(this.group, this.node, this.variant);

  final GroupNode group;
  final ChannelNode node;
  final ChannelVariant variant;

  VariantKey get key => variant.key;

  @override
  String toString() => 'DuplicateMember(${group.pathKey}: ${variant.title})';
}

/// Un insieme di voci doppie. La prima è quella da tenere (ordine della
/// playlist: sorgente con priorità più alta, poi prima apparizione).
class DuplicateSet {
  DuplicateSet(this.reason, this.members);

  final DuplicateReason reason;
  final List<DuplicateMember> members;

  DuplicateMember get keep => members.first;

  /// Le voci che "Nascondi i doppioni" toglierebbe. Per `tvg-id` e nome si
  /// toglie il canale negli altri gruppi, non le varianti del nodo tenuto
  /// (servono al failover); per indirizzo anche quelle.
  Iterable<DuplicateMember> get extras => reason == DuplicateReason.sameUrl
      ? members.skip(1)
      : members.where((m) => !identical(m.node, keep.node));

  /// Identità stabile (per ricordare i "tieni separati"): cambia se cambiano
  /// le voci coinvolte, così un doppione nuovo viene riproposto.
  String get id {
    final keys = [
      for (final m in members)
        '${m.key.sourceId}\u001f${m.key.title}\u001f${m.key.ordinal}',
    ]..sort();
    return '${reason.name}\u001e${keys.join('\u001e')}';
  }

  @override
  String toString() => 'DuplicateSet(${reason.name}, ${members.length} voci)';
}

/// Trova i doppioni della libreria, dal più certo al meno certo.
///
/// Ogni voce compare al più in un insieme (quello del motivo più certo).
/// Le varianti già unite in un nodo per `tvg-id` o nome **non** sono doppioni
/// (servono al failover), a meno che puntino allo stesso indirizzo.
/// [dismissed] sono gli [DuplicateSet.id] che l'utente ha deciso di tenere.
List<DuplicateSet> findDuplicates(
  ChannelLibrary library, {
  Set<String> dismissed = const {},
}) {
  final all = <DuplicateMember>[];
  void walk(GroupNode g) {
    for (final n in g.channels) {
      for (final v in n.variants) {
        all.add(DuplicateMember(g, n, v));
      }
    }
    g.groups.forEach(walk);
  }

  walk(library.root);
  all.sort((a, b) => a.variant.order.compareTo(b.variant.order));

  final used = <VariantKey>{};
  final result = <DuplicateSet>[];

  void collect(
    DuplicateReason reason,
    String? Function(DuplicateMember) keyOf, {
    bool Function(List<DuplicateMember>)? accept,
  }) {
    final buckets = <String, List<DuplicateMember>>{};
    for (final m in all) {
      if (used.contains(m.key)) continue;
      final k = keyOf(m);
      if (k != null) buckets.putIfAbsent(k, () => []).add(m);
    }
    for (final members in buckets.values) {
      if (members.length < 2) continue;
      if (accept != null && !accept(members)) continue;
      final set = DuplicateSet(reason, members);
      // Anche se "tenuti separati", non si ripropongono per un motivo più
      // debole: l'utente li ha già visti.
      used.addAll(members.map((m) => m.key));
      if (!dismissed.contains(set.id)) result.add(set);
    }
  }

  collect(DuplicateReason.sameUrl, (m) => streamUrlKey(m.variant.entry.url));
  collect(
    DuplicateReason.sameTvgId,
    (m) => m.variant.tvgId,
    // Stesso id nello stesso nodo = varianti di failover, non doppioni.
    accept: (ms) => ms.map((m) => m.node).toSet().length > 1,
  );
  collect(
    DuplicateReason.similarName,
    (m) => m.variant.nameKey.isEmpty ? null : m.variant.nameKey,
    accept: (ms) {
      if (ms.map((m) => m.node).toSet().length < 2) return false;
      // `tvg-id` diversi = canali diversi (es. regionali): niente proposta.
      final ids = {for (final m in ms) ?m.variant.tvgId};
      return ids.length < 2;
    },
  );
  return result;
}

/// Indirizzo confrontabile: senza spazi e senza frammento, schema e host in
/// minuscolo (il percorso può distinguere maiuscole).
String? streamUrlKey(String s) {
  if (s.isEmpty) return null;
  final uri = Uri.tryParse(s);
  if (uri == null || !uri.hasScheme) return s;
  return uri.removeFragment().replace(host: uri.host.toLowerCase()).toString();
}
