// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';

import 'access.dart';
import 'lists.dart';
import 'vault.dart';

/// Chiavi d'accesso ai dispositivi, in un file leggibile solo da chi avvia il
/// server. Sta nei dati e non accanto alle credenziali, che possono essere in
/// sola lettura.
final class DeviceKeys implements CredentialVault {
  DeviceKeys(this._store);

  static const fileName = 'device-keys.json';

  final SecretStore _store;

  @override
  Future<SourceCredentials?> read(String id) async =>
      switch (await _store.read(id)) {
        final token? => SourceCredentials(token: token),
        _ => null,
      };

  @override
  Future<void> write(String id, SourceCredentials credentials) =>
      _store.write(id, credentials.token ?? '');

  @override
  Future<void> delete(String id) => _store.delete(id);
}

/// La stessa sincronia dell'app, per chi è sempre acceso.
final class _Sync extends ListSyncService {
  _Sync({
    required super.manager,
    required super.records,
    super.file,
    super.every,
    super.log,
  }) : super(
         // Le modifiche devono arrivare poco dopo che la TV si riaccende.
         maxWait: const Duration(minutes: 1),
         seekEvery: const Duration(minutes: 30),
       );

  @override
  String problemOf(Object error) =>
      error is VaultReadOnlyException ? '$error' : super.problemOf(error);
}

/// TV, telefoni e computer associati al server, che ne tiene uguali le
/// playlist. Ricerca, codice e regole sono quelli dell'app
/// ([DeviceService], [ListSyncService]).
final class ServerDevices {
  ServerDevices(
    this.lists, {
    required String root,
    required SecretStore keys,
    required void Function(String message) log,
    Duration every = const Duration(seconds: 15),
  }) : service = DeviceService(
         vault: DeviceKeys(keys),
         file: File('$root/devices.json'),
         name: 'Palinsestra Server',
         workers: 128,
         log: log,
       ) {
    service.sync = sync = _Sync(
      manager: service,
      records: lists.records,
      file: File('$root/devices-sync.json'),
      every: every,
      log: log,
    );
  }

  final ServerLists lists;
  final DeviceService service;
  late final ListSyncService sync;

  Future<void> start() async {
    await service.read();
    await sync.read();
  }

  Future<void> close() async {
    service.close();
    await sync.close();
  }

  ManagedDevice? operator [](String id) =>
      service.devices.where((d) => d.id == id).firstOrNull;

  /// Cerca nella rete di casa. In un container le schede mostrano solo la rete
  /// interna: quella vera si ricava da come chi amministra ha aperto la pagina
  /// ([hosts], e [client], il suo indirizzo).
  Future<void> search(Iterable<String> hosts, InternetAddress? client) async {
    if (service.searching) return;
    unawaited(service.search(near: await neighbours(hosts, client)));
  }

  /// Indirizzi che dicono qual è la rete di casa.
  static Future<List<InternetAddress>> neighbours(
    Iterable<String> hosts,
    InternetAddress? client,
  ) async {
    final near = <InternetAddress>[];
    for (final host in hosts.toSet()) {
      if (InternetAddress.tryParse(host) case final address?) {
        near.add(address);
        continue;
      }
      try {
        near.addAll(
          await InternetAddress.lookup(
            host,
            type: InternetAddressType.IPv4,
          ).timeout(const Duration(seconds: 2)),
        );
      } on Exception {
        // Un nome che qui non si risolve non aiuta.
      }
    }
    if (client != null) near.add(client);
    return near;
  }

  Map<String, Object?> toJson() => {
    'searching': service.searching,
    'found': [
      for (final f in service.found)
        {'name': f.name, 'address': '${f.address}', 'pairing': f.pairing},
    ],
    'devices': [
      for (final d in service.devices)
        {
          'id': d.id,
          'name': d.name,
          'address': d.address.authority,
          'sync': sync.isOn(d),
          'listsOnly': sync.isListsOnly(d),
          'busy': sync.isBusy(d),
          'away': sync.isAway(d),
          'last': sync.lastOf(d)?.toUtc().toIso8601String(),
          'error': sync.errorOf(d),
          'missing': [
            for (final m in sync.missingOf(d))
              {'list': m.pair.here, 'name': m.name, 'goneHere': m.goneHere},
          ],
        },
    ],
  };
}

/// Permessi della pagina «Gruppi e ordine» (`tv/remote/`): li dà quella di
/// amministrazione, così il suo token non resta nel browser.
final class ListsPageTokens {
  static const _life = Duration(hours: 12);
  final _all = <String, DateTime>{};

  String issue() {
    final now = DateTime.now();
    _all.removeWhere((_, until) => until.isBefore(now));
    final token = newToken();
    _all[token] = now.add(_life);
    return token;
  }

  bool accepts(String? token) {
    if (token == null) return false;
    var ok = false;
    for (final MapEntry(:key, :value) in _all.entries) {
      if (sameToken(token, key) && value.isAfter(DateTime.now())) ok = true;
    }
    return ok;
  }

  void revoke(String? token) => _all.remove(token);
}
