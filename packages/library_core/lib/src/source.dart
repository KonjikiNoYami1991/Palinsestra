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

  @override
  String toString() => 'PlaylistSource($id, $name, priorità $priority)';
}

/// Una sorgente insieme al documento M3U già letto.
class LoadedPlaylist {
  const LoadedPlaylist(this.source, this.document);

  final PlaylistSource source;
  final M3uDocument document;
}
