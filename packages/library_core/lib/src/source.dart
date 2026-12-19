// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// Tipo di sorgente di una playlist.
/// Tipo di sorgente: file locale, link remoto, o playlist derivata (copia
/// logica di altre playlist, vedi `derived.dart`: non si scarica, si
/// ricava dalle madri).
enum SourceKind { file, url, derived }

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
    this.adaptive = true,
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

  /// Aggiornamento adattivo (solo per i link con un intervallo): impara
  /// quanto spesso la playlist cambia davvero e regola l'intervallo
  /// (vedi `AdaptiveRefresh`). Disattivato: sempre esattamente
  /// [refreshInterval].
  final bool adaptive;

  /// Copia con alcuni campi cambiati.
  PlaylistSource copyWith({
    String? name,
    SourceKind? kind,
    String? location,
    bool? enabled,
    int? priority,
    Duration? refreshInterval,
    String? userAgent,
    bool? adaptive,
  }) => PlaylistSource(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    location: location ?? this.location,
    enabled: enabled ?? this.enabled,
    priority: priority ?? this.priority,
    refreshInterval: refreshInterval ?? this.refreshInterval,
    userAgent: userAgent ?? this.userAgent,
    adaptive: adaptive ?? this.adaptive,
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
      other.refreshInterval == refreshInterval &&
      other.adaptive == adaptive;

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
    adaptive,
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
    this.nextInterval,
    this.unchanged = 0,
    this.serverFresh,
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

  /// Intervallo imparato dall'aggiornamento adattivo (`null` = non ancora
  /// imparato: vale quello scelto).
  final Duration? nextInterval;

  /// Controlli riusciti di fila senza cambiamenti (0 dopo un cambiamento).
  final int unchanged;

  /// Per quanto il server ha dichiarato valida l'ultima risposta.
  final Duration? serverFresh;

  /// Copia per un controllo fallito: tiene tutto e aggiunge l'errore.
  SourceStatus withError(String message, DateTime at) => SourceStatus(
    fetchedUrl: fetchedUrl,
    etag: etag,
    lastModified: lastModified,
    fileModified: fileModified,
    fileSize: fileSize,
    checkedAt: checkedAt,
    updatedAt: updatedAt,
    entries: entries,
    error: message,
    errorAt: at,
    nextInterval: nextInterval,
    unchanged: unchanged,
    serverFresh: serverFresh,
  );

  @override
  String toString() =>
      'SourceStatus(voci: $entries, controllo: $checkedAt, errore: $error)';
}
