// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
        // By default one error of the Keystore deletes the entry, or all of
        // them, and answers that there is nothing.
        aOptions: AndroidOptions(resetOnError: false),
        // Entries stay on this device only (no synchronisation).
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
      );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) async {
    try {
      return await _storage.write(key: key, value: value);
    } on PlatformException catch (e) {
      if (!_keyLost(e)) rethrow;
    }
    // A hitch goes away by itself.
    await Future<void>.delayed(const Duration(seconds: 2));
    try {
      await _storage.write(key: key, value: value);
    } on PlatformException catch (e) {
      if (!_keyLost(e)) rethrow;
      // Nothing saved here can be read any more, and the plugin refuses
      // everything, deletions too: it starts over, with what was just typed.
      await _storage.write(
        key: key,
        value: value,
        aOptions: const AndroidOptions(),
      );
    }
  }

  /// Android: the key that opens all the entries is no longer the one they were
  /// saved with (`FlutterSecureStorage.handleKeyMismatch`).
  static bool _keyLost(PlatformException e) =>
      defaultTargetPlatform == TargetPlatform.android &&
      (e.message ?? '').startsWith('Migration failed');

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Map<String, String>> readAll() => _storage.readAll();
}

/// Every secret of the app in a single entry of [inner].
///
/// macOS asks for permission entry by entry, and again for every copy of the
/// app with a different signature (each build, without an Apple developer's
/// certificate): with one entry there is one request.
///
/// Entries written one by one by older versions are copied here the first time
/// they are needed, and stay where they are: nothing is lost if the copy fails.
/// A refusal holds until the app restarts: no request again at every download,
/// and nothing is written over secrets that could not be read.
final class SingleEntryStore implements SecretStore {
  SingleEntryStore(this.inner);

  static const entry = 'palinsestra.secrets';

  final SecretStore inner;

  late final Future<Map<String, String>> _all = _load();
  final _old = <String, Future<String?>>{};
  Future<void> _saving = Future.value();

  Future<Map<String, String>> _load() async {
    final raw = await inner.read(entry);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, String>().map(MapEntry.new);
    } on Object {
      return {}; // Broken entry: the older ones may still be there.
    }
  }

  /// One change at a time: each writes the whole entry.
  Future<void> _change(void Function(Map<String, String> all) change) {
    final done = _saving.then((_) async {
      final all = await _all;
      final next = {...all};
      change(next);
      await inner.write(entry, jsonEncode(next));
      all
        ..clear()
        ..addAll(next);
    });
    _saving = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  @override
  Future<String?> read(String key) async =>
      (await _all)[key] ?? await (_old[key] ??= _readOld(key));

  Future<String?> _readOld(String key) async {
    final value = await inner.read(key);
    if (value != null) {
      try {
        await _change((all) => all.putIfAbsent(key, () => value));
      } on Object {
        // Copied next time.
      }
    }
    return value;
  }

  @override
  Future<void> write(String key, String value) =>
      _change((all) => all[key] = value);

  @override
  Future<void> delete(String key) async {
    _old[key] = Future.value();
    if ((await _all).containsKey(key)) await _change((all) => all.remove(key));
    await inner.delete(key);
  }

  @override
  Future<Map<String, String>> readAll() async => {...await _all};
}

/// On Linux every request to a locked keyring opens the window that asks for its
/// password, and the whole app stands still behind it. So they are made one at a
/// time, and a refusal holds until the app restarts, as on macOS.
final class AskOnceStore implements SecretStore {
  AskOnceStore(this.inner);

  final SecretStore inner;
  PlatformException? _refused;
  Future<void> _last = Future.value();

  Future<T> _ask<T>(Future<T> Function() request) {
    final done = _last.then((_) async {
      if (_refused case final e?) throw e;
      try {
        return await request();
      } on PlatformException catch (e) {
        if (isLocked(e)) _refused = e;
        rethrow;
      }
    });
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// The user did not unlock the keyring.
  static bool isLocked(Object e) =>
      e is PlatformException && e.code == 'KeyringLocked';

  @override
  Future<String?> read(String key) => _ask(() => inner.read(key));

  @override
  Future<void> write(String key, String value) =>
      _ask(() => inner.write(key, value));

  @override
  Future<void> delete(String key) => _ask(() => inner.delete(key));

  @override
  Future<Map<String, String>> readAll() => _ask(inner.readAll);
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

  /// Entries that exist, perhaps, but could not be read (permission refused).
  final _unread = <String>{};

  /// The credentials of [sourceId] could not be read: not the same as "there
  /// are none", so nothing may be decided from their absence.
  bool isUnread(String sourceId) => _unread.contains(sourceId);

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
      // Typed again while the keychain was waiting: the new ones hold.
      if (_cache.containsKey(sourceId)) return _cache[sourceId];
      _cache[sourceId] = creds;
      _readable(sourceId);
      return creds;
    } on FormatException {
      // Broken entry: treated as missing (the user types it again).
      return _cache.putIfAbsent(sourceId, () => null);
    } catch (e) {
      if (_cache.containsKey(sourceId)) return _cache[sourceId];
      _unread.add(sourceId);
      _report(e);
      return null;
    }
  }

  @override
  Future<void> write(String sourceId, SourceCredentials credentials) async {
    _cache[sourceId] = credentials;
    // Never over something that could not be read: session only. Except on
    // Android, where nobody can give the permission later: what was just typed
    // takes the place of what no longer opens.
    if (isUnread(sourceId) && defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await store.write(keyOf(sourceId), jsonEncode(credentials.toJson()));
      _readable(sourceId);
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

  void _readable(String sourceId) {
    if (_unread.remove(sourceId) && _unread.isEmpty) problem.value = null;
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
    problem.value = AskOnceStore.isLocked(e)
        ? tr(
            'Keychain locked: unlock it and restart the app. Until then credentials '
                'last only for this session.',
            'Portachiavi bloccato: sbloccalo e riavvia l\'app. Fino ad allora '
                'le credenziali valgono solo per questa sessione.',
          )
        : defaultTargetPlatform == TargetPlatform.android
        ? tr(
            'Android did not give Palinsestra the saved passwords. Nothing has '
                'been deleted: close the app and open it again and, if it '
                'still happens, type them again. Until then credentials last '
                'only for this session.',
            'Android non ha dato a Palinsestra le password salvate. Non è '
                'stato cancellato niente: chiudi e riapri l\'app e, se succede '
                'ancora, scrivile di nuovo. Fino ad allora le credenziali '
                'valgono solo per questa sessione.',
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
        : Platform.isMacOS
        ? tr(
            'The keychain did not give Palinsestra the saved passwords: '
                'restart the app and choose “Always Allow”. Nothing has been '
                'deleted; until then credentials last only for this session.',
            'Il portachiavi non ha dato a Palinsestra le password salvate: '
                'riavvia l\'app e scegli «Sempre». Non è stato cancellato '
                'niente; fino ad allora le credenziali valgono solo per questa '
                'sessione.',
          )
        : tr(
            'Keychain not available: credentials last only for this session.',
            'Portachiavi non disponibile: le credenziali valgono solo per '
                'questa sessione.',
          );
  }
}
