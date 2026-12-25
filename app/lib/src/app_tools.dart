// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'updater.dart';
import 'vpn.dart';

/// Operazioni sull'app intera, preparate in `main.dart` e usate dalle
/// Impostazioni.
final class AppTools {
  const AppTools({
    required this.backup,
    required this.restore,
    required this.quit,
    required this.checkWorldLive,
    this.vpn,
    this.updater,
  });

  /// Salva un backup dentro la cartella indicata; restituisce dov'è.
  final Future<String> Function(String folder) backup;

  /// Prepara il ripristino per la prossima apertura. Lancia
  /// [FormatException] con un messaggio da mostrare.
  final Future<void> Function(String folder) restore;
  final Future<void> Function() quit;

  /// Prova il componente WorldLiveTV: `null` = pronto, altrimenti che cosa
  /// manca.
  final Future<String?> Function() checkWorldLive;

  /// La VPN dell'app (senza: niente voci nelle impostazioni).
  final VpnController? vpn;

  /// Aggiornamenti (senza: questa copia non viene dallo script
  /// d'installazione).
  final AppUpdater? updater;
}
