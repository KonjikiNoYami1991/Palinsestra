// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';

import 'json_file.dart';

/// The server's "keychain": a file only whoever starts it can read, separate
/// from the settings and outside the backups. It contains the VPN
/// configurations, with the private keys and passwords.
final class FileSecretStore implements SecretStore {
  FileSecretStore(this.file);

  /// Next to the credentials file, if there is one; otherwise in the data.
  factory FileSecretStore.beside(
    String dataRoot, [
    Map<String, String>? environment,
  ]) {
    final credentials =
        (environment ?? Platform.environment)[SecretsFileVault.envSecretsFile]
            ?.trim() ??
        '';
    final dir = credentials.isEmpty ? dataRoot : File(credentials).parent.path;
    return FileSecretStore(File('$dir/$fileName'));
  }

  static const fileName = 'vpn-keys.json';

  final File file;

  /// A damaged file throws an error, instead of being replaced.
  @override
  Future<Map<String, String>> readAll() async => file.existsSync()
      ? (jsonDecode(file.readAsStringSync()) as Map).cast<String, String>()
      : {};

  @override
  Future<String?> read(String key) async => (await readAll())[key];

  @override
  Future<void> write(String key, String value) async =>
      writeJsonFile(file, {...await readAll(), key: value}, private: true);

  @override
  Future<void> delete(String key) async {
    final all = await readAll();
    if (all.remove(key) != null) writeJsonFile(file, all, private: true);
  }
}
