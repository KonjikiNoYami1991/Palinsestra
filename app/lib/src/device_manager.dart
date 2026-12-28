// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

import 'list_sync.dart';
import 'tv_install.dart';

export 'package:backend_core/backend_core.dart'
    show DeviceException, FoundDevice, ManagedDevice;

/// I dispositivi collegati ([DeviceService]), da ascoltare nell'interfaccia.
class DeviceManager extends DeviceService with ChangeNotifier {
  DeviceManager({required super.vault, super.file, super.port, super.isMe})
    : super(log: debugPrint);

  /// Per mettere Palinsestra su una TV che non ce l'ha (`null` = questa copia
  /// non ha il componente che serve).
  InstallController? installer;

  static Future<DeviceManager> load(
    File file, {
    required CredentialVault vault,
    bool Function(Uri address)? isMe,
  }) async {
    final manager = DeviceManager(vault: vault, file: file, isMe: isMe);
    await manager.read();
    return manager;
  }

  @override
  ListSync? get sync => super.sync as ListSync?;

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
