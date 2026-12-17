// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// Tipo di sorgente di una playlist.
enum SourceKind { file, url }

/// Una sorgente della libreria: un file locale o un link remoto.
/// File e link si possono mescolare liberamente nella stessa libreria.
class PlaylistSource {
  const PlaylistSource({
    required this.id,
    required this.name,
    required this.kind,
    required this.location,
    this.enabled = true,
    this.priority = 0,
    this.refreshInterval,
    this.userAgent,
  });

  /// Identificativo stabile (non cambia se l'utente rinomina la sorgente).
  final String id;
  final String name;
  final SourceKind kind;

  /// Percorso del file oppure URL.
  final String location;
  final bool enabled;

  /// Priorità: il valore più **basso** viene prima (stessa convenzione di
  /// `epg_core`). A parità vale l'ordine in cui le sorgenti sono elencate.
  final int priority;

  /// Intervallo di aggiornamento; `null` = solo manuale.
  final Duration? refreshInterval;

  /// User-Agent da usare per questa sorgente (alcuni server lo richiedono);
  /// `null` = quello predefinito del programma. Non è un segreto: le
  /// credenziali vere vanno nel portachiavi, non qui.
  final String? userAgent;

  /// Copia con alcuni campi cambiati.
  PlaylistSource copyWith({
    String? name,
    SourceKind? kind,
    String? location,
    bool? enabled,
    int? priority,
    Duration? refreshInterval,
    String? userAgent,
  }) => PlaylistSource(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    location: location ?? this.location,
    enabled: enabled ?? this.enabled,
    priority: priority ?? this.priority,
    refreshInterval: refreshInterval ?? this.refreshInterval,
    userAgent: userAgent ?? this.userAgent,
  );

  /// Vero se cambia **cosa** si scarica (indirizzo, tipo, User-Agent):
  /// serve ricaricare. Nome, priorità e abilitazione cambiano solo la vista.
  bool sameFetchAs(PlaylistSource o) =>
      o.id == id &&
      o.kind == kind &&
      o.location == location &&
      o.userAgent == userAgent;

  @override
  bool operator ==(Object other) =>
      other is PlaylistSource &&
      sameFetchAs(other) &&
      other.name == name &&
      other.enabled == enabled &&
      other.priority == priority &&
      other.refreshInterval == refreshInterval;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    location,
    enabled,
    priority,
    refreshInterval,
    userAgent,
  );

  @override
  String toString() => 'PlaylistSource($id, $name, priorità $priority)';
}

/// Una sorgente insieme al documento M3U già letto.
class LoadedPlaylist {
  const LoadedPlaylist(this.source, this.document);

  final PlaylistSource source;
  final M3uDocument document;
}

/// Stato dell'ultimo caricamento di una sorgente (per il menù Playlist e per
/// gli aggiornamenti condizionali).
final class SourceStatus {
  const SourceStatus({
    this.fetchedUrl,
    this.etag,
    this.lastModified,
    this.fileModified,
    this.fileSize,
    this.checkedAt,
    this.updatedAt,
    this.entries,
    this.error,
    this.errorAt,
  });

  /// URL da cui viene la copia in cache (i validatori valgono solo per lui).
  final String? fetchedUrl;

  /// Validatori HTTP della copia in cache.
  final String? etag;
  final String? lastModified;

  /// Data di modifica e dimensione del file locale all'ultima lettura.
  final DateTime? fileModified;
  final int? fileSize;

  /// Ultimo controllo riuscito (anche "non modificato").
  final DateTime? checkedAt;

  /// Ultima volta che il contenuto è cambiato.
  final DateTime? updatedAt;

  /// Numero di canali (voci) dell'ultima copia valida.
  final int? entries;

  /// Ultimo errore (senza credenziali) e quando; `null` se l'ultimo
  /// tentativo è riuscito.
  final String? error;
  final DateTime? errorAt;

  @override
  String toString() =>
      'SourceStatus(voci: $entries, controllo: $checkedAt, errore: $error)';
}
