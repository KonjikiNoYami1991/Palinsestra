// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/keychain_vault.dart';

/// Portachiavi finto; con [broken] ogni operazione fallisce.
class FakeSecretStore implements SecretStore {
  final data = <String, String>{};
  bool broken = false;
  String code = 'no-keyring';

  void _check() {
    if (broken) throw PlatformException(code: code);
  }

  @override
  Future<String?> read(String key) async {
    _check();
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    data.remove(key);
  }

  @override
  Future<Map<String, String>> readAll() async {
    _check();
    return Map.of(data);
  }
}

void main() {
  const creds = SourceCredentials(username: 'io', password: 'segreta');

  test('salva, rilegge dopo un "riavvio", elimina', () async {
    final store = FakeSecretStore();
    await KeychainVault(store).write('epg:playlist:s1', creds);
    final key = store.data.keys.single;
    expect(key, matches(RegExp(r'^palinsestra\.cred\.[0-9a-f]+$')));
    expect(KeychainVault.idOf(key), 'epg:playlist:s1');

    // Nuova istanza = nuovo avvio dell'app: si legge dal portachiavi.
    final again = KeychainVault(store);
    expect((await again.read('epg:playlist:s1'))?.password, 'segreta');
    await again.delete('epg:playlist:s1');
    expect(store.data, isEmpty);
    expect(again.problem.value, isNull);
  });

  test('portachiavi assente: solo memoria, avviso, niente file', () async {
    final store = FakeSecretStore()..broken = true;
    final v = KeychainVault(store);
    await v.write('s1', creds);
    expect(v.problem.value, contains('solo per questa sessione'));
    expect((await v.read('s1'))?.password, 'segreta');
    expect(store.data, isEmpty);
  });

  test('portachiavi bloccato: lo dice con le parole giuste', () async {
    final v = KeychainVault(
      FakeSecretStore()
        ..broken = true
        ..code = 'KeyringLocked',
    );
    expect(await v.read('s1'), isNull);
    expect(v.problem.value, startsWith('Portachiavi bloccato'));
  });

  test('voce rovinata = credenziali mancanti', () async {
    final store = FakeSecretStore();
    store.data[KeychainVault.keyOf('s1')] = '{non json';
    expect(await KeychainVault(store).read('s1'), isNull);
  });

  test('prune: via le credenziali di sorgenti sparite', () async {
    final store = FakeSecretStore()..data['altra.app.chiave'] = 'x';
    final v = KeychainVault(store);
    await v.write('s1', creds);
    await v.write('s2', creds);
    await v.write('device:abc', creds);
    expect(await v.prune({'s1'}), 1);
    expect(await v.read('device:abc'), isNotNull);
    expect(await v.read('s2'), isNull);
    expect(await v.read('s1'), isNotNull);
    expect(store.data, contains('altra.app.chiave'));
  });
}
