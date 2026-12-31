// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

/// Which channels a linked Palinsestra Server takes through a VPN, for the
/// marks in the list. Asked for the first time a channel of that server is
/// shown, and again after a while or after a choice.
class ServerVpnMarks extends ChangeNotifier {
  static final instance = ServerVpnMarks();

  static const _fresh = Duration(minutes: 5);

  final _names = <Uri, Map<String, String>>{};
  final _asked = <Uri, DateTime>{};

  /// The VPN of a channel of the server (`null` = none, or not known yet).
  String? of(ServerVpn server) {
    final asked = _asked[server.base];
    if (asked == null || DateTime.now().difference(asked) > _fresh) {
      unawaited(refresh(server));
    }
    return _names[server.base]?[server.channelId];
  }

  Future<void> refresh(ServerVpn server) async {
    _asked[server.base] = DateTime.now();
    try {
      final names = await server.marks();
      if (mapEquals(names, _names[server.base])) return;
      _names[server.base] = names;
      notifyListeners();
    } on Exception {
      // Without the marks the list works just the same.
    }
  }
}
