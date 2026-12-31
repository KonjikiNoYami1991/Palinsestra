// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:backend_core/backend_core.dart' show DeviceService;
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

export 'package:library_core/library_core.dart' show SecretStore;

/// [SecretStore] on the system keychain through `flutter_secure_storage`:
/// - macOS: Keychain (the "classic" one, without Keychain Sharing: it needs no
///   Apple provisioning profile, so it also suits unsigned builds);
/// - Windows: AES-GCM encrypted values with the key in Credential Manager;
/// - Linux: Secret Service through libsecret (GNOME Keyring, KWallet…);
/// - Android: key in the Keystore; iOS: Keychain.
final class SystemSecretStore implements SecretStore {
  SystemSecretStore()
    : _storage = const FlutterSecureStorage(
        mOptions: MacOsOptions(usesDataProtectionKeychain: false),
        // Entries stay on this device only (no synchronisation).
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
      );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Map<String, String>> readAll() => _storage.readAll();
}

/// [CredentialVault] on the system keychain.
///
/// If the keychain does not answer (on Linux, for example, without a running
/// Secret Service) it **never** falls back to a clear-text file: credentials
/// only stay in memory for the session and [problem] tells the interface.
final class KeychainVault implements CredentialVault {
  KeychainVault(this.store);

  final SecretStore store;

  /// In-memory copy: it avoids asking the keychain at every download and holds
  /// the credentials if the keychain is not available.
  final _cache = <String, SourceCredentials?>{};

  /// Message for the user if the keychain does not work (`null`: all is well).
  final problem = ValueNotifier<String?>(null);

  static const _prefix = 'palinsestra.cred.';

  /// Key in the keychain: hexadecimal, so it is also valid as a file name
  /// (Windows) and does not depend on upper/lower case.
  static String keyOf(String id) =>
      '$_prefix${utf8.encode(id).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';

  static String? idOf(String key) {
    if (!key.startsWith(_prefix)) return null;
    final hex = key.substring(_prefix.length);
    if (hex.length.isOdd || !RegExp(r'^[0-9a-f]*$').hasMatch(hex)) return null;
    return utf8.decode([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ], allowMalformed: true);
  }

  @override
  Future<SourceCredentials?> read(String sourceId) async {
    if (_cache.containsKey(sourceId)) return _cache[sourceId];
    try {
      final raw = await store.read(keyOf(sourceId));
      final creds = raw == null
          ? null
          : SourceCredentials.fromJson(
              (jsonDecode(raw) as Map).cast<String, Object?>(),
            );
      _cache[sourceId] = creds;
      return creds;
    } on FormatException {
      // Broken entry: treated as missing (the user types it again).
      _cache[sourceId] = null;
      return null;
    } catch (e) {
      _report(e);
      return null;
    }
  }

  @override
  Future<void> write(String sourceId, SourceCredentials credentials) async {
    _cache[sourceId] = credentials;
    try {
      await store.write(keyOf(sourceId), jsonEncode(credentials.toJson()));
    } catch (e) {
      _report(e);
    }
  }

  @override
  Future<void> delete(String sourceId) async {
    _cache.remove(sourceId);
    try {
      await store.delete(keyOf(sourceId));
    } catch (e) {
      _report(e);
    }
  }

  /// Deletes from the keychain the credentials of sources that no longer exist
  /// (e.g. a database restored from an older backup).
  Future<int> prune(Set<String> keep) async {
    try {
      var n = 0;
      for (final key in (await store.readAll()).keys) {
        final id = idOf(key);
        // The keys of linked devices do not belong to a playlist.
        if (id != null &&
            !id.startsWith(DeviceService.keyPrefix) &&
            !keep.contains(id)) {
          await store.delete(key);
          _cache.remove(id);
          n++;
        }
      }
      return n;
    } catch (e) {
      _report(e);
      return 0;
    }
  }

  void _report(Object e) {
    // Never the value nor the raw error (it could contain data): only the type.
    debugPrint(
      tr(
        'Keychain not available (${e.runtimeType})',
        'Portachiavi non disponibile (${e.runtimeType})',
      ),
    );
    // On Linux the desktop may ask for the keychain password, and the person
    // using the app may cancel.
    final locked = e is PlatformException && e.code == 'KeyringLocked';
    problem.value = locked
        ? tr(
            'Keychain locked: unlock it and restart the app. Until then credentials '
                'last only for this session.',
            'Portachiavi bloccato: sbloccalo e riavvia l\'app. Fino ad allora '
                'le credenziali valgono solo per questa sessione.',
          )
        : Platform.isLinux
        ? tr(
            'Keychain not available: start a Secret Service provider (GNOME '
                'Keyring, KWallet or KeePassXC) and restart the app. Credentials '
                'last only for this session.',
            'Portachiavi non disponibile: avvia un servizio Secret Service '
                '(GNOME Keyring, KWallet o KeePassXC) e riavvia l\'app. Le '
                'credenziali valgono solo per questa sessione.',
          )
        : tr(
            'Keychain not available: credentials last only for this session.',
            'Portachiavi non disponibile: le credenziali valgono solo per '
                'questa sessione.',
          );
  }
}
