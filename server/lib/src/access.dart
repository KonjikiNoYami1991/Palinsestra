// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Cosa può fare chi presenta un token.
enum AccessLevel {
  none,

  /// Solo playlist, guida e stream (il token finisce negli indirizzi dati ai
  /// player, quindi non deve permettere altro).
  player,

  /// Come [player], e in più registrare. Mai negli indirizzi: lo ricevono
  /// solo i dispositivi collegati da chi amministra.
  control,

  /// Tutto.
  admin,
}

/// Token del server. Quello per i player si ricava da quello di
/// amministrazione: cambiando il secondo cambiano entrambi.
final class AccessTokens {
  AccessTokens(this.admin)
    : player = Hmac(
        sha256,
        utf8.encode(admin),
      ).convert(utf8.encode('palinsestra-player')).toString().substring(0, 40) {
    if (admin.length < minLength) {
      throw const FormatException(
        'Il token di amministrazione deve avere almeno $minLength caratteri',
      );
    }
  }

  /// Token esplicito, oppure quello salvato in [file] (creato se manca).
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

  /// Token per registrare che accompagna [viewer], cioè [player] o quello di
  /// un utente: cambiando quello cambia anche questo.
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

/// Token casuale da 256 bit, valido negli indirizzi.
String newToken() {
  final random = Random.secure();
  return base64Url
      .encode([for (var i = 0; i < 32; i++) random.nextInt(256)])
      .replaceAll('=', '');
}

/// Confronto a tempo costante (sulle impronte, lunghezza compresa).
bool sameToken(String a, String b) {
  final x = sha256.convert(utf8.encode(a)).bytes;
  final y = sha256.convert(utf8.encode(b)).bytes;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

/// Permessi `600` dove esistono (non su Windows).
void restrictToOwner(String path) {
  if (Platform.isWindows) return;
  final r = Process.runSync('chmod', ['600', path]);
  if (r.exitCode != 0) {
    throw FileSystemException('Permessi non impostati', path);
  }
}

/// Vero se [address] è di questa macchina o di una rete privata: LAN, Docker,
/// link-local e la rete condivisa `100.64.0.0/10` usata da Tailscale.
bool isLocalNetwork(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal) return true;
  var b = address.rawAddress;
  if (b.length == 16) {
    // IPv4 dentro IPv6 (`::ffff:192.168.1.2`).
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
