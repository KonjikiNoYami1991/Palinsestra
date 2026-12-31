// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:backend_core/backend_core.dart' show isRemoteUrl;
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart' show ForeignList;
import 'package:storage_core/language.dart';

/// Only one Palinsestra per data folder: two together would do recordings and
/// updates twice.
///
/// The first one writes a local port and a random key in [fileName]; whoever
/// starts later hands it the playlist to open and closes.
final class SingleInstance {
  SingleInstance._(this._server, this._file, this._key) {
    _server.listen(_accept);
  }

  static const fileName = 'istanza.json';

  final ServerSocket _server;
  final File _file;
  final String _key;

  /// Called when another copy of the app started and closed: with the playlist
  /// to open, or `null` if the app was simply launched again.
  void Function(String? playlist)? onOpen;

  /// The playlist among the app's arguments, with its full path.
  static String? playlistIn(List<String> args) {
    for (final a in args) {
      if (isRemoteUrl(a)) return a;
      if (ForeignList.extensions.contains(a.split('.').last.toLowerCase())) {
        final f = a.startsWith('file://')
            ? File.fromUri(Uri.parse(a))
            : File(a);
        if (f.existsSync()) return f.absolute.path;
      }
    }
    return null;
  }

  /// `null` if another copy is already open, which was given [playlist].
  static Future<SingleInstance?> claim(String root, {String? playlist}) async {
    final file = File('$root${Platform.pathSeparator}$fileName');
    if (await _handOver(file, playlist)) return null;
    final random = Random.secure();
    final key = base64Url.encode([
      for (var i = 0; i < 24; i++) random.nextInt(256),
    ]);
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({'port': server.port, 'key': key}),
      flush: true,
    );
    return SingleInstance._(server, file, key);
  }

  static Future<bool> _handOver(File file, String? playlist) async {
    const patience = Duration(seconds: 2);
    Socket? socket;
    try {
      if (jsonDecode(await file.readAsString()) case {
        'port': final int port,
        'key': final String key,
      }) {
        socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: patience,
        );
        socket.done.ignore();
        socket.writeln(jsonEncode({'key': key, 'open': ?playlist}));
        final answer = await utf8.decoder
            .bind(socket)
            .transform(const LineSplitter())
            .first
            .timeout(patience);
        return answer == key.split('').reversed.join();
      }
    } on Object {
      // Nobody answers: the file was left behind by an abrupt close.
    } finally {
      socket?.destroy();
    }
    return false;
  }

  void _accept(Socket socket) {
    socket.done.ignore();
    unawaited(() async {
      try {
        final line = await utf8.decoder
            .bind(socket)
            .transform(const LineSplitter())
            .first
            .timeout(const Duration(seconds: 5));
        final m = jsonDecode(line);
        if (m is! Map || m['key'] != _key) return;
        // The answer proves that Palinsestra is really at that port.
        socket.writeln(_key.split('').reversed.join());
        await socket.flush();
        onOpen?.call(m['open'] as String?);
      } on Object catch (e) {
        debugPrint(
          tr(
            'Request to open ignored: ${e.runtimeType}',
            'Richiesta di apertura ignorata: ${e.runtimeType}',
          ),
        );
      } finally {
        socket.destroy();
      }
    }());
  }

  Future<void> close() async {
    await _server.close();
    try {
      await _file.delete();
    } on FileSystemException {
      // Already removed.
    }
  }
}
