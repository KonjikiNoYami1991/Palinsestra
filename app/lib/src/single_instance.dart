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
/// The first one holds [lockName], which the system frees when the process ends
/// (even badly), and writes a local port and a random key in [fileName]; whoever
/// starts later hands it the playlist to open and closes.
final class SingleInstance {
  SingleInstance._(this._server, this._file, this._key, this._lock) {
    _server.listen(_accept);
  }

  static const fileName = 'istanza.json';
  static const lockName = 'istanza.lock';

  final ServerSocket _server;
  final File _file;
  final String _key;
  final RandomAccessFile _lock;

  /// Called when another copy of the app started and closed: with the playlist
  /// to open, or `null` if the app was simply launched again.
  void Function(String? playlist)? onOpen;

  /// The playlist among the app's arguments, with its full path.
  static String? playlistIn(List<String> args) {
    for (final a in args) {
      if (isRemoteUrl(a)) return a;
      if (ForeignList.extensions.contains(a.split('.').last.toLowerCase())) {
        final f = a.startsWith('file://') ? _fileAt(a) : File(a);
        if (f != null && f.existsSync()) return f.absolute.path;
      }
    }
    return null;
  }

  /// `null` if [address] cannot be a path: a name in an old encoding (not
  /// UTF-8), or another computer's.
  static File? _fileAt(String address) {
    try {
      final uri = Uri.parse(address);
      return File.fromUri(
        uri.host == 'localhost' ? uri.replace(host: '') : uri,
      );
    } on Object {
      return null;
    }
  }

  /// `null` if another copy is already open, which was given [playlist].
  ///
  /// The other one may be still starting, or closing: it is waited for
  /// [patience]. Throws a [StateError], to show to the user, if it is open and
  /// does not answer: opening the same data twice would ruin them.
  static Future<SingleInstance?> claim(
    String root, {
    String? playlist,
    Duration patience = const Duration(seconds: 20),
  }) async {
    final file = File('$root${Platform.pathSeparator}$fileName');
    await file.parent.create(recursive: true);
    final lock = await File('$root${Platform.pathSeparator}$lockName')
        .open(mode: FileMode.append);
    SingleInstance? out;
    try {
      final waited = Stopwatch()..start();
      while (!_tryLock(lock)) {
        if (await _handOver(file, playlist)) return null;
        if (waited.elapsed > patience) {
          throw StateError(
            tr(
              'Palinsestra is already open but does not answer. Close it (or '
                  'end it from the list of running programs) and try again',
              'Palinsestra è già aperto ma non risponde. Chiudilo (o '
                  'terminalo dall\'elenco dei programmi in esecuzione) e '
                  'riprova',
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      // Versions without the lock.
      if (await _handOver(file, playlist)) return null;
      final random = Random.secure();
      final key = base64Url.encode([
        for (var i = 0; i < 24; i++) random.nextInt(256),
      ]);
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      await file.writeAsString(
        jsonEncode({'port': server.port, 'key': key}),
        flush: true,
      );
      return out = SingleInstance._(server, file, key, lock);
    } finally {
      if (out == null) await lock.close();
    }
  }

  /// `false` if another copy holds it. Where there are no locks (some network
  /// disks) the port alone decides.
  static bool _tryLock(RandomAccessFile lock) {
    try {
      lock.lockSync();
      return true;
    } on FileSystemException catch (e) {
      // EAGAIN (35 on macOS) and EACCES, ERROR_LOCK_VIOLATION on Windows.
      return !const {11, 35, 13, 33}.contains(e.osError?.errorCode);
    }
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

  /// It no longer answers. With [keepLock] whoever opens the app again still
  /// waits for this process to end: its data are not closed yet.
  Future<void> close({bool keepLock = false}) async {
    await _server.close();
    try {
      // Not the one another copy may have written.
      if ((await _file.readAsString()).contains(_key)) await _file.delete();
    } on FileSystemException {
      // Already removed.
    }
    if (!keepLock) await _lock.close();
  }
}
