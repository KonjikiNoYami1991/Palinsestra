// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';

import 'access.dart';

/// Links a TV without having to type the token with the remote control: the TV
/// shows a six-digit code, the administrator types it in the server page.
///
/// All in memory: a code is valid for a few minutes and only once.
final class TvPairing {
  TvPairing({this.lifetime = const Duration(minutes: 10)});

  final Duration lifetime;

  /// A stranger on the network must not be able to fill the memory.
  static const maxPending = 20;

  final _random = Random.secure();
  final _pending = <_Request>[];

  /// New request: [code] is shown, [key] stays with the TV and is used to
  /// collect the token.
  ({String code, String key}) begin() {
    _prune();
    if (_pending.length >= maxPending) _pending.removeAt(0);
    String code;
    do {
      code = '${_random.nextInt(1000000)}'.padLeft(6, '0');
    } while (_pending.any((r) => r.code == code));
    final request = _Request(code, newToken(), DateTime.now().add(lifetime));
    _pending.add(request);
    return (code: code, key: request.key);
  }

  /// Gives [token] to the TV showing [code], and [control] if it can record.
  /// False if the code does not exist.
  bool approve(String code, String token, {String? control}) {
    _prune();
    for (final r in _pending) {
      if (r.code == code && r.token == null) {
        r
          ..token = token
          ..control = control;
        return true;
      }
    }
    return false;
  }

  /// `null` if the request no longer exists; otherwise the token, when it is
  /// there.
  ({String? token, String? control})? collect(String key) {
    _prune();
    for (final r in _pending) {
      if (sameToken(r.key, key)) {
        if (r.token != null) _pending.remove(r);
        return (token: r.token, control: r.control);
      }
    }
    return null;
  }

  void _prune() {
    final now = DateTime.now();
    _pending.removeWhere((r) => !r.expires.isAfter(now));
  }
}

final class _Request {
  _Request(this.code, this.key, this.expires);

  final String code;
  final String key;
  final DateTime expires;
  String? token;
  String? control;
}

/// Likely format of a channel, from its address: the TV wants to know it before
/// opening it. `null` if it cannot be told.
String? tvKind(ServedChannel channel, PluginResolver? resolver) {
  final variants = channel.relayable(resolver);
  if (variants.isEmpty) return null;
  final v = variants.first;
  if (StreamHub.isFile(v)) return 'file';
  final path = Uri.tryParse(v.entry.streamUrl.trim())?.path.toLowerCase() ?? '';
  if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return 'hls';
  if (path.endsWith('.mpd')) return 'dash';
  if (path.endsWith('.ts')) return 'ts';
  if (path.endsWith('.flv')) return 'flv';
  return null;
}
