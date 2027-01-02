// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:storage_core/language.dart';

/// The WorldLiveTV component on Android: it runs inside the app, in the
/// embedded Python (on a computer it is a separate program, see `WltvSidecar`).
/// It starts at the first request; the addon is downloaded from its authors on
/// first use.
class AndroidWltv implements PluginResolver, WltvCatalog, WltvAddon {
  AndroidWltv({required this.dataDir, required this.cacheDir});

  final String dataDir;
  final String cacheDir;

  static const _channel = MethodChannel('palinsestra/wltv');
  Future<WltvClient>? _starting;

  Future<WltvClient> _client() => _starting ??= _start().onError((e, s) {
    _starting = null; // retried at the next request
    Error.throwWithStackTrace(e!, s);
  });

  Future<WltvClient> _start() async {
    final random = Random.secure();
    final token = [
      for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16),
    ].join();
    final Map<String, Object?>? started;
    try {
      started = await _channel.invokeMapMethod<String, Object?>('start', {
        'data': dataDir,
        'cache': cacheDir,
        'token': token,
      });
    } on PlatformException catch (e) {
      throw WltvException(
        'unavailable',
        tr(
          'The WorldLiveTV component does not start on this device${e.message == null ? '' : ' (${e.message})'}',
          'Il componente WorldLiveTV non parte su questo dispositivo'
              '${e.message == null ? '' : ' (${e.message})'}',
        ),
      );
    } on MissingPluginException {
      throw WltvException(
        'unavailable',
        tr(
          'This version of the app does not include the WorldLiveTV component',
          'In questa versione dell\'app il componente WorldLiveTV non c\'è',
        ),
      );
    }
    final port = started?['port'] as int? ?? 0;
    if (port <= 0) {
      throw WltvException(
        'unavailable',
        tr(
          'The WorldLiveTV component does not start on this device',
          'Il componente WorldLiveTV non parte su questo dispositivo',
        ),
      );
    }
    // If the app was closed and opened again in the same process, the component
    // is still the one from before, with its token.
    return WltvClient(
      Uri.parse('http://127.0.0.1:$port'),
      started!['token'] as String,
    );
  }

  @override
  bool handles(String url) => isWltvUrl(url);

  /// As on a computer: if there is a VPN for this channel, the request to the
  /// broadcaster's site goes through it.
  @override
  Future<ResolvedStream> resolve(String url) async {
    final proxy = switch (NetworkOptions.tunnel) {
      final t? => t.proxy,
      _ => NetworkOptions.current.proxy,
    };
    return (await _client()).resolve(url, proxy: proxy ?? '');
  }

  /// `null` = ready. On first start it waits for the addon to be downloaded.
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

  @override
  Future<WltvAddonStatus> addonStatus() async =>
      (await _client()).addonStatus();

  @override
  Future<WltvAddonStatus> updateAddon() async =>
      (await _client()).updateAddon();

  @override
  Future<WltvAddonStatus> rollbackAddon() async =>
      (await _client()).rollbackAddon();
}
