// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'model.dart';

/// Result of checking a stream.
enum HealthStatus {
  /// It answers and sends data (or an HLS playlist with segments).
  ok,

  /// It answers, but the first byte arrives after [StreamProbe.slowAfter].
  slow,

  /// 401/403: expired credentials, subscription ended or access denied.
  denied,

  /// 404/410: the channel is no longer at that address.
  notFound,

  /// Server error (5xx) or another unexpected HTTP code.
  serverError,

  /// No answer within the maximum time.
  timeout,

  /// Unreachable host (DNS, connection refused, TLS).
  unreachable,

  /// It answers with a web page or something else that is not a stream.
  notStream,

  /// HLS playlist without segments (channel off or paused).
  emptyPlaylist,

  /// Protocol the check cannot verify (rtmp, udp, rtsp…).
  unchecked,

  /// `plugin://` link (it takes the WorldLiveTV resolver).
  needsResolver;

  /// The stream works.
  bool get isAlive => this == ok || this == slow;

  /// Certain sign of a problem (not "cannot be verified").
  bool get isProblem => !isAlive && this != unchecked && this != needsResolver;
}

/// How much an answer looks like a block by country. There is no sure way to
/// know if the source does not say so.
enum CountryBlock {
  no,

  /// Refusal without explanations (403): it may be the country, but also an
  /// expired link or a subscription.
  maybe,

  /// The source says so (code 451 or a text that mentions it).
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

/// Result of checking a stream. It never contains the URL (it may have
/// credentials): only outcome, timings and HTTP code.
class ProbeResult {
  const ProbeResult(
    this.status, {
    this.latency,
    this.httpCode,
    this.hls = false,
    this.countryBlock = CountryBlock.no,
  });

  final HealthStatus status;

  /// Does the source refuse whoever connects from this country? Not saved.
  final CountryBlock countryBlock;

  /// Time to the first byte.
  final Duration? latency;
  final int? httpCode;

  /// It was an HLS playlist.
  final bool hls;

  @override
  String toString() => 'ProbeResult(${status.name}, $httpCode, $latency)';
}

/// Checks whether a stream answers, **gently**: one `GET` request, only the
/// beginning of the response is read and then it closes. For HLS at most one
/// variant playlist is followed, without downloading segments.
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

  /// Maximum bytes read to recognise the content.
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
      // On Windows a refused connection can arrive like this.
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
    // HLS tags compared case-insensitively: some servers garble them.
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

  /// Reads the beginning of the response and **always** closes the connection
  /// (a live stream never ends, and providers count connections).
  Future<List<int>> _sniff(HttpClientResponse res) async {
    final out = BytesBuilder(copy: false);
    final done = Completer<void>();
    final gotData = Completer<void>();
    done.future.ignore(); // an error after reading is of no interest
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
        throw TimeoutException(tr('no data', 'nessun dato'), timeout);
      }
      // A moment more for HLS playlists that arrive in pieces.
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

/// Last saved result of an entry.
class HealthRecord {
  const HealthRecord(this.result, this.checkedAt, this.fails);

  final ProbeResult result;
  final DateTime checkedAt;

  /// Consecutive failed checks (0 if the last one went well).
  final int fails;
}

/// Progress of a check under way.
class HealthProgress {
  const HealthProgress(this.done, this.total, this.key, this.result);

  final int done;
  final int total;
  final VariantKey key;
  final ProbeResult result;
}

/// Checks a series of entries **slowly**: few simultaneous connections (many
/// providers allow only one) and a pause between requests. It only starts by
/// hand and can be stopped at any time.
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

  /// Stops the check after the requests already sent.
  void cancel() => _cancelled = true;

  bool get isCancelled => _cancelled;

  /// Checks [variants] and sends an event for each. Entries with the same URL
  /// are checked only once.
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
