// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'list_sync.dart';

/// A private IPv4 address, that is one on a home network (or of this very
/// device).
bool isHomeAddress(InternetAddress address) {
  final p = address.rawAddress;
  return p.length == 4 &&
      (p[0] == 10 ||
          p[0] == 127 ||
          (p[0] == 172 && p[1] >= 16 && p[1] < 32) ||
          (p[0] == 192 && p[1] == 168) ||
          (p[0] == 169 && p[1] == 254) ||
          (p[0] == 100 && p[1] >= 64 && p[1] < 128));
}

/// A TV (or another device) with Palinsestra, linked to this app. The access
/// key is in the keychain.
class ManagedDevice {
  const ManagedDevice({
    required this.id,
    required this.name,
    required this.address,
  });

  /// Beginning of the key's fingerprint: the device tells it to whoever asks
  /// for `/hello`, so it is found even if the router changes its address.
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

/// A device with Palinsestra found on the network.
class FoundDevice {
  const FoundDevice({
    required this.name,
    required this.address,
    required this.pairing,
    required this.keys,
  });

  final String name;
  final Uri address;

  /// Is it showing a code?
  final bool pairing;
  final Set<String> keys;
}

/// Error to show to the user.
class DeviceException implements Exception {
  const DeviceException(this.message, {this.unreachable = false});

  final String message;

  /// The device does not answer: switched off, or with Palinsestra closed.
  final bool unreachable;

  @override
  String toString() => message;
}

/// Finds, links and controls the devices with Palinsestra on the home network.
/// It uses the same requests as the `tv/remote/` page. Whoever wants to know
/// when something changes overrides [notifyListeners].
class DeviceService {
  DeviceService({
    required this.vault,
    this.file,
    this.port = defaultPort,
    this.isMe,
    this.workers = 48,
    String? name,
    this.log,
  }) : _myName = name ?? _systemName;

  /// Where the apps for TVs, phones and computers answer.
  static const defaultPort = 8755;

  /// Reads the devices already linked.
  Future<void> read() async {
    final f = file;
    if (f == null) return;
    try {
      if (jsonDecode(await f.readAsString()) case {
        'devices': final List<Object?> all,
      }) {
        _devices = [for (final d in all) ?ManagedDevice.fromJson(d)];
      }
    } on FileSystemException {
      // It does not exist the first time.
    } on FormatException {
      // Broken: devices are linked again with a code.
    }
  }

  void notifyListeners() {}

  /// Keeps the playlists equal, if the app knows how.
  ListSyncService? sync;

  final CredentialVault vault;
  final File? file;
  final int port;

  /// This very app, if it lets itself be managed too: it must not be offered.
  final bool Function(Uri address)? isMe;

  /// How many addresses to try together.
  final int workers;
  final String _myName;
  final void Function(String message)? log;

  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..idleTimeout = const Duration(seconds: 3);
  final _random = Random.secure();
  List<ManagedDevice> _devices = const [];
  List<FoundDevice> _found = const [];
  Future<void>? _searching;
  bool _closed = false;

  List<ManagedDevice> get devices => _devices;

  /// Devices found and not linked yet.
  List<FoundDevice> get found => [
    for (final f in _found)
      if (!_devices.any((d) => f.keys.contains(d.id))) f,
  ];

  bool get searching => _searching != null;

  static String _hash(String token) => '${sha256.convert(utf8.encode(token))}';

  /// In the keychain, in front of the devices' keys.
  static const keyPrefix = 'device:';

  static String _key(String id) => '$keyPrefix$id';

  // ------------------------------------------------------------------ search

  /// Asks every address on the home network whether Palinsestra is there. This
  /// way it needs neither permissions nor network announcements, which many
  /// routers block.
  ///
  /// [near] are home network addresses known in some other way: in a container
  /// one's own cards only show the internal network.
  Future<void> search({Iterable<InternetAddress> near = const []}) =>
      _searching ??= _search(near).whenComplete(() {
        _searching = null;
        notifyListeners();
      });

  Future<void> _search(Iterable<InternetAddress> near) async {
    scheduleMicrotask(notifyListeners);
    final addresses = await _neighbours(near);
    final found = <FoundDevice>[];
    // A TV's Wi-Fi may be asleep and lose the first requests: those that did
    // not answer (not those that refused) are tried again, with more patience.
    var left = addresses;
    for (final seconds in const [1, 3]) {
      final silent = <Uri>[];
      final queue = left.iterator;
      Future<void> worker() async {
        while (!_closed && queue.moveNext()) {
          final address = queue.current;
          final f = await _hello(
            address,
            seconds: seconds,
            onSilence: () => silent.add(address),
          );
          if (f == null || (isMe?.call(f.address) ?? false)) continue;
          found.add(f);
          // Whoever answers shows up at once, without waiting for the silent
          // ones.
          _found = [...found];
          notifyListeners();
        }
      }

      await Future.wait([for (var i = 0; i < workers; i++) worker()]);
      left = silent;
    }
    _found = found;
    // Whoever changed address is recognised by its fingerprint.
    for (final f in found) {
      for (final d in _devices.where((d) => f.keys.contains(d.id)).toList()) {
        if (d.address != f.address) await _set(d.copyWith(address: f.address));
      }
    }
  }

  Future<List<Uri>> _neighbours(Iterable<InternetAddress> near) async {
    final own = <InternetAddress>[];
    try {
      for (final card in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        own.addAll(card.addresses);
      }
    } on SocketException {
      // The others stay.
    }
    return [
      for (final net in homeNets([
        ...near,
        for (final d in _devices) ?InternetAddress.tryParse(d.address.host),
        ...own,
      ]).take(4))
        for (var i = 1; i < 255; i++) Uri.parse('http://$net$i:$port/'),
    ];
  }

