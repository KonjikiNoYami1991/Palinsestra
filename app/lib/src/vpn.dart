// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart' show SecretStore;
import 'package:storage_core/storage_core.dart';

export 'package:backend_core/backend_core.dart'
    show VpnException, VpnLoginNeeded, VpnProfile, VpnRule, VpnState;

/// Le VPN dell'app ([VpnService]), da ascoltare nell'interfaccia.
class VpnController extends VpnService with ChangeNotifier {
  VpnController._(
    super.file, {
    required super.secrets,
    required super.apply,
    super.helper,
    super.environment,
  }) : super(log: debugPrint);

  /// Va aspettato prima di qualunque download. [apply] porta le regole a
  /// tutti gli isolate; [helper] è il programma d'appoggio, se non sta
  /// accanto all'app.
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
    await vpn.start();
    return vpn;
  }

  /// L'ultima regola trovata da sola, da dire all'utente.
  final found = ValueNotifier<VpnRule?>(null);

  @override
  void foundRule(VpnRule rule) => found.value = rule;

  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }
}
