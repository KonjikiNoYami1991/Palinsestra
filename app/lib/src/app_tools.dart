// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart' show WltvAddon;

import 'updater.dart';
import 'vpn.dart';

/// Operations on the whole app, prepared in `main.dart` and used by Settings.
final class AppTools {
  const AppTools({
    required this.backup,
    required this.restore,
    required this.quit,
    required this.checkWorldLive,
    this.vpn,
    this.updater,
    this.addon,
  }) : computer = true;

  /// On phones and TVs there are only the VPN and the exit: no folders or
  /// updates.
  const AppTools.mobile({required this.vpn, required this.quit, this.addon})
    : computer = false,
      backup = _none,
      restore = _none,
      checkWorldLive = _nothing,
      updater = null;

  static Future<Never> _none(String _) => throw UnsupportedError('mobile');
  static Future<Null> _nothing() async {}

  /// False with [AppTools.mobile].
  final bool computer;

  /// Saves a backup inside the given folder; returns where it is.
  final Future<String> Function(String folder) backup;

  /// Prepares the restore for the next start. Throws [FormatException] with a
  /// message to show.
  final Future<void> Function(String folder) restore;
  final Future<void> Function() quit;

  /// Tests the WorldLiveTV component: `null` = ready, otherwise what is
  /// missing.
  final Future<String?> Function() checkWorldLive;

  /// The app's VPN (without it: no entries in the settings).
  final VpnController? vpn;

  /// Updates (without it: this copy does not come from the install script).
  final AppUpdater? updater;

  /// The WorldLiveTV add-on, where its component is (without it: no entry).
  final WltvAddon? addon;
}
