// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Profilo di sorgenti: un insieme di playlist da tenere attive insieme
/// (per esempio "Casa" o "Sport"), da cambiare con un clic.
///
/// Il profilo dice solo **quali** playlist sono attive: le playlist, le
/// regole e le scelte restano quelle di sempre. Non c'è un "profilo attivo"
/// salvato a parte: è attivo il profilo che corrisponde alle playlist
/// accese ora ([matches]), così una modifica a mano non lascia mai
/// un'indicazione sbagliata.
final class SourceProfile {
  const SourceProfile(this.id, this.name, this.sources);

  final int id;
  final String name;

  /// Id delle playlist attive con questo profilo.
  final Set<String> sources;

  /// Vero se le playlist accese ([enabled]) sono esattamente quelle del
  /// profilo, contando solo quelle che esistono ancora ([existing]).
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

/// Il profilo che corrisponde alle playlist accese ora, se c'è.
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
