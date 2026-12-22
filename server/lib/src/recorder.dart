// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

enum RecordingState { scheduled, recording, done, failed }

/// Una registrazione, in programma, in corso o finita.
final class Recording {
  Recording({
    required this.id,
    required this.channelId,
    required this.channel,
    required this.title,
    required this.start,
    required this.stop,
    this.state = RecordingState.scheduled,
    this.file,
    this.error,
  });

  factory Recording.fromJson(Map<String, Object?> j) => Recording(
    id: j['id']! as String,
    channelId: j['channelId']! as String,
    channel: j['channel']! as String,
    title: j['title']! as String,
    start: DateTime.parse(j['start']! as String),
    stop: DateTime.parse(j['stop']! as String),
    state: RecordingState.values.byName(j['state']! as String),
    file: j['file'] as String?,
    error: j['error'] as String?,
  );

  final String id;
  final String channelId;
  final String channel;
  final String title;
  final DateTime start;
  DateTime stop;
  RecordingState state;

  /// Nome del file nella cartella delle registrazioni (dal primo byte).
  String? file;

  /// Ultimo problema (anche se poi la registrazione è andata avanti).
  String? error;

  Map<String, Object?> toJson() => {
    'id': id,
    'channelId': channelId,
    'channel': channel,
    'title': title,
    'start': start.toUtc().toIso8601String(),
    'stop': stop.toUtc().toIso8601String(),
    'state': state.name,
    'file': file,
    'error': error,
  };
}

/// Problema che un nuovo tentativo non risolve.
final class _Fatal implements Exception {
  const _Fatal(this.message);
  final String message;
}

/// Problema passeggero: si riprova fino all'ora di fine.
final class _Retry implements Exception {
  const _Retry(this.message);
  final String message;
}

/// Registra i canali su file, senza ricodifica.
///
/// Apre gli stream **dal server stesso**, come un player: così chi guarda e
/// chi registra condividono la stessa connessione verso la sorgente, e il
/// failover sicuro vale anche qui. Se il flusso cade si riprova fino all'ora
/// di fine, continuando lo stesso file. L'elenco è in un file JSON: dopo un
/// riavvio le registrazioni in corso riprendono.
final class Recorder {
  Recorder({
    required this.directory,
    required this.indexFile,
    required this.streamUrl,
    required this.log,
    this.retryAfter = const Duration(seconds: 3),
    this.stall = const Duration(seconds: 30),
  });

  final String directory;
  final String indexFile;

  /// Indirizzo locale dello stream di un canale, token compreso.
  final Uri Function(String channelId) streamUrl;
  final void Function(String message) log;
  final Duration retryAfter;
  final Duration stall;

  final _all = <String, Recording>{};
  final _running = <String, _Job>{};
  Timer? _timer;

  static const maxLength = Duration(hours: 24);

  /// Dalla più recente.
  List<Recording> get all =>
      _all.values.toList()..sort((a, b) => b.start.compareTo(a.start));

  Recording? operator [](String id) => _all[id];

  File? fileOf(Recording r) =>
      r.file == null ? null : File('$directory/${r.file}');

  int sizeOf(Recording r) {
    final f = fileOf(r);
    return f != null && f.existsSync() ? f.lengthSync() : 0;
  }

