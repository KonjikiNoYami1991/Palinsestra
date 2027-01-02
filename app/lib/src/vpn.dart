// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart' show SecretStore;
import 'package:storage_core/storage_core.dart';

export 'package:backend_core/backend_core.dart'
    show VpnException, VpnLoginNeeded, VpnProfile, VpnRule, VpnState;

/// The app's VPNs ([VpnService]), for the interface to listen to.
class VpnController extends VpnService with ChangeNotifier {
  VpnController._(
    super.file, {
    required super.secrets,
    required super.apply,
    super.helper,
    super.environment,
  }) : super(log: debugPrint);

  /// [ready] must be awaited before any download. [apply] takes the rules to
  /// all isolates; [helper] is the support program, if it is not next to the
  /// app.
  static Future<VpnController> load(
    File file, {
    required SecretStore secrets,
    required Future<void> Function(NetworkRoutes routes) apply,
    String? helper,
    Map<String, String>? environment,
  }) async {
    final vpn = VpnController._(
      file,
      secrets: secrets,
      apply: apply,
      helper: helper,
      environment: environment,
    );
    await vpn.open();
    return vpn;
  }

  /// The last rule found by itself, to tell the user.
  final found = ValueNotifier<VpnRule?>(null);

  @override
  void foundRule(VpnRule rule) => found.value = rule;

  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }
}
