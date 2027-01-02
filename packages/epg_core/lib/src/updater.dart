// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'reader.dart';
import 'store.dart';

/// Outcome of [EpgUpdater.update].
enum EpgUpdateStatus {
  /// A new copy was downloaded and imported.
  updated,

  /// The server answered `304 Not Modified`, or the local file has not changed:
  /// data unchanged.
  notModified,
}

/// Result of [EpgUpdater.update].
final class EpgUpdateResult {
  const EpgUpdateResult(this.status, {this.stats, this.bytes = 0});

  final EpgUpdateStatus status;

  /// Import statistics (only if [EpgUpdateStatus.updated]).
  final EpgImportStats? stats;

  /// Bytes downloaded (after any HTTP decompression).
  final int bytes;

  @override
  String toString() => 'EpgUpdateResult(${status.name}, $stats, $bytes bytes)';
}

/// Unexpected HTTP response (neither 200 nor 304).
final class EpgHttpException implements IOException {
  const EpgHttpException(this.statusCode, this.url);

  final int statusCode;
  final Uri url;

  @override
  String toString() => 'EpgHttpException: HTTP $statusCode for $url';
}

/// Downloads an EPG source over HTTP(S) and imports it into an [EpgStore].
///
/// - **Conditional update:** if the source was already imported from the same
///   address, the saved `ETag` and `Last-Modified` are sent back
///   (`If-None-Match` / `If-Modified-Since`); with `304` nothing is downloaded.
/// - **Never half the data:** the file is first downloaded to a temporary
///   folder and then imported in a single transaction; if the download or the
///   reading fails the previous copy stays and the validators do not change.
/// - Gzip: both `Content-Encoding: gzip` (decompressed by [HttpClient]) and
///   `.xml.gz` and `.xz` files (recognised by [XmltvReader] from the magic bytes).
final class EpgUpdater {
  EpgUpdater(
    this.store, {
    HttpClient? client,
    this.reader = const XmltvReader(),
    this.tempDir,
    this.idleTimeout = const Duration(seconds: 60),
    this.maxTime = const Duration(minutes: 30),
    this.userAgent,
  }) : _client = client ?? NetworkOptions.client(),
       _ownsClient = client == null;

  final EpgStore store;
  final XmltvReader reader;

  /// Maximum time without receiving bytes before giving up the download.
  final Duration idleTimeout;

  /// Maximum time for a whole download.
  final Duration maxTime;

  /// `null` = that of the network preferences.
  final String? userAgent;

  /// Where to save downloads before importing, created if missing (default: the
  /// system's temporary folder, which in a read-only container cannot be
  /// written and elsewhere is often memory: a guide can be hundreds of MB).
  final Directory? tempDir;

  final HttpClient _client;
  final bool _ownsClient;

