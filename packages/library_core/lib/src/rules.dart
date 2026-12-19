// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'model.dart';
import 'normalize.dart';
import 'source_rules.dart';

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
    this.mergedSources = const [],
    this.sourceRules = const {},
    this.epgLinks = const {},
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

  /// Sorgenti che l'utente ha scelto di **unire** (gruppi con lo stesso nome
  /// fusi, canali uguali come varianti). Le altre restano separate: ognuna
  /// con i suoi gruppi e canali. Mai unione automatica.
  final List<Set<String>> mergedSources;

  /// Regole automatiche per sorgente (nascondi, rinomina, sposta),
  /// applicate dopo il filtro d'importazione, in ordine.
  final Map<String, List<SourceRule>> sourceRules;

  /// Abbinamenti scelti dall'utente tra voci e canali della guida EPG
  /// (solo guida, mai failover).
  final Map<VariantKey, String> epgLinks;

  /// Id dell'unità a cui appartiene la sorgente: `m<n>` se unita ad altre,
  /// altrimenti il suo stesso id.
  String unitOf(String sourceId) {
    for (var i = 0; i < mergedSources.length; i++) {
      if (mergedSources[i].length > 1 && mergedSources[i].contains(sourceId)) {
        return 'm$i';
      }
    }
    return sourceId;
  }
}