  /// Home /24 networks that [addresses] belong to, like `192.168.1.`. The
  /// `172.16`-`172.31` ones go last: they are usually Docker's.
  static List<String> homeNets(Iterable<InternetAddress> addresses) {
    bool inside(InternetAddress a) =>
        a.rawAddress[0] == 172 && a.rawAddress[1] >= 16;
    final home = [
      for (final a in addresses)
        // Public networks and those of company VPNs are not home.
        if (isHomeAddress(a) && !a.isLoopback && !a.isLinkLocal) a,
    ];
    return {
      for (final last in [false, true])
        for (final a in home)
          if (inside(a) == last)
            a.address.substring(0, a.address.lastIndexOf('.') + 1),
    }.toList();
  }

  Future<FoundDevice?> _hello(
    Uri address, {
    int seconds = 1,
    void Function()? onSilence,
  }) async {
    // A separate connection: whoever is not there must not make others wait.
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
      // A closed port refuses at once (with a system code): Palinsestra is not
      // there.
      if (e is TimeoutException ||
          (e is SocketException && !'$e'.contains('refused'))) {
        onSilence?.call();
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  // ----------------------------------------------------------------- linking

  /// Reads what the user types: `192.168.1.50`, `192.168.1.50:8755` or the
  /// whole address. `null` if it is no good.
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

  /// Links the device at [address] with the code it is showing.
  Future<ManagedDevice> pair(Uri address, String code) async {
    final answer = await _ask(address, 'login', {
      'code': code.replaceAll(RegExp(r'\D'), ''),
      'name': _myName,
      'app': true,
    });
    if (answer case {'token': final String token} when token.length >= 32) {
      final id = _hash(token).substring(0, 16);
      await vault.write(_key(id), SourceCredentials(token: token));
      // It is linked by now: if it does not say its name it does not matter.
      final state = await _ask(
        address,
        'api/state',
        null,
        token,
      ).onError<DeviceException>((_, _) => const {});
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
    throw DeviceException(
      tr(
        'There is no Palinsestra at this address',
        'A questo indirizzo non c\'è Palinsestra',
      ),
    );
  }

  static String get _systemName => switch (Platform.operatingSystem) {
    'macos' => 'Palinsestra (Mac)',
    'windows' => 'Palinsestra (Windows)',
    'linux' => 'Palinsestra (Linux)',
    'android' => 'Palinsestra (Android)',
    _ => 'Palinsestra',
  };

  Future<void> rename(ManagedDevice device, String name) async {
    if (name.trim().isNotEmpty) await _set(device.copyWith(name: name.trim()));
  }

  /// Unlinks [device]; if it is switched off it is at least forgotten.
  Future<void> forget(ManagedDevice device) async {
    try {
      await call(device, 'api/leave', {});
    } on DeviceException {
      // It stays among that one's devices: it can be removed from there.
    }
    await vault.delete(_key(device.id));
    _devices = [
      for (final d in _devices)
        if (d.id != device.id) d,
    ];
    await _save();
    sync?.pruned();
  }

  Future<void> _set(ManagedDevice device) async {
    _devices = [for (final d in _devices) d.id == device.id ? device : d];
    await _save();
  }

  Future<void> _saving = Future.value();

  /// One at a time: they go through the same temporary file.
  Future<void> _save() {
    notifyListeners();
    return _saving = _saving.then((_) => _write());
  }

  Future<void> _write() async {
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
      log?.call(
        tr(
          'Managed devices not saved: $e',
          'Dispositivi gestiti non salvati: $e',
        ),
      );
    }
  }

  // ---------------------------------------------------------------- requests

  /// A request to a linked device. If it no longer answers at its address it is
  /// looked for on the network, and tried again (not with [seek] false: whoever
  /// asks continuously must not scan the network every time).
  Future<Map<String, Object?>> call(
    ManagedDevice device,
    String path, [
    Map<String, Object?>? data,
    bool seek = true,
  ]) async {
    final token = (await vault.read(_key(device.id)))?.token;
    if (token == null) {
      throw DeviceException(
        tr(
          'Access key not found: unlink the device and link it again',
          'Chiave d\'accesso non trovata: scollega il dispositivo e ricollegalo',
        ),
      );
    }
    // If the answer is lost it is retried: with the same `op` the device does
    // not carry out the same change twice.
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
    // Adding a list means downloading it, and exporting it means receiving it
    // all: it can take a long time.
    final slow = const {
      'api/guideSources',
      'api/guideCheck',
      'api/add',
      'api/edit',
      'api/put',
      'api/export',
      'api/import',
      'api/choose',
    }.contains(path);
    try {
      return await (() async {
        final req = await _client.openUrl(
          data == null ? 'GET' : 'POST',
          address.resolve(path),
        );
        req.headers.set('accept-language', language);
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
          _ => tr(
            'The device answered with an error',
            'Il dispositivo ha risposto con un errore',
          ),
        });
      })().timeout(Duration(seconds: slow ? 120 : 20));
    } on FormatException {
      throw DeviceException(
        tr(
          'There is no Palinsestra at this address',
          'A questo indirizzo non c\'è Palinsestra',
        ),
      );
    } on TimeoutException {
      throw _silent;
    } on IOException {
      throw _silent;
    }
  }

  static DeviceException get _silent => DeviceException(
    tr(
      'No answer. Is Palinsestra open on that device, on the same network?',
      'Non risponde. Palinsestra è aperta su quel dispositivo, nella stessa rete?',
    ),
    unreachable: true,
  );

  /// Also stops a search in progress.
  void close() {
    _closed = true;
    _client.close(force: true);
  }
}
