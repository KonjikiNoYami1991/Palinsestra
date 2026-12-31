// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:storage_core/language.dart';

/// What whoever presents a token can do.
enum AccessLevel {
  none,

  /// Only playlist, guide and streams (the token ends up in the addresses given
  /// to players, so it must not allow anything else).
  player,

  /// Like [player], plus recording. Never in addresses: only the devices linked
  /// by the administrator receive it.
  control,

  /// Everything.
  admin,
}

/// The server's tokens. The players' one is derived from the administration
/// one: changing the latter changes both.
final class AccessTokens {
  AccessTokens(this.admin)
    : player = Hmac(
        sha256,
        utf8.encode(admin),
      ).convert(utf8.encode('palinsestra-player')).toString().substring(0, 40) {
    if (admin.length < minLength) {
      throw FormatException(
        tr(
          'The administration token must have at least $minLength characters',
          'Il token di amministrazione deve avere almeno $minLength caratteri',
        ),
      );
    }
  }

  /// Explicit token, or the one saved in [file] (created if missing).
  factory AccessTokens.load(String? explicit, File file) {
    if (explicit != null) return AccessTokens(explicit);
    if (file.existsSync()) {
      final saved = file.readAsStringSync().trim();
      if (saved.isNotEmpty) return AccessTokens(saved);
    }
    final token = newToken();
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('');
    restrictToOwner(file.path);
    file.writeAsStringSync('$token\n', flush: true);
    return AccessTokens(token);
  }

  static const minLength = 16;

  final String admin;
  final String player;

  /// Recording token that goes with [viewer], that is [player] or a user's one:
  /// changing that changes this too.
  String controlOf(String viewer) => Hmac(
    sha256,
    utf8.encode(admin),
  ).convert(utf8.encode('palinsestra-control\n$viewer')).toString();

  late final String control = controlOf(player);

  AccessLevel levelOf(String? token) {
    if (token == null || token.isEmpty) return AccessLevel.none;
    if (sameToken(token, admin)) return AccessLevel.admin;
    if (sameToken(token, control)) return AccessLevel.control;
    if (sameToken(token, player)) return AccessLevel.player;
    return AccessLevel.none;
  }
}

/// Random 256-bit token, valid in addresses.
String newToken() {
  final random = Random.secure();
  return base64Url
      .encode([for (var i = 0; i < 32; i++) random.nextInt(256)])
      .replaceAll('=', '');
}

/// Constant-time comparison (on the fingerprints, length included).
bool sameToken(String a, String b) {
  final x = sha256.convert(utf8.encode(a)).bytes;
  final y = sha256.convert(utf8.encode(b)).bytes;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

/// `600` permissions where they exist (not on Windows).
void restrictToOwner(String path) {
  if (Platform.isWindows) return;
  final r = Process.runSync('chmod', ['600', path]);
  if (r.exitCode != 0) {
    throw FileSystemException(
      tr('Permissions not set', 'Permessi non impostati'),
      path,
    );
  }
}

/// True if [address] belongs to this machine or to a private network: LAN,
/// Docker, link-local and the shared network `100.64.0.0/10` used by Tailscale.
bool isLocalNetwork(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal) return true;
  var b = address.rawAddress;
  if (b.length == 16) {
    // IPv4 inside IPv6 (`::ffff:192.168.1.2`).
    final mapped =
        b.take(10).every((x) => x == 0) && b[10] == 0xff && b[11] == 0xff;
    if (!mapped) return (b[0] & 0xfe) == 0xfc;
    b = b.sublist(12);
  }
  return b[0] == 10 ||
      b[0] == 127 ||
      (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 169 && b[1] == 254) ||
      (b[0] == 100 && b[1] >= 64 && b[1] < 128);
}
