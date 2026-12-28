// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

import 'list_sync.dart';
import 'remote_lists.dart';

/// Una TV (o un altro dispositivo) con Palinsestra, collegata a questa app. La
/// chiave d'accesso sta nel portachiavi.
@immutable
class ManagedDevice {
  const ManagedDevice({
    required this.id,
    required this.name,
    required this.address,
  });

  /// Inizio dell'impronta della chiave: il dispositivo la dice a chi chiede
  /// `/hello`, e così si ritrova anche se il router gli cambia indirizzo.
  final String id;
  final String name;
  final Uri address;

  static ManagedDevice? fromJson(Object? data) => switch (data) {
    {
      'id': final String id,
      'name': final String name,
      'address': final String address,
    } =>
      ManagedDevice(id: id, name: name, address: Uri.parse(address)),
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'address': '$address',
  };

  ManagedDevice copyWith({String? name, Uri? address}) => ManagedDevice(
    id: id,
    name: name ?? this.name,
    address: address ?? this.address,
  );
}

/// Un dispositivo con Palinsestra trovato in rete.
@immutable
class FoundDevice {
  const FoundDevice({
    required this.name,
    required this.address,
    required this.pairing,
    required this.keys,
  });

  final String name;
  final Uri address;

  /// Sta mostrando un codice?
  final bool pairing;
  final Set<String> keys;
}

/// Errore da mostrare all'utente.
class DeviceException implements Exception {
  const DeviceException(this.message, {this.unreachable = false});

  final String message;

  /// Il dispositivo non risponde: spento, o con Palinsestra chiusa.
  final bool unreachable;

  @override
  String toString() => message;
}

/// Trova, collega e comanda i dispositivi con Palinsestra della rete di casa.
/// Usa le stesse richieste della pagina `tv/remote/`.
class DeviceManager extends ChangeNotifier {
  DeviceManager({
    required this.vault,
    this.file,
    this.port = RemoteLists.defaultPort,
    this.isMe,
  });

  static Future<DeviceManager> load(
    File file, {
    required CredentialVault vault,
    bool Function(Uri address)? isMe,
  }) async {
    final manager = DeviceManager(vault: vault, file: file, isMe: isMe);
    try {
      if (jsonDecode(await file.readAsString()) case {
        'devices': final List<Object?> all,
      }) {
        manager._devices = [for (final d in all) ?ManagedDevice.fromJson(d)];
      }
    } on FileSystemException {
      // La prima volta non c'è.
    } on FormatException {
      // Rovinato: i dispositivi si ricollegano con un codice.
    }
    return manager;
  }

  /// Tiene uguali le playlist, se l'app lo sa fare.
  ListSync? sync;

  final CredentialVault vault;
  final File? file;
  final int port;

  /// Questa stessa app, se anche lei si fa gestire: non va proposta.
  final bool Function(Uri address)? isMe;

  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..idleTimeout = const Duration(seconds: 3);
  final _random = Random.secure();
  List<ManagedDevice> _devices = const [];
  List<FoundDevice> _found = const [];
  Future<void>? _searching;

  List<ManagedDevice> get devices => _devices;

  /// Dispositivi trovati e non ancora collegati.
  List<FoundDevice> get found => [
    for (final f in _found)
      if (!_devices.any((d) => f.keys.contains(d.id))) f,
  ];

  bool get searching => _searching != null;

  static String _hash(String token) => '${sha256.convert(utf8.encode(token))}';

  static String _key(String id) => 'device:$id';

  // ----------------------------------------------------------------- ricerca

  /// Chiede a ogni indirizzo della rete di casa se c'è Palinsestra. Così non
  /// servono permessi né annunci in rete, che molti router bloccano.
  Future<void> search() => _searching ??= _search().whenComplete(() {
    _searching = null;
    notifyListeners();
  });

