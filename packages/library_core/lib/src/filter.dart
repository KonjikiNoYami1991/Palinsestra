// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';

/// Cosa fare con i gruppi comparsi in una playlist **dopo** che l'utente ha
/// scelto cosa importare.
enum NewGroupPolicy {
  /// Si importano (predefinito: niente sparisce senza che l'utente lo sappia).
  include,

  /// Si tengono fuori finché l'utente non li sceglie.
  exclude,
}

/// Importazione parziale di una sorgente: cosa tenere fuori dalla libreria.
///
/// È una **regola**, non una copia: si riapplica a ogni aggiornamento della
/// playlist. I gruppi si indicano con `GroupNode.pathKey` (chiavi
/// normalizzate, quindi immuni a maiuscole e spazi); escludere un gruppo
/// esclude anche i suoi sottogruppi. Le varianti escluse sono anche quelle
/// "nascoste" dalla pulizia dei doppioni.
class SourceFilter {
  const SourceFilter({
    this.excludedGroups = const {},
    this.excludedVariants = const {},
    this.knownGroups = const {},
    this.newGroups = NewGroupPolicy.include,
  });

  /// Nuova sorgente in attesa della scelta dell'utente: non entra nulla
  /// (ogni gruppo, radice compresa, risulta "nuovo" ed escluso).
  const SourceFilter.pending()
    : excludedGroups = const {},
      excludedVariants = const {},
      knownGroups = const {_pendingMarker},
      newGroups = NewGroupPolicy.exclude;

  static const none = SourceFilter();
  static const _pendingMarker = '\u0000in-attesa';

  /// La sorgente aspetta ancora che l'utente scelga cosa importare.
  bool get isPending =>
      knownGroups.length == 1 && knownGroups.first == _pendingMarker;

  final Set<String> excludedGroups;
  final Set<VariantKey> excludedVariants;

  /// Gruppi presenti quando l'utente ha scelto (per riconoscere i nuovi).
  final Set<String> knownGroups;
  final NewGroupPolicy newGroups;

  bool get isEmpty =>
      excludedGroups.isEmpty &&
      excludedVariants.isEmpty &&
      newGroups == NewGroupPolicy.include;

  /// Il gruppo [pathKey] è nuovo rispetto alla scelta dell'utente?
  bool isNewGroup(String pathKey) =>
      knownGroups.isNotEmpty && !knownGroups.contains(pathKey);

  /// Il gruppo [pathKey] (e quindi tutto il suo contenuto) è escluso?
  bool excludesGroup(String pathKey) {
    for (final g in excludedGroups) {
      if (pathKey == g ||
          pathKey.startsWith('$g${GroupNode.pathKeySeparator}')) {
        return true;
      }
    }
    return newGroups == NewGroupPolicy.exclude && isNewGroup(pathKey);
  }

  /// La voce [key] del gruppo [groupPathKey] resta fuori dalla libreria?
  bool excludes(VariantKey key, String groupPathKey) =>
      excludedVariants.contains(key) || excludesGroup(groupPathKey);

  SourceFilter copyWith({
    Set<String>? excludedGroups,
    Set<VariantKey>? excludedVariants,
    Set<String>? knownGroups,
    NewGroupPolicy? newGroups,
  }) => SourceFilter(
    excludedGroups: excludedGroups ?? this.excludedGroups,
    excludedVariants: excludedVariants ?? this.excludedVariants,
    knownGroups: knownGroups ?? this.knownGroups,
    newGroups: newGroups ?? this.newGroups,
  );

  /// Forma JSON (cronologia delle scelte, esportazione).
  Map<String, Object?> toJson() => {
    'excludedGroups': excludedGroups.toList(),
    'excludedVariants': [
      for (final v in excludedVariants) [v.title, v.ordinal],
    ],
    'knownGroups': knownGroups.toList(),
    'newGroups': newGroups.name,
  };

  /// Da [toJson]; le voci appartengono alla sorgente [sourceId].
  factory SourceFilter.fromJson(String sourceId, Map<String, Object?> j) =>
      SourceFilter(
        excludedGroups: {
          ...(j['excludedGroups'] as List? ?? []).cast<String>(),
        },
        excludedVariants: {
          for (final v
              in (j['excludedVariants'] as List? ?? []).cast<List<Object?>>())
            VariantKey(sourceId, v[0] as String, v[1] as int),
        },
        knownGroups: {...(j['knownGroups'] as List? ?? []).cast<String>()},
        newGroups:
            NewGroupPolicy.values.asNameMap()[j['newGroups']] ??
            NewGroupPolicy.include,
      );

  @override
  bool operator ==(Object other) =>
      other is SourceFilter &&
      other.newGroups == newGroups &&
      _sameSet(other.excludedGroups, excludedGroups) &&
      _sameSet(other.excludedVariants, excludedVariants) &&
      _sameSet(other.knownGroups, knownGroups);

  @override
  int get hashCode => Object.hash(
    newGroups,
    Object.hashAllUnordered(excludedGroups),
    Object.hashAllUnordered(excludedVariants),
    Object.hashAllUnordered(knownGroups),
  );

  static bool _sameSet<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);

  @override
  String toString() =>
      'SourceFilter(gruppi esclusi: ${excludedGroups.length}, '
      'voci escluse: ${excludedVariants.length}, nuovi: ${newGroups.name})';
}
