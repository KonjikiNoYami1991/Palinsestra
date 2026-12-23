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

/// Loghi dei canali conservati su disco: si scaricano una volta e restano
/// anche senza rete.
///
/// - oltre [freshFor] si riscaricano; se il server non risponde vale la copia
///   vecchia;
/// - al massimo [maxTotal] byte in tutto: [trim] toglie i meno recenti;
/// - un logo che non arriva non si richiede di nuovo per [retryAfter].
final class LogoCache {
  LogoCache(
    this.directory, {
    this.freshFor = const Duration(days: 14),
    this.retryAfter = const Duration(minutes: 10),
    this.maxTotal = 100 * 1000 * 1000,
    this.maxLogo = 5 * 1000 * 1000,
  });

  /// Quella dell'app; `null` (test, finestre staccate) = solo in memoria.
  static LogoCache? instance;

  final Directory directory;
  final Duration freshFor;
  final Duration retryAfter;
  final int maxTotal;
  final int maxLogo;

  static const _parallel = 6;
  final _client = NetworkOptions.client(timeout: const Duration(seconds: 10))
    ..maxConnectionsPerHost = _parallel;
  final _failed = <String, DateTime>{};
  final _loading = <String, Future<Uint8List>>{};
  final _waiting = Queue<Completer<void>>();
  int _running = 0;

  File _file(String url) => File(
    '${directory.path}${Platform.pathSeparator}'
    '${sha256.convert(utf8.encode(url))}',
  );

  /// Byte del logo, dal disco o dalla rete. Lancia un'eccezione se non c'è.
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
      throw const HttpException('Logo non disponibile');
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
      return await _fetch(url).timeout(const Duration(seconds: 30));
    } finally {
      // Il posto passa a chi aspetta, senza liberarsi.
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  Future<Uint8List> _fetch(Uri url) async {
    final request = await _client.getUrl(url);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      NetworkOptions.current.userAgent,
    );
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response) {
      out.add(chunk);
      if (out.length > maxLogo) throw const HttpException('Logo troppo grande');
    }
    if (out.isEmpty) throw const HttpException('Logo vuoto');
    return out.takeBytes();
  }

  Future<void> _save(File file, Uint8List bytes) async {
    try {
      await directory.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: false);
      await part.rename(file.path);
    } on FileSystemException {
      // Disco pieno o cartella non scrivibile: il logo si vede lo stesso.
    }
  }

  /// Butta il file di [url] (non era un'immagine).
  Future<void> discard(String url) async {
    _failed[url] = DateTime.now();
    try {
      await _file(url).delete();
    } on FileSystemException {
      // Già tolto.
    }
  }

  /// Toglie i loghi meno recenti oltre [maxTotal]; da chiamare all'avvio.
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
      debugPrint('Pulizia dei loghi non riuscita: $e');
    }
  }

  void close() => _client.close(force: true);
}

/// Un logo letto da [LogoCache].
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
      // Un errore non resta nella memoria delle immagini: più tardi si riprova.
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
