// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Profile of sources: a set of playlists to keep on together (for example
/// "Home" or "Sport"), switched with one click.
///
/// The profile only says **which** playlists are on: playlists, rules and
/// choices stay the usual ones. There is no separately saved "active profile":
/// the active one is the profile that matches the playlists on right now
/// ([matches]), so a manual change never leaves a wrong indication.
final class SourceProfile {
  const SourceProfile(this.id, this.name, this.sources);

  final int id;
  final String name;

  /// Ids of the playlists that are on with this profile.
  final Set<String> sources;

  /// True if the playlists that are on ([enabled]) are exactly the profile's,
  /// counting only those that still exist ([existing]).
  bool matches(Set<String> enabled, Set<String> existing) {
    final mine = sources.intersection(existing);
    return mine.isNotEmpty &&
        mine.length == enabled.length &&
        mine.containsAll(enabled);
  }

  @override
  bool operator ==(Object other) =>
      other is SourceProfile &&
      other.id == id &&
      other.name == name &&
      other.sources.length == sources.length &&
      other.sources.containsAll(sources);

  @override
  int get hashCode => Object.hash(id, name, sources.length);

  @override
  String toString() => 'SourceProfile($id, $name, $sources)';
}

/// The profile matching the playlists on right now, if any.
SourceProfile? activeProfile(
  List<SourceProfile> profiles,
  Set<String> enabled,
  Set<String> existing,
) {
  for (final p in profiles) {
    if (p.matches(enabled, existing)) return p;
  }
  return null;
}
