// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:library_core/library_core.dart';

/// Archivio chiave/valore segreto del sistema (interfaccia minima, per poter
/// provare [KeychainVault] senza il portachiavi vero).
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Map<String, String>> readAll();
}

/// [SecretStore] sul portachiavi del sistema tramite `flutter_secure_storage`:
/// - macOS: Keychain (quello "classico", senza Keychain Sharing: non serve
///   un profilo di provisioning Apple, quindi va bene anche per build non firmate);
/// - Windows: valori cifrati AES-GCM con la chiave in Gestione credenziali;
/// - Linux: Secret Service tramite libsecret (GNOME Keyring, KWallet…);
/// - Android: chiave nel Keystore; iOS: Keychain.
final class SystemSecretStore implements SecretStore {
  SystemSecretStore()
    : _storage = FlutterSecureStorage(
        mOptions: const MacOsOptions(usesDataProtectionKeychain: false),
        // Le voci restano solo su questo dispositivo (niente sincronizzazione).
        iOptions: const IOSOptions(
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

/// [CredentialVault] sul portachiavi del sistema.
///
/// Se il portachiavi non risponde (su Linux, ad esempio, senza un servizio
/// Secret Service attivo) **non** si ripiega mai su un file in chiaro: le
/// credenziali restano solo in memoria per la sessione e [problem] lo dice
/// all'interfaccia.
final class KeychainVault implements CredentialVault {
  KeychainVault(this.store);

  final SecretStore store;

  /// Copia in memoria: evita di chiedere al portachiavi a ogni download e
  /// tiene le credenziali se il portachiavi non è disponibile.
  final _cache = <String, SourceCredentials?>{};

  /// Messaggio per l'utente se il portachiavi non funziona (`null`: tutto ok).
  final problem = ValueNotifier<String?>(null);

  static const _prefix = 'palinsestra.cred.';

  /// Chiave nel portachiavi: esadecimale, così è valida anche come nome di
  /// file (Windows) e non dipende da maiuscole/minuscole.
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
      // Voce rovinata: come se mancasse (l'utente le reinserisce).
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

  /// Elimina dal portachiavi le credenziali di sorgenti che non esistono più
  /// (es. archivio ripristinato da un backup più vecchio).
  Future<int> prune(Set<String> keep) async {
    try {
      var n = 0;
      for (final key in (await store.readAll()).keys) {
        final id = idOf(key);
        if (id != null && !keep.contains(id)) {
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
    // Mai il valore né l'errore grezzo (potrebbe contenere dati): solo il tipo.
    debugPrint('Portachiavi non disponibile (${e.runtimeType})');
    // Su Linux il desktop può chiedere la password del portachiavi, e chi usa
    // l'app può annullare.
    final locked = e is PlatformException && e.code == 'KeyringLocked';
    problem.value = locked
        ? 'Portachiavi bloccato: sbloccalo e riavvia l\'app. Fino ad allora '
              'le credenziali valgono solo per questa sessione.'
        : Platform.isLinux
        ? 'Portachiavi non disponibile: avvia un servizio Secret Service '
              '(GNOME Keyring, KWallet o KeePassXC) e riavvia l\'app. Le '
              'credenziali valgono solo per questa sessione.'
        : 'Portachiavi non disponibile: le credenziali valgono solo per '
              'questa sessione.';
  }
}