  Future<void> _search() async {
    scheduleMicrotask(notifyListeners);
    final addresses = await _neighbours();
    final found = <FoundDevice>[];
    // Il Wi-Fi di una TV può dormire e perdere le prime richieste: chi non ha
    // risposto (non chi ha rifiutato) si prova di nuovo, con più pazienza.
    var left = addresses;
    for (final seconds in const [1, 3]) {
      final silent = <Uri>[];
      final queue = left.iterator;
      Future<void> worker() async {
        while (queue.moveNext()) {
          final address = queue.current;
          final f = await _hello(
            address,
            seconds: seconds,
            onSilence: () => silent.add(address),
          );
          if (f != null) found.add(f);
        }
      }

      await Future.wait([for (var i = 0; i < 48; i++) worker()]);
      left = silent;
    }
    _found = [
      for (final f in found)
        if (!(isMe?.call(f.address) ?? false)) f,
    ];
    // Chi ha cambiato indirizzo si riconosce dalla sua impronta.
    for (final f in found) {
      for (final d in _devices.where((d) => f.keys.contains(d.id)).toList()) {
        if (d.address != f.address) await _set(d.copyWith(address: f.address));
      }
    }
  }

  /// Indirizzi della stessa rete /24 di questo dispositivo.
  Future<List<Uri>> _neighbours() async {
    final nets = <String>{};
    try {
      for (final card in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final a in card.addresses) {
          // Le reti pubbliche e quelle delle VPN aziendali non sono casa.
          if (a.isLinkLocal || !isHomeAddress(a)) continue;
          nets.add(a.address.substring(0, a.address.lastIndexOf('.') + 1));
        }
      }
    } on SocketException {
      return const [];
    }
    return [
      for (final net in nets.take(4))
        for (var i = 1; i < 255; i++) Uri.parse('http://$net$i:$port/'),
    ];
  }

  Future<FoundDevice?> _hello(
    Uri address, {
    int seconds = 1,
    void Function()? onSilence,
  }) async {
    // Un collegamento a parte: chi non c'è non deve far aspettare.
    final client = HttpClient()..connectionTimeout = Duration(seconds: seconds);
    try {
      return await (() async {
        final req = await client.getUrl(address.resolve('hello'));
        final res = await req.close();
        if (res.statusCode != HttpStatus.ok || res.contentLength > 10000) {
          return null;
        }
        return switch (jsonDecode(await utf8.decodeStream(res))) {
          {
                'app': 'palinsestra',
                'device': final String name,
                'pairing': final bool pairing,
              } &&
              final Map<String, Object?> answer =>
            FoundDevice(
              name: name.length > 40 ? name.substring(0, 40) : name,
              address: address,
              pairing: pairing,
              keys: switch (answer['keys']) {
                final List<Object?> keys => {...keys.whereType<String>()},
                _ => const {},
              },
            ),
          _ => null,
        };
      })().timeout(Duration(seconds: seconds + 2));
    } on Object catch (e) {
      // Una porta chiusa rifiuta subito (con un codice di sistema): lì
      // Palinsestra non c'è.
      if (e is TimeoutException ||
          (e is SocketException && !'$e'.contains('refused'))) {
        onSilence?.call();
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  // ------------------------------------------------------------ collegamento

  /// Legge ciò che l'utente scrive: `192.168.1.50`, `192.168.1.50:8755` o
  /// l'indirizzo intero. `null` se non va.
  Uri? parse(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return null;
    final u = Uri.tryParse(raw.contains('://') ? raw : 'http://$raw');
    if (u == null || !u.isScheme('http') || u.host.isEmpty) return null;
    return Uri(
      scheme: 'http',
      host: u.host,
      port: u.hasPort ? u.port : port,
    ).replace(path: '/');
  }

  /// Collega il dispositivo a [address] col codice che sta mostrando.
  Future<ManagedDevice> pair(Uri address, String code) async {
    final answer = await _ask(address, 'login', {
      'code': code.replaceAll(RegExp(r'\D'), ''),
      'name': _myName,
      'app': true,
    });
    if (answer case {'token': final String token} when token.length >= 32) {
      final id = _hash(token).substring(0, 16);
      await vault.write(_key(id), SourceCredentials(token: token));
      final state = await _ask(address, 'api/state', null, token);
      final device = ManagedDevice(
        id: id,
        name: switch (state['device']) {
          final String name => name,
          _ => 'Palinsestra',
        },
        address: address,
      );
      _devices = [..._devices, device];
      await _save();
      return device;
    }
    throw const DeviceException('A questo indirizzo non c\'è Palinsestra');
  }

  static String get _myName => switch (Platform.operatingSystem) {
    'macos' => 'Palinsestra (Mac)',
    'windows' => 'Palinsestra (Windows)',
    'linux' => 'Palinsestra (Linux)',
    'android' => 'Palinsestra (Android)',
    _ => 'Palinsestra',
  };

  Future<void> rename(ManagedDevice device, String name) async {
    if (name.trim().isNotEmpty) await _set(device.copyWith(name: name.trim()));
  }

  /// Scollega [device]; se è spento almeno lo dimentica.
  Future<void> forget(ManagedDevice device) async {
    try {
      await call(device, 'api/leave', {});
    } on DeviceException {
      // Resta tra i suoi dispositivi: da lì si può togliere.
    }
    await vault.delete(_key(device.id));
    _devices = [
      for (final d in _devices)
        if (d.id != device.id) d,
    ];
    await _save();
  }

  Future<void> _set(ManagedDevice device) async {
    _devices = [for (final d in _devices) d.id == device.id ? device : d];
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    final f = file;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'devices': [for (final d in _devices) d.toJson()],
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException catch (e) {
      debugPrint('Dispositivi gestiti non salvati: $e');
    }
  }

  // --------------------------------------------------------------- richieste

  /// Una richiesta a un dispositivo collegato. Se non risponde più al suo
  /// indirizzo lo si cerca in rete, e si riprova (non con [seek] falso: chi
  /// chiede di continuo non deve scandagliare la rete ogni volta).
  Future<Map<String, Object?>> call(
    ManagedDevice device,
    String path, [
    Map<String, Object?>? data,
    bool seek = true,
  ]) async {
    final token = (await vault.read(_key(device.id)))?.token;
    if (token == null) {
      throw const DeviceException(
        'Chiave d\'accesso non trovata: scollega il dispositivo e ricollegalo',
      );
    }
    // Se la risposta si perde si riprova: con lo stesso `op` il dispositivo
    // non esegue due volte la stessa modifica.
    final body = data == null
        ? null
        : {
            ...data,
            'op': [for (var i = 0; i < 4; i++) _random.nextInt(1 << 32)].join(),
          };
    Uri address() =>
        _devices.where((d) => d.id == device.id).firstOrNull?.address ??
        device.address;
    final before = address();
    try {
      return await _ask(before, path, body, token);
    } on DeviceException catch (e) {
      if (!e.unreachable || !seek) rethrow;
      final there = await _hello(before, seconds: 3);
      if (there == null || !there.keys.contains(device.id)) {
        await search();
        if (address() == before) rethrow;
      }
      return _ask(address(), path, body, token);
    }
  }

  Future<Map<String, Object?>> _ask(
    Uri address,
    String path,
    Map<String, Object?>? data, [
    String? token,
  ]) async {
    // Aggiungere una lista vuol dire scaricarla: può volerci molto.
    final slow = path == 'api/add' || path == 'api/edit' || path == 'api/put';
    try {
      return await (() async {
        final req = await _client.openUrl(
          data == null ? 'GET' : 'POST',
          address.resolve(path),
        );
        if (token != null) req.headers.set('authorization', 'Bearer $token');
        if (data != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(data));
        }
        final res = await req.close();
        final answer = jsonDecode(await utf8.decodeStream(res));
        if (answer is! Map<String, Object?>) throw const FormatException();
        if (res.statusCode == HttpStatus.ok) return answer;
        throw DeviceException(switch (answer['message']) {
          final String message => message,
          _ => 'Il dispositivo ha risposto con un errore',
        });
      })().timeout(Duration(seconds: slow ? 120 : 20));
    } on FormatException {
      throw const DeviceException('A questo indirizzo non c\'è Palinsestra');
    } on TimeoutException {
      throw _silent;
    } on IOException {
      throw _silent;
    }
  }

  static const _silent = DeviceException(
    'Non risponde. Palinsestra è aperta su quel dispositivo, nella stessa rete?',
    unreachable: true,
  );

  @override
  void dispose() {
    _client.close(force: true);
    super.dispose();
  }
}