  /// Updates source [source] by downloading it from [url]. With [force] the
  /// request is not conditional (it is downloaded again anyway).
  ///
  /// [savedUrl] is the address to save in the database and to compare for the
  /// conditional request (default: [url]). It is needed when [url] contains
  /// credentials: the version with placeholders is saved. [headers] are added
  /// to the request (e.g. `Authorization`).
  ///
  /// Throws [EpgHttpException] for responses other than 200/304,
  /// [TimeoutException] if the server stops sending data, and the reading
  /// exceptions (e.g. [FormatException] for a truncated XMLTV).
  Future<EpgUpdateResult> update(
    String source,
    Uri url, {
    bool force = false,
    String? savedUrl,
    Map<String, String> headers = const {},
  }) async {
    final saved = savedUrl ?? url.toString();
    final prev = store.sourceInfo(source);
    final network = NetworkOptions.current;
    if (isFtp(url)) {
      final known = !force && prev?.importedAt != null && prev?.url == saved
          ? prev!.etag
          : null;
      final file = await ftpGet(
        url,
        headers: headers,
        knownTag: known,
        timeout: network.timeout,
      );
      if (file.body case final body?) {
        return _import(source, body, saved, file.tag, null);
      }
      store.markChecked(source, etag: file.tag);
      return const EpgUpdateResult(EpgUpdateStatus.notModified);
    }
    if (_ownsClient) _client.connectionTimeout = network.timeout;
    final request = await _client.getUrl(url);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      userAgent ?? network.userAgent,
    );
    headers.forEach(request.headers.set);
    if (!force &&
        prev != null &&
        prev.importedAt != null &&
        prev.url == saved) {
      if (prev.etag case final etag?) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      }
      if (prev.lastModified case final lm?) {
        request.headers.set(HttpHeaders.ifModifiedSinceHeader, lm);
      }
    }
    final response = await request.answer(idleTimeout);
    final etag = response.headers.first(HttpHeaders.etagHeader);
    final lastModified = response.headers.first(HttpHeaders.lastModifiedHeader);

    if (response.statusCode == HttpStatus.notModified) {
      await response.drain<void>();
      store.markChecked(source, etag: etag, lastModified: lastModified);
      return const EpgUpdateResult(EpgUpdateStatus.notModified);
    }
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw EpgHttpException(response.statusCode, url);
    }

    return _import(source, response, saved, etag, lastModified);
  }

  /// First everything into a file, then into the database in one go.
  Future<EpgUpdateResult> _import(
    String source,
    Stream<List<int>> body,
    String saved,
    String? etag,
    String? lastModified,
  ) async {
    final base = tempDir ?? Directory.systemTemp;
    if (tempDir != null) await base.create(recursive: true);
    final dir = await base.createTemp('epg');
    try {
      final file = File('${dir.path}/download');
      var bytes = 0;
      final since = Stopwatch()..start();
      await body
          .timeout(idleTimeout)
          .map((chunk) {
            bytes += chunk.length;
            // For example the address of a channel, which never ends.
            if (bytes > reader.maxBytes) {
              throw FormatException(
                tr('guide too large', 'guida troppo grande'),
              );
            }
            if (since.elapsed > maxTime) throw TimeoutException(null, maxTime);
            return chunk;
          })
          .pipe(file.openWrite());
      final stats = await store.import(
        source,
        reader.readFile(file.path),
        url: saved,
        etag: etag,
        lastModified: lastModified,
      );
      return EpgUpdateResult(
        EpgUpdateStatus.updated,
        stats: stats,
        bytes: bytes,
      );
    } finally {
      await dir.delete(recursive: true);
    }
  }

  /// Imports source [source] from the local file [path], only if its
  /// modification date or size changed since the last import (or with [force]).
  /// It also works on NAS and bind mounts, where filesystem notifications often
  /// do not arrive.
  Future<EpgUpdateResult> importFile(
    String source,
    String path, {
    bool force = false,
  }) async {
    final stat = await File(path).stat().timeout(idleTimeout);
    if (stat.type == FileSystemEntityType.notFound) {
      throw FileSystemException(tr('File not found', 'File non trovato'), path);
    }
    final modified = stat.modified.toUtc();
    if (!force && await fileChanged(source, path) == false) {
      store.markChecked(source);
      return const EpgUpdateResult(EpgUpdateStatus.notModified);
    }
    final stats = await store.import(
      source,
      reader.read(File(path).openRead().timeout(idleTimeout)),
      fileSize: stat.size,
      fileModified: modified,
    );
    return EpgUpdateResult(
      EpgUpdateStatus.updated,
      stats: stats,
      bytes: stat.size,
    );
  }

  /// `true` if file [path] differs from the last import of [source] (or was
  /// never imported), `false` if equal, `null` if it does not exist.
  Future<bool?> fileChanged(String source, String path) async {
    // Without blocking: a folder on a NAS that is off can take minutes.
    final stat = await File(path).stat().timeout(idleTimeout);
    if (stat.type == FileSystemEntityType.notFound) return null;
    final prev = store.sourceInfo(source);
    return prev?.importedAt == null ||
        prev!.fileSize != stat.size ||
        prev.fileModified?.millisecondsSinceEpoch !=
            stat.modified.toUtc().millisecondsSinceEpoch;
  }

  /// Interrupts the update in progress, if any, which fails: for closing without
  /// waiting for a whole guide. Nothing can be downloaded afterwards.
  void abort() {
    store.stopImport();
    if (_ownsClient) _client.close(force: true);
  }

  /// Closes the HTTP client, if created by this object.
  void close() {
    if (_ownsClient) _client.close();
  }
}
