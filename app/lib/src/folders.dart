// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:storage_core/storage_core.dart';

import 'device_class.dart';

/// Cartelle dell'app su telefoni e TV, dove le decide il sistema. Sui
/// computer si usano quelle solite ([DataDir.resolve]).
final class AppFolders {
  const AppFolders({
    required this.data,
    this.videos,
    this.pictures,
    this.vpnHelper,
    this.package,
  });

  final DataDir data;

  /// Per le registrazioni e le istantanee (`null` = le cartelle dell'utente).
  final String? videos;
  final String? pictures;

  /// Programma della VPN dentro l'APK (`null` = non c'è, o si cerca accanto
  /// all'app). Si chiama come una libreria perché Android estrae solo quelle.
  final String? vpnHelper;

  /// L'APK di quest'app, da dare ad altri dispositivi.
  final String? package;

  static bool get mobile => Platform.isAndroid || Platform.isIOS;

  static Future<AppFolders> find() async {
    if (!mobile) return AppFolders(data: DataDir.resolve());
    const channel = MethodChannel('palinsestra/window');
    if (Platform.isAndroid) {
      isTvDevice = await channel.invokeMethod<bool>('isTv') ?? false;
    }
    final found = await channel.invokeMapMethod<String, String>('folders');
    return AppFolders(
      data: DataDir.resolve(root: found!['data'], cache: found['cache']),
      videos: found['videos'],
      pictures: found['pictures'],
      package: found['package'],
      vpnHelper: switch (found['programs']) {
        final dir? when File('$dir/libpalinsestra_vpn.so').existsSync() =>
          '$dir/libpalinsestra_vpn.so',
        _ => null,
      },
    );
  }
}
