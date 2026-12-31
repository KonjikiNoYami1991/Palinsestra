// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'access.dart' show restrictToOwner;

/// The credentials file is missing or read-only.
final class VaultReadOnlyException implements Exception {
  const VaultReadOnlyException();

  @override
  String toString() => tr(
    'The credentials file is not writable: set a writable file in '
        '${SecretsFileVault.envSecretsFile}, or add the credentials there '
        'by hand and use the placeholders in the address',
    'Il file delle credenziali non è scrivibile: indica in '
        '${SecretsFileVault.envSecretsFile} un file scrivibile, oppure '
        'aggiungi lì le credenziali a mano e usa i segnaposto nell\'indirizzo',
  );
}

/// The server's credentials: the same JSON file as [SecretsFileVault], which
/// can also be written if the permissions allow it.
///
/// With a read-only file (Docker secret) the credentials of the guides declared
/// by the playlists stay in memory: they are derived again at every start.
/// Those of the playlists, instead, must be saved, and [write] fails.
final class ServerVault implements CredentialVault {
  ServerVault(this.path);

  factory ServerVault.fromEnvironment([Map<String, String>? env]) {
    final p = (env ?? Platform.environment)[SecretsFileVault.envSecretsFile]
        ?.trim();
    return ServerVault(p == null || p.isEmpty ? null : p);
  }

  final String? path;
  final _memory = MemoryCredentialVault();

  /// Edits are made one at a time.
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
      // File managed by hand: it stays as it is.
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
          throw FormatException(
            tr(
              'The credentials file is not valid JSON',
              'File delle credenziali non è JSON valido',
            ),
          );
        }
        if (data is! Map<String, Object?>) {
          throw FormatException(
            tr(
              'Credentials file: an object was expected',
              'File delle credenziali: atteso un oggetto',
            ),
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
      // A single file mounted in a container cannot be replaced, but it can
      // often be rewritten.
      try {
        await file.writeAsString(text, flush: true);
      } on FileSystemException {
        throw const VaultReadOnlyException();
      }
    }
  }
}