  void start() {
    Directory(directory).createSync(recursive: true);
    final index = File(indexFile);
    if (index.existsSync()) {
      for (final j in jsonDecode(index.readAsStringSync()) as List) {
        final r = Recording.fromJson(j as Map<String, Object?>);
        _all[r.id] = r;
      }
    }
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  /// Chiusura del server: le registrazioni in corso restano "in corso", così
  /// al riavvio riprendono.
  Future<void> close() async {
    _timer?.cancel();
    final jobs = _running.values.toList();
    for (final j in jobs) {
      j.end();
    }
    await Future.wait([for (final j in jobs) j.finished]);
  }

  Recording add({
    required String channelId,
    required String channel,
    required String title,
    required DateTime start,
    required DateTime stop,
  }) {
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    final r = _all[id] = Recording(
      id: id,
      channelId: channelId,
      channel: channel,
      title: title,
      start: start,
      stop: stop,
    );
    _save();
    _tick();
    return r;
  }

  /// Ferma una registrazione in corso, tenendo il file.
  Future<void> stop(Recording r) async {
    final job = _running[r.id];
    if (job == null) return;
    r.stop = DateTime.now();
    job.end();
    await job.finished;
  }

  /// Annulla o elimina, file compreso.
  Future<void> remove(Recording r) async {
    await stop(r);
    final f = fileOf(r);
    if (f != null && f.existsSync()) f.deleteSync();
    _all.remove(r.id);
    _save();
  }

  void _save() {
    final tmp = File('$indexFile.tmp')
      ..writeAsStringSync(
        jsonEncode([for (final r in _all.values) r.toJson()]),
        flush: true,
      );
    tmp.renameSync(indexFile);
  }

  void _tick() {
    final now = DateTime.now();
    for (final r in _all.values.toList()) {
      final open =
          r.state == RecordingState.scheduled ||
          r.state == RecordingState.recording;
      if (!open || _running.containsKey(r.id) || r.start.isAfter(now)) {
        continue;
      }
      if (!r.stop.isAfter(now)) {
        // Il server era spento.
        r.error ??= 'Il server era spento';
        _finish(r);
        continue;
      }
      r.state = RecordingState.recording;
      final job = _running[r.id] = _Job(this, r);
      log('Registrazione iniziata: ${r.title}');
      unawaited(
        job.run().whenComplete(() {
          _running.remove(r.id);
          // Mezzo secondo di margine: i timer arrotondano.
          final now = DateTime.now().add(const Duration(milliseconds: 500));
          if (job.fatal || !r.stop.isAfter(now)) _finish(r);
          job.done();
        }),
      );
      _save();
    }
  }

  void _finish(Recording r) {
    r.state = sizeOf(r) > 0 ? RecordingState.done : RecordingState.failed;
    _save();
    log('Registrazione ${r.state.name}: ${r.title}');
  }

  /// Nome valido ovunque, Windows compreso, e mai già usato.
  String newName(Recording r, String extension) {
    String two(int n) => n.toString().padLeft(2, '0');
    final t = r.start.toLocal();
    final base =
        '${safeFileName('${r.title} - ${r.channel}')} - '
        '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}.${two(t.minute)}';
    var name = '$base.$extension';
    for (var i = 2; File('$directory/$name').existsSync(); i++) {
      name = '$base ($i).$extension';
    }
    return name;
  }
}

/// [text] senza i caratteri vietati nei nomi dei file e non troppo lungo.
String safeFileName(String text) {
  final clean = text
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final short = String.fromCharCodes(clean.runes.take(60)).trim();
  return short.isEmpty ? 'Registrazione' : short;
}

/// Una registrazione in corso.
final class _Job {
  _Job(this.owner, this.r) {
    _timer = Timer(r.stop.difference(DateTime.now()), end);
  }

  final Recorder owner;
  final Recording r;
  late final Timer _timer;
  final _end = Completer<void>();
  final _finished = Completer<void>();
  final _client = HttpClient();
  RandomAccessFile? _out;

  /// Ultimo segmento HLS scritto, anche tra un tentativo e l'altro.
  int? _lastSegment;
  String? _map;
  bool fatal = false;

  Future<void> get finished => _finished.future;
  void done() => _finished.complete();

  void end() {
    if (_end.isCompleted) return;
    _end.complete();
    _timer.cancel();
    _client.close(force: true);
  }

  Future<void> run() async {
    while (!_end.isCompleted) {
      try {
        await _capture(owner.streamUrl(r.channelId));
      } on _Fatal catch (e) {
        r.error = e.message;
        fatal = true;
        break;
      } on FileSystemException {
        r.error = 'Disco pieno o cartella non scrivibile';
        fatal = true;
        break;
      } on Object catch (e) {
        if (_end.isCompleted) break;
        r.error = e is _Retry ? e.message : 'Stream interrotto';
      }
      await Future.any([Future<void>.delayed(owner.retryAfter), _end.future]);
    }
    end();
    await _out?.close();
  }

  Future<void> _write(List<int> bytes, String extension) async {
    if (_out == null) {
      final name = r.file ??= owner.newName(r, extension);
      _out = await File('${owner.directory}/$name')
          .open(mode: FileMode.writeOnlyAppend);
      owner._save();
    }
    await _out!.writeFrom(bytes);
  }

  Future<HttpClientResponse> _get(Uri url) async {
    final req = await _client.getUrl(url).timeout(owner.stall);
    final res = await req.close().timeout(owner.stall);
    if (res.statusCode == HttpStatus.ok) return res;
    final body = await utf8.decodeStream(res).timeout(owner.stall);
    var message = 'Stream non disponibile';
    try {
      message = (jsonDecode(body) as Map)['message'] as String? ?? message;
    } on Object {
      // Non è un errore del server in JSON.
    }
    throw _Retry(message);
  }

  Future<void> _capture(Uri url) async {
    final res = await _get(url);
    final type = res.headers.contentType?.mimeType ?? '';
    if (type.contains('mpegurl')) {
      return _hls(url, await utf8.decodeStream(res).timeout(owner.stall));
    }
    if (res.contentLength >= 0) {
      throw const _Fatal('Film e file non si registrano: sono già completi');
    }
    await for (final chunk in res.timeout(owner.stall)) {
      if (_end.isCompleted) return;
      await _write(chunk, 'ts');
    }
  }

