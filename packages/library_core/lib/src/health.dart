// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:storage_core/storage_core.dart';

import 'model.dart';

/// Esito del controllo di uno stream.
enum HealthStatus {
  /// Risponde e manda dati (o una playlist HLS con segmenti).
  ok,

  /// Risponde, ma il primo byte arriva dopo [StreamProbe.slowAfter].
  slow,

  /// 401/403: credenziali scadute, abbonamento finito o accesso negato.
  denied,

  /// 404/410: il canale non c'è più a quell'indirizzo.
  notFound,

  /// Errore del server (5xx) o altro codice HTTP inatteso.
  serverError,

  /// Nessuna risposta entro il tempo massimo.
  timeout,

  /// Host irraggiungibile (DNS, connessione rifiutata, TLS).
  unreachable,

  /// Risponde con una pagina web o altro che non è uno stream.
  notStream,

  /// Playlist HLS senza segmenti (canale spento o in pausa).
  emptyPlaylist,

  /// Protocollo che il controllo non sa verificare (rtmp, udp, rtsp…).
  unchecked,

  /// Link `plugin://` (serve il resolver WorldLiveTV).
  needsResolver;

  /// Lo stream funziona.
  bool get isAlive => this == ok || this == slow;

  /// Esito certo di un problema (non "non verificabile").
  bool get isProblem => !isAlive && this != unchecked && this != needsResolver;
}

/// Quanto una risposta somiglia a un blocco per Paese. Non c'è un modo certo
/// di saperlo se la sorgente non lo dice.
enum CountryBlock {
  no,

  /// Rifiuto senza spiegazioni (403): può essere il Paese, ma anche un link
  /// scaduto o un abbonamento.
  maybe,

  /// Lo dice la sorgente (codice 451 o un testo che ne parla).
  declared;

  static final _words = RegExp(
    r'geo[ _-]?(block|restrict|fenc|blocc)|'
    r'(available|allowed|accessible|viewable)[^.<]{0,40}'
    r'(country|region|territory|location)|'
    r'(disponibil|visibil|accessibil)[^.<]{0,40}(paese|territorio|estero)|'
    r'(land|region)[^.<]{0,20}nicht verf|'
    r'disponible[^.<]{0,40}(pays|territoire)',
    caseSensitive: false,
  );

  static CountryBlock of(int code, String text) =>
      code == 451 || code >= 400 && _words.hasMatch(text)
      ? declared
      : code == 403
      ? maybe
      : no;
}

/// Risultato del controllo di uno stream. Non contiene mai l'URL (può
/// avere credenziali): solo esito, tempi e codice HTTP.
class ProbeResult {
  const ProbeResult(
    this.status, {
    this.latency,
    this.httpCode,
    this.hls = false,
    this.countryBlock = CountryBlock.no,
  });

  final HealthStatus status;

  /// La sorgente rifiuta chi si collega da questo Paese? Non si salva.
  final CountryBlock countryBlock;

  /// Tempo fino al primo byte.
  final Duration? latency;
  final int? httpCode;

  /// Era una playlist HLS.
  final bool hls;

  @override
  String toString() => 'ProbeResult(${status.name}, $httpCode, $latency)';
}

/// Controlla se uno stream risponde, **con delicatezza**: una richiesta
/// `GET`, si legge solo l'inizio della risposta e si chiude. Per HLS si
/// segue al più una playlist di variante, senza scaricare segmenti.
final class StreamProbe {
  StreamProbe({
    HttpClient? client,
    this.timeout = const Duration(seconds: 10),
    this.slowAfter = const Duration(seconds: 3),
    this.userAgent,
  }) : _client = client ?? NetworkOptions.client(timeout: timeout),
       _ownsClient = client == null;

  final Duration timeout;
  final Duration slowAfter;
  final String? userAgent;
  final HttpClient _client;
  final bool _ownsClient;

  /// Byte letti al massimo per riconoscere il contenuto.
  static const sniffBytes = 64 * 1024;

  Future<ProbeResult> probe(
    String url, {
    String? userAgent,
    Map<String, String> headers = const {},
  }) async {
    final lower = url.trim().toLowerCase();
    if (lower.startsWith('plugin://')) {
      return const ProbeResult(HealthStatus.needsResolver);
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return const ProbeResult(HealthStatus.unchecked);
    }
    final watch = Stopwatch()..start();
    try {
      return await _probe(
        uri,
        {'User-Agent': ?userAgent, ...headers},
        watch,
        depth: 0,
      ).timeout(timeout);
    } on TimeoutException {
      return const ProbeResult(HealthStatus.timeout);
    } on SocketException {
      return const ProbeResult(HealthStatus.unreachable);
    } on HandshakeException {
      return const ProbeResult(HealthStatus.unreachable);
    } on HttpException {
      return const ProbeResult(HealthStatus.unreachable);
    } on OSError {
      // Su Windows un collegamento rifiutato può arrivare così.
      return const ProbeResult(HealthStatus.unreachable);
    }
  }

