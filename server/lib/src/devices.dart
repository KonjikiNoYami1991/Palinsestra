// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';

import 'access.dart';
import 'lists.dart';
import 'vault.dart';

/// Access keys to the devices, in a file readable only by whoever starts the
/// server. It lives in the data and not next to the credentials, which may be
/// read-only.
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

/// The app's own sync, for whoever is always on.
final class _Sync extends ListSyncService {
  _Sync({
    required super.manager,
    required super.records,
    super.file,
    super.every,
    super.log,
  }) : super(
         // The edits must arrive shortly after the TV is switched back on.
         maxWait: const Duration(minutes: 1),
         seekEvery: const Duration(minutes: 30),
       );

  @override
  String problemOf(Object error) =>
      error is VaultReadOnlyException ? '$error' : super.problemOf(error);
}

/// TVs, phones and computers paired with the server, which keeps their
/// playlists equal. Search, code and rules are the app's ([DeviceService],
/// [ListSyncService]).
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

  /// Searches the home network. In a container the network cards only show the
  /// internal network: the real one is worked out from how the administrator
  /// opened the page ([hosts], and [client], their address).
  Future<void> search(Iterable<String> hosts, InternetAddress? client) async {
    if (service.searching) return;
    unawaited(service.search(near: await neighbours(hosts, client)));
  }

  /// Addresses that tell which one the home network is.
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
        // A name that does not resolve here is no help.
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

/// Permissions of the "Groups and order" page (`tv/remote/`): the
/// administration page grants them, so its token does not stay in the browser.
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
