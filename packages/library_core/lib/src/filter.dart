// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';

/// What to do with the groups that appear in a playlist **after** the user
/// chose what to import.
enum NewGroupPolicy {
  /// They are imported (default: nothing disappears without the user knowing).
  include,

  /// They are kept out until the user chooses them.
  exclude,
}

/// Partial import of a source: what to keep out of the library.
///
/// It is a **rule**, not a copy: it is reapplied at every update of the
/// playlist. Groups are given as `GroupNode.pathKey` (normalised keys, hence
/// immune to case and spaces); excluding a group also excludes its subgroups.
/// Excluded variants are also those "hidden" by the duplicate cleanup.
class SourceFilter {
  const SourceFilter({
    this.excludedGroups = const {},
    this.excludedVariants = const {},
    this.knownGroups = const {},
    this.newGroups = NewGroupPolicy.include,
  });

  /// New source waiting for the user's choice: nothing gets in (every group,
  /// root included, counts as "new" and excluded).
  const SourceFilter.pending()
    : excludedGroups = const {},
      excludedVariants = const {},
      knownGroups = const {pendingMarker},
      newGroups = NewGroupPolicy.exclude;

  static const none = SourceFilter();

  /// The only known group of a source still waiting for the choice.
  static const pendingMarker = '\u0000in-attesa';

  /// The source is still waiting for the user to choose what to import.
  bool get isPending =>
      knownGroups.length == 1 && knownGroups.first == pendingMarker;

  final Set<String> excludedGroups;
  final Set<VariantKey> excludedVariants;

  /// Groups present when the user chose (to recognise the new ones).
  final Set<String> knownGroups;
  final NewGroupPolicy newGroups;

  bool get isEmpty =>
      excludedGroups.isEmpty &&
      excludedVariants.isEmpty &&
      newGroups == NewGroupPolicy.include;

  /// Is group [pathKey] new with respect to the user's choice?
  bool isNewGroup(String pathKey) =>
      knownGroups.isNotEmpty && !knownGroups.contains(pathKey);

  /// Is group [pathKey] (and hence all its content) excluded?
  bool excludesGroup(String pathKey) {
    // The group itself or one of those that contain it.
    if (excludedGroups.isNotEmpty) {
      const separator = GroupNode.pathKeySeparator;
      if (excludedGroups.contains(pathKey)) return true;
      for (
        var i = pathKey.indexOf(separator);
        i >= 0;
        i = pathKey.indexOf(separator, i + separator.length)
      ) {
        if (excludedGroups.contains(pathKey.substring(0, i))) return true;
      }
    }
    return newGroups == NewGroupPolicy.exclude && isNewGroup(pathKey);
  }

  /// Does entry [key] of group [groupPathKey] stay out of the library?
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

  /// JSON form (history of choices, export).
  Map<String, Object?> toJson() => {
    'excludedGroups': excludedGroups.toList(),
    'excludedVariants': [
      for (final v in excludedVariants) [v.title, v.ordinal],
    ],
    'knownGroups': knownGroups.toList(),
    'newGroups': newGroups.name,
  };

  /// From [toJson]; the entries belong to source [sourceId].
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
      'SourceFilter(excluded groups: ${excludedGroups.length}, excluded '
      'entries: ${excludedVariants.length}, new: ${newGroups.name})';
}
