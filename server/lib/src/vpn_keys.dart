// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';

import 'json_file.dart';

/// Il "portachiavi" del server: un file che legge solo chi lo avvia, a parte
/// dalle impostazioni e fuori dai backup. Contiene le configurazioni delle
/// VPN, con le chiavi private e le password.
final class FileSecretStore implements SecretStore {
  FileSecretStore(this.file);

  /// Accanto al file delle credenziali, se ce n'è uno; se no nei dati.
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

  /// Un file rovinato lancia un errore, invece di essere sostituito.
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
