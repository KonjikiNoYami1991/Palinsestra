// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

/// Channel logos kept on disk: downloaded once, they stay even without network.
///
/// - beyond [freshFor] they are downloaded again; if the server does not answer
///   the old copy is used;
/// - at most [maxTotal] bytes in all: [trim] removes the least recent;
/// - a logo that does not arrive is not requested again for [retryAfter].
final class LogoCache {
  LogoCache(
    this.directory, {
    this.freshFor = const Duration(days: 14),
    this.retryAfter = const Duration(minutes: 10),
    this.maxTotal = 100 * 1000 * 1000,
    this.maxLogo = 5 * 1000 * 1000,
    this.patience = const Duration(seconds: 30),
  });

  /// The app's own; `null` (tests, detached windows) = in memory only.
  static LogoCache? instance;

  final Directory directory;
  final Duration freshFor;
  final Duration retryAfter;
  final int maxTotal;
  final int maxLogo;

  /// How long a logo is waited for.
  final Duration patience;

  static const _parallel = 6;
  final _client = NetworkOptions.client(timeout: const Duration(seconds: 10));
  final _failed = <String, DateTime>{};
  final _loading = <String, Future<Uint8List>>{};
  final _waiting = Queue<Completer<void>>();
  int _running = 0;

  File _file(String url) => File(
    '${directory.path}${Platform.pathSeparator}'
    '${sha256.convert(utf8.encode(url))}',
  );

  /// The logo's bytes, from disk or network. Throws an exception if there is
  /// none.
  Future<Uint8List> load(String url) =>
      _loading[url] ??= _load(url).whenComplete(() {
        _loading.remove(url);
      });

  Future<Uint8List> _load(String url) async {
    final file = _file(url);
    final stat = await file.stat();
    final saved = stat.type == FileSystemEntityType.file && stat.size > 0;
    if (saved && DateTime.now().difference(stat.modified) < freshFor) {
      return file.readAsBytes();
    }
    final failed = _failed[url];
    if (failed != null && DateTime.now().difference(failed) < retryAfter) {
      if (saved) return file.readAsBytes();
      throw HttpException(tr('Logo not available', 'Logo non disponibile'));
    }
    try {
      final bytes = await _download(Uri.parse(url));
      _failed.remove(url);
      await _save(file, bytes);
      return bytes;
    } on Object {
      _failed[url] = DateTime.now();
      if (saved) return file.readAsBytes();
      rethrow;
    }
  }

  Future<Uint8List> _download(Uri url) async {
    if (_running >= _parallel) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await _fetch(url).timeout(patience);
    } finally {
      // The slot goes to whoever is waiting, without being freed.
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  /// Whoever waited gives up after [patience]: the connection must be given up
  /// too, or a site that hangs would keep it forever.
  Future<Uint8List> _fetch(Uri url) async {
    final clock = Stopwatch()..start();
    final request = await _client.getUrl(url);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      NetworkOptions.current.userAgent,
    );
    final response = await request.close().timeout(
      patience,
      onTimeout: () {
        request.abort();
        throw TimeoutException(null, patience);
      },
    );
    final body = response.timeout(patience);
    if (response.statusCode != HttpStatus.ok) {
      await body.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in body) {
      if (clock.elapsed > patience) throw TimeoutException(null, patience);
      out.add(chunk);
      if (out.length > maxLogo) {
        throw HttpException(tr('Logo too large', 'Logo troppo grande'));
      }
    }
    if (out.isEmpty) throw HttpException(tr('Empty logo', 'Logo vuoto'));
    return out.takeBytes();
  }

  Future<void> _save(File file, Uint8List bytes) async {
    try {
      await directory.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: false);
      await part.rename(file.path);
    } on FileSystemException {
      // Disk full or folder not writable: the logo is shown anyway.
    }
  }

  /// Throws away the file of [url] (it was not an image).
  Future<void> discard(String url) async {
    _failed[url] = DateTime.now();
    try {
      await _file(url).delete();
    } on FileSystemException {
      // Already removed.
    }
  }

  /// Removes the least recent logos beyond [maxTotal]; to be called at startup.
  Future<void> trim() async {
    try {
      if (!await directory.exists()) return;
      final files = <(File, FileStat)>[
        await for (final f in directory.list())
          if (f is File) (f, await f.stat()),
      ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
      var total = 0;
      for (final (file, stat) in files) {
        total += stat.size;
        if (total > maxTotal || file.path.endsWith('.part')) {
          await file.delete();
        }
      }
    } on FileSystemException catch (e) {
      debugPrint(
        tr('Logo cleanup failed: $e', 'Pulizia dei loghi non riuscita: $e'),
      );
    }
  }

  void close() => _client.close(force: true);
}

/// A logo read from [LogoCache].
@immutable
class LogoImage extends ImageProvider<LogoImage> {
  const LogoImage(this.cache, this.url);

  final LogoCache cache;
  final String url;

  @override
  Future<LogoImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(LogoImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _codec(decode),
        scale: 1,
        debugLabel: url,
      );

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    try {
      final bytes = await cache.load(url);
      try {
        return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      } on Object {
        unawaited(cache.discard(url));
        rethrow;
      }
    } on Object {
      // An error does not stay in the image memory: it is retried later.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is LogoImage && other.url == url && identical(other.cache, cache);

  @override
  int get hashCode => Object.hash(url, cache);
}
