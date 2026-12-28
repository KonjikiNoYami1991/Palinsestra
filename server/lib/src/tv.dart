// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';

import 'access.dart';

/// Collega una TV senza farle scrivere il token col telecomando: la TV mostra
/// un codice di sei cifre, chi amministra lo scrive nella pagina del server.
///
/// Tutto in memoria: un codice vale pochi minuti e una volta sola.
final class TvPairing {
  TvPairing({this.lifetime = const Duration(minutes: 10)});

  final Duration lifetime;

  /// Un estraneo nella rete non deve poter riempire la memoria.
  static const maxPending = 20;

  final _random = Random.secure();
  final _pending = <_Request>[];

  /// Nuova richiesta: [code] si mostra, [key] resta alla TV e serve a ritirare
  /// il token.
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

  /// Dà [token] alla TV che mostra [code], e [control] se può registrare.
  /// Falso se il codice non c'è.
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

  /// `null` se la richiesta non esiste più; altrimenti il token, quando c'è.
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

/// Formato probabile di un canale, dal suo indirizzo: la TV vuole saperlo
/// prima di aprirlo. `null` se non si capisce.
String? tvKind(ServedChannel channel, PluginResolver? resolver) {
  final variants = channel.relayable(resolver);
  if (variants.isEmpty) return null;
  final v = variants.first;
  if (StreamHub.isFile(v)) return 'file';
  final path = Uri.tryParse(v.entry.streamUrl.trim())?.path.toLowerCase() ?? '';
  if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return 'hls';
  if (path.endsWith('.ts')) return 'ts';
  return null;
}