  Future<ProbeResult> _probe(
    Uri uri,
    Map<String, String> headers,
    Stopwatch watch, {
    required int depth,
  }) async {
    final req = await _client.getUrl(uri);
    req.headers.set(
      HttpHeaders.userAgentHeader,
      userAgent ?? NetworkOptions.current.userAgent,
    );
    headers.forEach(req.headers.set);
    final res = await req.close();
    final code = res.statusCode;
    final head = await _sniff(res);
    final latency = watch.elapsed;
    final text = latin1.decode(head, allowInvalid: true).trimLeft();
    final block = CountryBlock.of(code, text);
    if (code == 401 || code == 403) {
      return ProbeResult(
        HealthStatus.denied,
        httpCode: code,
        latency: latency,
        countryBlock: block,
      );
    }
    if (code == 404 || code == 410) {
      return ProbeResult(
        HealthStatus.notFound,
        httpCode: code,
        latency: latency,
        countryBlock: block,
      );
    }
    if (code < 200 || code >= 300) {
      return ProbeResult(
        HealthStatus.serverError,
        httpCode: code,
        latency: latency,
        countryBlock: block,
      );
    }
    final type = res.headers.contentType?.mimeType.toLowerCase() ?? '';
    // Etichette HLS confrontate senza maiuscole: alcuni server le storpiano.
    bool tag(String l, String t) =>
        l.length >= t.length && l.substring(0, t.length).toUpperCase() == t;
    if (tag(text, '#EXTM3U')) {
      final lines = const LineSplitter().convert(text);
      if (lines.any((l) => tag(l, '#EXTINF'))) {
        return _alive(code, latency, hls: true);
      }
      final variant = lines.indexWhere((l) => tag(l, '#EXT-X-STREAM-INF'));
      if (variant >= 0 && depth == 0) {
        final next = lines
            .skip(variant + 1)
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && !l.startsWith('#'))
            .firstOrNull;
        if (next != null) {
          final r = await _probe(
            uri.resolve(next),
            headers,
            Stopwatch()..start(),
            depth: 1,
          );
          return r.status.isAlive ? _alive(code, latency, hls: true) : r;
        }
      }
      return ProbeResult(
        HealthStatus.emptyPlaylist,
        httpCode: code,
        latency: latency,
        hls: true,
      );
    }
    if (head.isEmpty) {
      return ProbeResult(HealthStatus.notStream, httpCode: code);
    }
    final lowerText = text.length > 200
        ? text.substring(0, 200).toLowerCase()
        : text.toLowerCase();
    if (type == 'text/html' ||
        lowerText.startsWith('<!doctype html') ||
        lowerText.startsWith('<html')) {
      return ProbeResult(HealthStatus.notStream, httpCode: code);
    }
    return _alive(code, latency);
  }

  ProbeResult _alive(int code, Duration latency, {bool hls = false}) =>
      ProbeResult(
        latency > slowAfter ? HealthStatus.slow : HealthStatus.ok,
        httpCode: code,
        latency: latency,
        hls: hls,
      );

  /// Legge l'inizio della risposta e chiude **sempre** la connessione (uno
  /// stream live non finisce mai, e i provider contano le connessioni).
  Future<List<int>> _sniff(HttpClientResponse res) async {
    final out = BytesBuilder(copy: false);
    final done = Completer<void>();
    final gotData = Completer<void>();
    done.future.ignore(); // un errore dopo la lettura non interessa
    final sub = res.listen(
      (chunk) {
        out.add(chunk);
        if (!gotData.isCompleted) gotData.complete();
        if (out.length >= sniffBytes && !done.isCompleted) done.complete();
      },
      onError: (Object e, StackTrace st) {
        if (!done.isCompleted) done.completeError(e, st);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    try {
      final deadline = Future<void>.delayed(timeout);
      await Future.any([done.future, gotData.future, deadline]);
      if (!gotData.isCompleted && !done.isCompleted) {
        throw TimeoutException('nessun dato', timeout);
      }
      // Un attimo in più per le playlist HLS che arrivano a pezzi.
      if (!done.isCompleted) {
        await Future.any([
          done.future,
          Future<void>.delayed(const Duration(milliseconds: 300)),
        ]);
      }
      return out.takeBytes();
    } finally {
      await sub.cancel();
    }
  }

  void close() {
    if (_ownsClient) _client.close(force: true);
  }
}

/// Ultimo esito salvato di una voce.
class HealthRecord {
  const HealthRecord(this.result, this.checkedAt, this.fails);

  final ProbeResult result;
  final DateTime checkedAt;

  /// Controlli falliti di fila (0 se l'ultimo è andato bene).
  final int fails;
}

/// Avanzamento di un controllo in corso.
class HealthProgress {
  const HealthProgress(this.done, this.total, this.key, this.result);

  final int done;
  final int total;
  final VariantKey key;
  final ProbeResult result;
}

/// Controlla una serie di voci **lentamente**: poche connessioni insieme
/// (molti provider ne permettono una sola) e una pausa tra le richieste.
/// Si avvia solo a mano e si può fermare in qualunque momento.
final class StreamHealthChecker {
  StreamHealthChecker({
    required this.probe,
    this.concurrency = 1,
    this.pause = const Duration(milliseconds: 500),
  }) : assert(concurrency >= 1);

  final Future<ProbeResult> Function(ChannelVariant v) probe;
  final int concurrency;
  final Duration pause;

  bool _cancelled = false;

  /// Ferma il controllo dopo le richieste già partite.
  void cancel() => _cancelled = true;

  bool get isCancelled => _cancelled;

  /// Controlla [variants] e manda un evento per ognuna. Le voci con lo
  /// stesso URL si controllano una volta sola.
  Stream<HealthProgress> run(List<ChannelVariant> variants) {
    final controller = StreamController<HealthProgress>();
    var next = 0, done = 0;
    final cache = <String, Future<ProbeResult>>{};

    Future<void> worker() async {
      while (!_cancelled && next < variants.length) {
        final v = variants[next++];
        final url = v.entry.streamUrl.trim();
        final shared = cache.containsKey(url);
        final result = await (cache[url] ??= probe(v));
        if (controller.isClosed) return;
        controller.add(HealthProgress(++done, variants.length, v.key, result));
        if (!shared && !_cancelled && next < variants.length) {
          await Future<void>.delayed(pause);
        }
      }
    }

    controller.onListen = () async {
      await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
      await controller.close();
    };
    controller.onCancel = cancel;
    return controller.stream;
  }
}
