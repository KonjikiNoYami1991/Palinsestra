// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'reader.dart';
import 'store.dart';

/// Esito di [EpgUpdater.update].
enum EpgUpdateStatus {
  /// Scaricata e importata una nuova copia.
  updated,

  /// Il server ha risposto `304 Not Modified`, o il file locale non è
  /// cambiato: dati invariati.
  notModified,
}

/// Risultato di [EpgUpdater.update].
final class EpgUpdateResult {
  const EpgUpdateResult(this.status, {this.stats, this.bytes = 0});

  final EpgUpdateStatus status;

  /// Statistiche dell'importazione (solo se [EpgUpdateStatus.updated]).
  final EpgImportStats? stats;

  /// Byte scaricati (dopo l'eventuale decompressione HTTP).
  final int bytes;

  @override
  String toString() => 'EpgUpdateResult(${status.name}, $stats, $bytes byte)';
}

/// Risposta HTTP inattesa (né 200 né 304).
final class EpgHttpException implements IOException {
  const EpgHttpException(this.statusCode, this.url);

  final int statusCode;
  final Uri url;

  @override
  String toString() => 'EpgHttpException: HTTP $statusCode per $url';
}

/// Scarica una sorgente EPG da HTTP(S) e la importa in un [EpgStore].
///
/// - **Aggiornamento condizionale:** se la sorgente è già stata importata dallo
///   stesso indirizzo, si rimandano `ETag` e `Last-Modified` salvati
///   (`If-None-Match` / `If-Modified-Since`); con `304` non si scarica nulla.
/// - **Mai dati a metà:** il file si scarica prima in una cartella temporanea
///   e poi si importa in una sola transazione; se il download o la lettura
///   falliscono resta la copia precedente e i validatori non cambiano.
/// - Gzip: sia `Content-Encoding: gzip` (decompresso da [HttpClient]) sia i
///   file `.xml.gz` (riconosciuti da [XmltvReader] dai magic byte).
final class EpgUpdater {
  EpgUpdater(
    this.store, {
    HttpClient? client,
    this.reader = const XmltvReader(),
    this.tempDir,
    this.idleTimeout = const Duration(seconds: 60),
    this.userAgent = 'Palinsestra',
  }) : _client = client ?? (HttpClient()..connectionTimeout = _connect),
       _ownsClient = client == null;

  static const _connect = Duration(seconds: 30);

  final EpgStore store;
  final XmltvReader reader;

  /// Tempo massimo senza ricevere byte prima di abbandonare il download.
  final Duration idleTimeout;
  final String userAgent;

  /// Dove salvare i download prima dell'importazione (default: temporanea
  /// di sistema).
  final Directory? tempDir;

  final HttpClient _client;
  final bool _ownsClient;

  /// Aggiorna la sorgente [source] scaricandola da [url]. Con [force] la
  /// richiesta non è condizionale (si riscarica comunque).
  ///
  /// [savedUrl] è l'indirizzo da salvare nell'archivio e da confrontare per
  /// la richiesta condizionale (predefinito: [url]). Serve quando [url]
  /// contiene credenziali: si salva la versione con i segnaposto.
  /// [headers] si aggiungono alla richiesta (es. `Authorization`).
  ///
  /// Lancia [EpgHttpException] per risposte diverse da 200/304,
  /// [TimeoutException] se il server smette di mandare dati, e le eccezioni
  /// di lettura (es. [FormatException] per un XMLTV troncato).
  Future<EpgUpdateResult> update(
    String source,
    Uri url, {
    bool force = false,
    String? savedUrl,
    Map<String, String> headers = const {},
  }) async {
    final saved = savedUrl ?? url.toString();
    final prev = store.sourceInfo(source);
    final request = await _client.getUrl(url);
    request.headers.set(HttpHeaders.userAgentHeader, userAgent);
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
    final response = await request.close();
    final etag = response.headers.value(HttpHeaders.etagHeader);
    final lastModified = response.headers.value(HttpHeaders.lastModifiedHeader);

    if (response.statusCode == HttpStatus.notModified) {
      await response.drain<void>();
      store.markChecked(source, etag: etag, lastModified: lastModified);
      return const EpgUpdateResult(EpgUpdateStatus.notModified);
    }
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw EpgHttpException(response.statusCode, url);
    }

    final dir = await (tempDir ?? Directory.systemTemp).createTemp('epg');
    try {
      final file = File('${dir.path}/download');
      var bytes = 0;
      await response
          .timeout(idleTimeout)
          .map((chunk) {
            bytes += chunk.length;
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

  /// Importa la sorgente [source] dal file locale [path], solo se data di
  /// modifica o dimensione sono cambiate dall'ultima importazione (o con
  /// [force]). Funziona anche su NAS e bind mount, dove le notifiche del
  /// filesystem spesso non arrivano.
  Future<EpgUpdateResult> importFile(
    String source,
    String path, {
    bool force = false,
  }) async {
    final stat = await File(path).stat();
    if (stat.type == FileSystemEntityType.notFound) {
      throw FileSystemException('File non trovato', path);
    }
    final modified = stat.modified.toUtc();
    if (!force && fileChanged(source, path) == false) {
      store.markChecked(source);
      return const EpgUpdateResult(EpgUpdateStatus.notModified);
    }
    final stats = await store.import(
      source,
      reader.readFile(path),
      fileSize: stat.size,
      fileModified: modified,
    );
    return EpgUpdateResult(
      EpgUpdateStatus.updated,
      stats: stats,
      bytes: stat.size,
    );
  }

  /// `true` se il file [path] è diverso dall'ultima importazione di
  /// [source] (o mai importato), `false` se uguale, `null` se non esiste.
  bool? fileChanged(String source, String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    final stat = f.statSync();
    final prev = store.sourceInfo(source);
    return prev?.importedAt == null ||
        prev!.fileSize != stat.size ||
        prev.fileModified?.millisecondsSinceEpoch !=
            stat.modified.toUtc().millisecondsSinceEpoch;
  }

  /// Chiude il client HTTP, se creato da questo oggetto.
  void close() {
    if (_ownsClient) _client.close();
  }
}
