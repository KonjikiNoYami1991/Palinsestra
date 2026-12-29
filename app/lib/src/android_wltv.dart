// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;

/// Il componente di WorldLiveTV su Android: gira dentro l'app, nel Python
/// incorporato (sul computer è un programma a parte, vedi `WltvSidecar`).
/// Parte alla prima richiesta; l'addon si scarica dai suoi autori al primo uso.
class AndroidWltv implements PluginResolver, WltvCatalog {
  AndroidWltv({required this.dataDir, required this.cacheDir});

  final String dataDir;
  final String cacheDir;

  static const _channel = MethodChannel('palinsestra/wltv');
  Future<WltvClient>? _starting;

  Future<WltvClient> _client() => _starting ??= _start().onError((e, s) {
    _starting = null; // si riprova alla prossima richiesta
    Error.throwWithStackTrace(e!, s);
  });

  Future<WltvClient> _start() async {
    final random = Random.secure();
    final token = [
      for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16),
    ].join();
    final int? port;
    try {
      port = await _channel.invokeMethod<int>('start', {
        'data': dataDir,
        'cache': cacheDir,
        'token': token,
      });
    } on PlatformException catch (e) {
      throw WltvException(
        'unavailable',
        'Il componente WorldLiveTV non parte su questo dispositivo'
            '${e.message == null ? '' : ' (${e.message})'}',
      );
    } on MissingPluginException {
      throw const WltvException(
        'unavailable',
        'In questa versione dell\'app il componente WorldLiveTV non c\'è',
      );
    }
    if (port == null || port <= 0) {
      throw const WltvException(
        'unavailable',
        'Il componente WorldLiveTV non parte su questo dispositivo',
      );
    }
    return WltvClient(Uri.parse('http://127.0.0.1:$port'), token);
  }

  @override
  bool handles(String url) => isWltvUrl(url);

  /// Come sul computer: se per questo canale c'è una VPN, la richiesta al
  /// sito dell'emittente passa da lì.
  @override
  Future<ResolvedStream> resolve(String url) async {
    final proxy = switch (NetworkOptions.tunnel) {
      final t? => t.proxy,
      _ => NetworkOptions.current.proxy,
    };
    return (await _client()).resolve(url, proxy: proxy ?? '');
  }

  /// `null` = pronto. Al primo avvio aspetta che l'addon sia scaricato.
  @override
  Future<String?> check({
    Duration wait = const Duration(seconds: 40),
    Duration every = const Duration(seconds: 1),
  }) async {
    final WltvClient client;
    try {
      client = await _client();
    } on WltvException catch (e) {
      return e.message;
    }
    final end = DateTime.now().add(wait);
    while (true) {
      String? problem;
      try {
        problem = await client.problem();
      } on WltvException catch (e) {
        problem = e.message;
      }
      if (problem == null || DateTime.now().isAfter(end)) return problem;
      await Future<void>.delayed(every);
    }
  }

  @override
  Future<List<WltvList>> lists() async => (await _client()).lists();

  @override
  Future<String> listUrl(Map<String, Set<String>> picks) async =>
      (await _client()).listUrl(picks);
}
