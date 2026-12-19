// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'model.dart';
import 'normalize.dart';

/// Regole dell'utente che correggono la costruzione automatica dell'albero.
class LibraryRules {
  const LibraryRules({
    this.groupSeparators = const ['|', '/', '›'],
    this.normalizer = const NameNormalizer(),
    this.confirmedLinks = const [],
    this.splitVariants = const {},
    this.excludedFromFailover = const {},
    this.preferredVariants = const {},
    this.customOrders = const {},
    this.sourceFilters = const {},
  });

  /// Separatori che creano la gerarchia dei gruppi.
  final List<String> groupSeparators;
  final NameNormalizer normalizer;

  /// Insiemi di varianti che l'utente ha confermato come **stesso canale**:
  /// vengono unite nello stesso nodo e possono fare failover tra loro.
  final List<Set<VariantKey>> confirmedLinks;

  /// "Separa" manuale: queste varianti restano sempre in un nodo a sé.
  final Set<VariantKey> splitVariants;

  /// Varianti mai usate come destinazione del failover.
  final Set<VariantKey> excludedFromFailover;

  /// Variante preferita per canale: diventa la prima del nodo.
  final Map<ChannelKey, VariantKey> preferredVariants;

  /// Ordine personalizzato dei canali per gruppo (`GroupNode.pathKey`).
  final Map<String, List<ChannelKey>> customOrders;

  /// Importazione parziale per sorgente (id → filtro); assente = tutto.
  final Map<String, SourceFilter> sourceFilters;
}
