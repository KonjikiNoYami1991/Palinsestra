// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';

import 'access.dart' show restrictToOwner;

/// Il file delle credenziali manca o è in sola lettura.
final class VaultReadOnlyException implements Exception {
  const VaultReadOnlyException();

  @override
  String toString() =>
      'Il file delle credenziali non è scrivibile: indica in '
      '${SecretsFileVault.envSecretsFile} un file scrivibile, oppure '
      'aggiungi lì le credenziali a mano e usa i segnaposto nell\'indirizzo';
}

/// Credenziali del server: lo stesso file JSON di [SecretsFileVault], che si
/// può anche scrivere se i permessi lo consentono.
///
/// Con un file in sola lettura (secret di Docker) le credenziali delle guide
/// dichiarate dalle playlist restano in memoria: si ricavano di nuovo a ogni
/// avvio. Quelle delle playlist invece vanno salvate, e [write] fallisce.
final class ServerVault implements CredentialVault {
  ServerVault(this.path);

  factory ServerVault.fromEnvironment([Map<String, String>? env]) {
    final p = (env ?? Platform.environment)[SecretsFileVault.envSecretsFile]
        ?.trim();
    return ServerVault(p == null || p.isEmpty ? null : p);
  }

  final String? path;
  final _memory = MemoryCredentialVault();

  /// Le modifiche si fanno una alla volta.
  Future<void> _last = Future.value();

  @override
  Future<SourceCredentials?> read(String sourceId) async {
    final inMemory = await _memory.read(sourceId);
    if (inMemory != null || path == null) return inMemory;
    return SecretsFileVault(path!).read(sourceId);
  }

  @override
  Future<void> write(String sourceId, SourceCredentials credentials) async {
    final json = jsonEncode(credentials.toJson());
    final old = await read(sourceId);
    if (old != null && jsonEncode(old.toJson()) == json) return;
    try {
      await _change((all) => all[sourceId] = credentials.toJson());
    } on VaultReadOnlyException {
      if (!sourceId.startsWith('epg:')) rethrow;
      await _memory.write(sourceId, credentials);
    }
  }

  @override
  Future<void> delete(String sourceId) async {
    await _memory.delete(sourceId);
    if (path == null || await SecretsFileVault(path!).read(sourceId) == null) {
      return;
    }
    try {
      await _change((all) => all.remove(sourceId));
    } on VaultReadOnlyException {
      // File gestito a mano: resta com'è.
    }
  }

  Future<void> _change(void Function(Map<String, Object?> all) edit) {
    final next = _last.then((_) => _rewrite(edit));
    _last = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _rewrite(void Function(Map<String, Object?> all) edit) async {
    final p = path;
    if (p == null) throw const VaultReadOnlyException();
    final file = File(p);
    var all = <String, Object?>{};
    if (await file.exists()) {
      final text = await file.readAsString();
      if (text.trim().isNotEmpty) {
        final Object? data;
        try {
          data = jsonDecode(text);
        } on FormatException {
          throw const FormatException(
            'File delle credenziali non è JSON valido',
          );
        }
        if (data is! Map<String, Object?>) {
          throw const FormatException(
            'File delle credenziali: atteso un oggetto',
          );
        }
        all = data;
      }
    }
    edit(all);
    final text = const JsonEncoder.withIndent('  ').convert(all);
    final tmp = File('$p.tmp');
    try {
      await file.parent.create(recursive: true);
      await tmp.writeAsString('');
      restrictToOwner(tmp.path);
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(p);
    } on FileSystemException {
      if (await tmp.exists()) await tmp.delete();
      // Un singolo file montato in un container non si può sostituire, ma
      // spesso si può riscrivere.
      try {
        await file.writeAsString(text, flush: true);
      } on FileSystemException {
        throw const VaultReadOnlyException();
      }
    }
  }
}