  Future<void> _hls(Uri url, String text) async {
    var at = url;
    var playlist = text;
    if (text.contains('#EXT-X-STREAM-INF')) {
      at = url.resolve(bestVariant(text) ?? (throw _noAudio));
      playlist = await _text(at);
    }
    while (!_end.isCompleted) {
      final p = MediaPlaylist.parse(playlist);
      if (p.unsupported case final why?) throw _Fatal(why);
      final last = _lastSegment;
      // Numerazione ripartita da capo (failover o riavvio della sorgente).
      final restarted = last != null && p.first + p.segments.length <= last;
      final from = last == null || restarted
          ? (p.ended ? 0 : max(0, p.segments.length - 3))
          : max(0, last + 1 - p.first);
      for (var i = from; i < p.segments.length; i++) {
        if (_end.isCompleted) return;
        final s = p.segments[i];
        if (s.map case final map? when map != _map) {
          await _write(await _bytes(at.resolve(map)), 'mp4');
          _map = map;
        }
        try {
          await _write(
            await _bytes(at.resolve(s.uri)),
            _map == null ? 'ts' : 'mp4',
          );
        } on FileSystemException {
          rethrow;
        } on Object {
          if (_end.isCompleted) return;
          r.error = 'Manca qualche secondo: un segmento non è arrivato';
        }
        _lastSegment = p.first + i;
      }
      if (p.ended) {
        r.stop = DateTime.now();
        return end();
      }
      final wait = Duration(milliseconds: max(500, p.target * 500));
      await Future.any([Future<void>.delayed(wait), _end.future]);
      if (_end.isCompleted) return;
      playlist = await _text(at);
    }
  }

  static const _noAudio = _Fatal(
    'Audio e video separati: questo canale non si può ancora registrare',
  );

  Future<String> _text(Uri u) async =>
      utf8.decode(await _bytes(u), allowMalformed: true);

  Future<List<int>> _bytes(Uri u) async {
    final out = BytesBuilder(copy: false);
    await for (final c in (await _get(u)).timeout(owner.stall)) {
      out.add(c);
    }
    return out.takeBytes();
  }
}

/// Variante con più banda di una playlist HLS principale, tra quelle con
/// l'audio dentro il video. `null` se non ce ne sono.
String? bestVariant(String master) {
  final lines = const LineSplitter().convert(master);
  final separate = {
    for (final l in lines)
      if (l.startsWith('#EXT-X-MEDIA:') &&
          l.contains('TYPE=AUDIO') &&
          l.contains('URI='))
        ?RegExp('GROUP-ID="([^"]*)"').firstMatch(l)?[1],
  };
  String? best;
  var bandwidth = -1;
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
    final audio = RegExp('AUDIO="([^"]*)"').firstMatch(lines[i])?[1];
    if (separate.contains(audio)) continue;
    final uri = lines
        .skip(i + 1)
        .where((l) => l.trim().isNotEmpty && !l.startsWith('#'))
        .firstOrNull;
    final b =
        int.tryParse(
          RegExp(r'[:,]BANDWIDTH=(\d+)').firstMatch(lines[i])?[1] ?? '',
        ) ??
        0;
    if (uri != null && b > bandwidth) {
      best = uri.trim();
      bandwidth = b;
    }
  }
  return best;
}

/// Ciò che serve di una playlist HLS di segmenti.
final class MediaPlaylist {
  const MediaPlaylist(
    this.first,
    this.target,
    this.segments, {
    required this.ended,
    this.unsupported,
  });

  factory MediaPlaylist.parse(String text) {
    var first = 0, target = 6;
    var ended = false;
    String? map, unsupported;
    final segments = <({String uri, String? map})>[];
    for (final raw in const LineSplitter().convert(text)) {
      final l = raw.trim();
      if (l.isEmpty) continue;
      if (!l.startsWith('#')) {
        segments.add((uri: l, map: map));
        continue;
      }
      final value = l.substring(l.indexOf(':') + 1);
      if (l.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        first = int.tryParse(value) ?? 0;
      } else if (l.startsWith('#EXT-X-TARGETDURATION:')) {
        target = int.tryParse(value) ?? target;
      } else if (l.startsWith('#EXT-X-ENDLIST')) {
        ended = true;
      } else if (l.startsWith('#EXT-X-MAP:')) {
        map = RegExp('URI="([^"]*)"').firstMatch(l)?[1];
        if (l.contains('BYTERANGE=')) unsupported = _ranges;
      } else if (l.startsWith('#EXT-X-BYTERANGE:')) {
        unsupported = _ranges;
      } else if (l.startsWith('#EXT-X-KEY:') && !l.contains('METHOD=NONE')) {
        unsupported = 'Stream cifrato: non si può registrare';
      }
    }
    return MediaPlaylist(
      first,
      target,
      segments,
      ended: ended,
      unsupported: unsupported,
    );
  }

  static const _ranges = 'Formato HLS a intervalli di byte non supportato';

  /// Numero del primo segmento.
  final int first;

  /// Durata massima di un segmento, in secondi.
  final int target;
  final List<({String uri, String? map})> segments;
  final bool ended;

  /// Perché non si può registrare (`null` = si può).
  final String? unsupported;
}
