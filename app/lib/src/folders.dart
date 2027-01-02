// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:storage_core/storage_core.dart';

import 'device_class.dart';

/// The app's folders on phones and TVs, where the system decides them.
/// Computers use the usual ones ([DataDir.resolve]).
final class AppFolders {
  const AppFolders({
    required this.data,
    this.videos,
    this.pictures,
    this.vpnHelper,
    this.package,
  });

  final DataDir data;

  /// For recordings and screenshots (`null` = the user's folders).
  final String? videos;
  final String? pictures;

  /// VPN program inside the APK (`null` = not there, or looked for next to the
  /// app). It is named like a library because Android only extracts those.
  final String? vpnHelper;

  /// This app's APK, to give to other devices.
  final String? package;

  static bool get mobile =>
      pretendMobile ?? (Platform.isAndroid || Platform.isIOS);

  /// For the tests: as on a phone.
  @visibleForTesting
  static bool? pretendMobile;

  /// Copies of the files chosen on phones and TVs, see `pickFile`.
  Directory get picked => Directory('${data.root}/file');

  /// Deletes [path] if it is one of the copies in [picked]: nobody needs it any
  /// more. Any other file belongs to the user.
  static Future<void> forgetPicked(String path) async {
    if (!mobile || path.isEmpty) return;
    try {
      final file = File(path), copies = (await find()).picked;
      if (FileSystemEntity.identicalSync(file.parent.path, copies.path)) {
        file.deleteSync();
      }
    } on Object {
      // Already gone.
    }
  }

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
