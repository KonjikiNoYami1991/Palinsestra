// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'free_space.dart';
import 'recording_health.dart';

enum RecordingState { scheduled, recording, done, failed }

/// A recording: scheduled, under way or finished.
final class Recording {
  Recording({
    required this.id,
    required this.channelId,
    required this.channel,
    required this.title,
    required this.start,
    required this.stop,
    this.before = Duration.zero,
    this.after = Duration.zero,
    this.autoTitle = false,
    this.state = RecordingState.scheduled,
    this.file,
    this.directory,
    this.error,
    this.rule,
    this.subfolder,
    this.nameAs,
    RecordingHealth? health,
  }) : health = health ?? RecordingHealth();

  factory Recording.fromJson(Map<String, Object?> j) => Recording(
    id: j['id']! as String,
    channelId: j['channelId']! as String,
    channel: j['channel']! as String,
    title: j['title']! as String,
    start: DateTime.parse(j['start']! as String),
    stop: DateTime.parse(j['stop']! as String),
    before: Duration(seconds: j['before'] as int? ?? 0),
    after: Duration(seconds: j['after'] as int? ?? 0),
    autoTitle: j['autoTitle'] == true,
    state: RecordingState.values.byName(j['state']! as String),
    file: j['file'] as String?,
    directory: j['directory'] as String?,
    error: j['error'] as String?,
    rule: j['rule'] as String?,
    subfolder: j['subfolder'] as String?,
    nameAs: j['nameAs'] as String?,
    health: RecordingHealth.fromJson(j['health']),
  );

  final String id;
  final String channelId;
  final String channel;
  String title;

  /// Title to be taken from the guide (not chosen by hand): it is checked again
  /// at the start, because the guide may have arrived or changed.
  final bool autoTitle;

  /// Time of the programme, margins excluded.
  final DateTime start;
  DateTime stop;

  /// Margins: it records from [from] to [to].
  final Duration before;
  Duration after;
  DateTime get from => start.subtract(before);
  DateTime get to => stop.add(after);
  RecordingState state;

  /// It ends now, without a tail.
  void endNow() {
    stop = DateTime.now();
    after = Duration.zero;
  }

  /// Name of the file in the recordings folder (from the first byte).
  String? file;

  /// Folder of the file, if it is not the initial one
  /// ([Recorder.defaultDirectory]).
  String? directory;

  /// Last problem (even if the recording then went on).
  String? error;

  /// Automatic rule that created it (`null` = chosen by hand).
  final String? rule;

  /// Folder inside the recordings folder, chosen by the rule (`null` = none).
  final String? subfolder;

  /// File name template of the rule (`null` = the standard name), see
  /// [recordingBaseName].
  final String? nameAs;

  final RecordingHealth health;

  /// Paused by choice of whoever is recording: the connection stays open but
  /// nothing is written.
  bool paused = false;

  Map<String, Object?> toJson() => {
    'id': id,
    'channelId': channelId,
    'channel': channel,
    'title': title,
    'autoTitle': autoTitle,
    'start': start.toUtc().toIso8601String(),
    'stop': stop.toUtc().toIso8601String(),
    'before': before.inSeconds,
    'after': after.inSeconds,
    'state': state.name,
    'file': file,
    'directory': ?directory,
    'error': error,
    'rule': ?rule,
    'subfolder': ?subfolder,
    'nameAs': ?nameAs,
    if (health.bytes > 0) 'health': health.toJson(),
  };
}

/// Problem a new attempt does not solve.
final class _Fatal implements Exception {
  const _Fatal(this.message);
  final String message;
}

/// Passing problem: retry until the end time.
final class _Retry implements Exception {
  const _Retry(this.message);
  final String message;
}

/// Records channels to file, without re-encoding.
///
/// It opens the streams **from the server itself**, like a player: this way
/// whoever watches and whoever records share the same connection to the source,
/// and safe failover applies here too. If the stream drops it retries until the
/// end time, continuing the same file. The list is in a JSON file: after a
/// restart the recordings under way resume.
final class Recorder {
  Recorder({
    required this.defaultDirectory,
    required this.indexFile,
    required this.streamUrl,
    required this.log,
    this.titleFor,
    this.retryAfter = const Duration(seconds: 3),
    this.stall = const Duration(seconds: 30),
    this.minFree = defaultMinFree,
    this.before = Duration.zero,
    this.after = Duration.zero,
    this.checkEvery = const Duration(seconds: 5),
    this.free = freeSpace,
    this._offMessage,
    this.onChange,
    String? directory,
  }) : directory = directory ?? defaultDirectory;

  final String defaultDirectory;

  /// Folder of the next recordings: those already begun stay where they are.
  String directory;
  final String indexFile;

  /// Local address of a channel's stream, token included.
  final Uri Function(String channelId) streamUrl;
  final void Function(String message) log;

  /// Programme in the guide on a channel in an interval (`null` = there is
  /// none).
  final Future<String?> Function(String channelId, DateTime from, DateTime to)?
  titleFor;

  /// Title when the guide knows nothing.
  static String get untitled => tr('Recording', 'Registrazione');
  final Duration retryAfter;
  final Duration stall;

  /// Space to always leave free: below this threshold recording does not begin,
  /// and whoever is recording stops keeping the file.
  int minFree;
  static const defaultMinFree = 5 * 1000 * 1000 * 1000;

  /// Margins of the next recordings: those already in the list keep theirs. Two
  /// programmes in a row on the same channel overlap for a few minutes: they
  /// are two complete files, with a single connection to the source.
  Duration before;
  Duration after;

  /// How often to check times and space.
  final Duration checkEvery;
  final Future<int?> Function(String directory) free;

  /// List or state of a recording changed.
  final void Function()? onChange;

  /// What to write if the program was closed at the right time.
  final String? _offMessage;
  String get offMessage =>
      _offMessage ?? tr('The server was off', 'Il server era spento');

  static String get lowSpace =>
      tr('Not enough disk space', 'Spazio su disco insufficiente');
  static String get stoppedForSpace => tr(
    'Stopped before the end: the disk was almost full',
    'Fermata prima della fine: il disco era quasi pieno',
  );
  static String get unknownSpace => tr(
    'Free space unknown: to be safe nothing is recorded',
    'Spazio libero sconosciuto: per sicurezza non si registra',
  );

  /// Why recording is not possible now (`null` = it is). If the space cannot be
  /// read the answer is no: better than filling the disk.
  Future<String?> spaceProblem([String? folder]) async {
    final f = await free(folder ?? directory);
    if (f == null) return unknownSpace;
    return f < minFree ? lowSpace : null;
  }

  final _all = <String, Recording>{};
  final _running = <String, _Job>{};
  Timer? _timer;
  bool _closed = false;
  Future<void>? _checking;

  static const maxLength = Duration(hours: 24);

  /// Most recent first.
  List<Recording> get all =>
      _all.values.toList()..sort((a, b) => b.start.compareTo(a.start));

  Recording? operator [](String id) => _all[id];

  String _folderOf(Recording r) =>
      r.file == null ? directory : r.directory ?? defaultDirectory;

  File? fileOf(Recording r) =>
      r.file == null ? null : File('${_folderOf(r)}/${r.file}');

  int sizeOf(Recording r) {
    final f = fileOf(r);
    return f != null && f.existsSync() ? f.lengthSync() : 0;
  }

  void start() {
    try {
      Directory(directory).createSync(recursive: true);
    } on FileSystemException {
      // A disconnected USB disk or a NAS that is off: it is retried at every
      // recording.
    }
    final index = File(indexFile);
    if (index.existsSync()) {
      for (final j in jsonDecode(index.readAsStringSync()) as List) {
        final r = Recording.fromJson(j as Map<String, Object?>);
        _all[r.id] = r;
      }
    }
    unawaited(_tick());
    _timer = Timer.periodic(checkEvery, (_) => _tick());
  }

  /// Closing of the server: the recordings under way stay "under way", so they
  /// resume at restart.
  Future<void> close() async {
    _timer?.cancel();
    _closed = true;
    final jobs = _running.values.toList();
    for (final j in jobs) {
      j.end();
    }
    await Future.wait([for (final j in jobs) j.finished]);
  }

  Future<String?> _titleOf(String id, DateTime from, DateTime to) async {
    try {
      final t = (await titleFor?.call(id, from, to))?.trim();
      return t == null || t.isEmpty ? null : t;
    } on Object {
      return null; // without a title, but it records just the same
    }
  }

  /// Without [title] the guide's is used.
  Future<Recording> add({
    required String channelId,
    required String channel,
    required DateTime start,
    required DateTime stop,
    String? title,
    String? rule,
    Duration? before,
    Duration? after,
    String? subfolder,
    String? nameAs,
  }) async {
    final lead = before ?? this.before;
    final name = title ?? await _titleOf(channelId, start, stop) ?? untitled;
    final now = DateTime.now();
    final id = '${now.microsecondsSinceEpoch}';
    // It cannot begin in the past.
    final early = start.isAfter(now) ? start.difference(now) : Duration.zero;
    final r = _all[id] = Recording(
      id: id,
      channelId: channelId,
      channel: channel,
      title: name,
      autoTitle: title == null,
      start: start,
      stop: stop,
      before: early < lead ? early : lead,
      after: after ?? this.after,
      rule: rule,
      subfolder: subfolder,
      nameAs: nameAs,
    );
    _save();
    unawaited(_tick());
    return r;
  }

  /// Pause and resume of a recording under way, in the same file.
  void setPaused(Recording r, bool on) {
    if (!_running.containsKey(r.id) || r.paused == on) return;
    r.paused = on;
    if (on) r.health.pause();
    onChange?.call();
  }

  /// Stops a recording under way, keeping the file.
  Future<void> stop(Recording r) async {
    final job = _running[r.id];
    if (job == null) return;
    r.endNow();
    job.end();
    await job.finished;
  }

  /// Cancels or deletes, file included.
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
    onChange?.call();
  }

  /// One check at a time; whoever arrives during a round asks for another.
  Future<void> _tick() async {
    while (_checking != null) {
      await _checking;
    }
    final run = _checking = _check();
    try {
      await run;
    } finally {
      _checking = null;
    }
  }

  Future<void> _check() async {
    if (_closed) return;
    // Space problems of every folder needed now.
    final folders = {
      for (final r in _all.values)
        if (_running.containsKey(r.id) ||
            (r.state.index < RecordingState.done.index &&
                !r.from.isAfter(DateTime.now())))
          _folderOf(r),
    };
    if (folders.isEmpty) return;
    final problems = {for (final f in folders) f: await spaceProblem(f)};
    if (_closed) return;
    // A failed reading does not stop whoever is already recording: a truly full
    // disk gives a write error anyway.
    for (final job in _running.values.toList()) {
      if (problems[_folderOf(job.r)] != lowSpace) continue;
      job.r.error = stoppedForSpace;
      job.fatal = true;
      job.end();
    }
    for (final r in _all.values.toList()) {
      if (r.autoTitle &&
          r.file == null &&
          r.state == RecordingState.scheduled &&
          !r.from.isAfter(DateTime.now())) {
        r.title = await _titleOf(r.channelId, r.start, r.stop) ?? r.title;
      }
    }
    if (_closed) return;
    final now = DateTime.now();
    for (final r in _all.values.toList()) {
      final open =
          r.state == RecordingState.scheduled ||
          r.state == RecordingState.recording;
      if (!open || _running.containsKey(r.id) || r.from.isAfter(now)) {
        continue;
      }
      if (!r.to.isAfter(now)) {
        // The program was off.
        r.error ??= offMessage;
        _finish(r);
        continue;
      }
      // Folder changed at this very instant: more about it at the next round.
      if (!problems.containsKey(_folderOf(r))) continue;
      final problem = problems[_folderOf(r)];
      if (problem != null) {
        // It retries until the end time: space may be freed in the meantime.
        if (r.error != problem) {
          r.error = problem;
          log(
            tr(
              'Recording waiting: $problem',
              'Registrazione in attesa: $problem',
            ),
          );
          _save();
        }
        continue;
      }
      if (r.state == RecordingState.scheduled) r.error = null;
      r.state = RecordingState.recording;
      final job = _running[r.id] = _Job(this, r);
      log(
        tr(
          'Recording started: ${r.title}',
          'Registrazione iniziata: ${r.title}',
        ),
      );
      unawaited(
        job.run().whenComplete(() {
          _running.remove(r.id);
          // Half a second of margin: timers round off.
          final now = DateTime.now().add(const Duration(milliseconds: 500));
          if (job.fatal || !r.to.isAfter(now)) _finish(r);
          job.done();
        }),
      );
      _save();
    }
  }

  void _finish(Recording r) {
    r.state = sizeOf(r) > 0 ? RecordingState.done : RecordingState.failed;
    _save();
    log(
      tr(
        'Recording ${r.state.name}: ${r.title}',
        'Registrazione ${r.state.name}: ${r.title}',
      ),
    );
  }
}

/// Name of the recorded files, defined only here:
/// `AAAA.mm.GG-HH.mm.SS.mmm-canale-trasmissione`, with the local start time
/// and always three digits of milliseconds.
///
/// A rule can ask for another shape with [template]: `{date}`, `{time}`,
/// `{channel}` and `{title}` are replaced, anything else is kept. The result
/// is always a name Windows accepts.
String recordingBaseName(
  DateTime start,
  String channel,
  String title, {
  String? template,
}) {
  String pad(int n, [int width = 2]) => n.toString().padLeft(width, '0');
  final t = start.toLocal();
  final date = '${pad(t.year, 4)}.${pad(t.month)}.${pad(t.day)}';
  final time =
      '${pad(t.hour)}.${pad(t.minute)}.${pad(t.second)}'
      '.${pad(t.millisecond, 3)}';
  final where = safeFileName(channel, maxBytes: 40);
  final what = safeFileName(title, maxBytes: 68, fallback: Recorder.untitled);
  // At most 143 bytes in all: the limit of the encrypted folders of some NAS
  // (elsewhere it is 255).
  if (template == null) return '$date-$time-$where-$what';
  final name = template.replaceAllMapped(
    RegExp(r'\{(date|time|channel|title)\}'),
    (m) => switch (m[1]) {
      'date' => date,
      'time' => time,
      'channel' => where,
      _ => what,
    },
  );
  return safeFileName(
    name,
    maxBytes: 143,
    fallback: '$date-$time-$where-$what',
  );
}

/// Folder of a rule, inside the recordings folder: every part becomes a name
/// Windows accepts, and it can never climb out with `..`. `null` = none.
String? recordingSubfolder(String? raw) {
  final parts = [
    for (final p in (raw ?? '').split(RegExp(r'[/\\]+')))
      if (p.trim().isNotEmpty && p.trim() != '.' && p.trim() != '..')
        safeFileName(p, maxBytes: 60, fallback: ''),
  ].where((p) => p.isNotEmpty).take(4);
  return parts.isEmpty ? null : parts.join(Platform.pathSeparator);
}

/// A recording under way.
final class _Job {
  _Job(this.owner, this.r) {
    _timer = Timer(r.to.difference(DateTime.now()), end);
  }

  final Recorder owner;
  final Recording r;
  late final Timer _timer;
  final _end = Completer<void>();
  final _finished = Completer<void>();
  final _client = NetworkOptions.client();
  RandomAccessFile? _out;

  /// Last HLS segment written, between one attempt and the next too.
  int? _lastSegment;
  String? _map;
  bool fatal = false;

  /// Only for continuous streams: each HLS segment may number from scratch.
  final _continuity = TsContinuity();

  /// The next data arrives after an interruption.
  bool _broken = false;
  bool _steady = false;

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
        if (_end.isCompleted) break;
        r.error = e.message;
        fatal = true;
        break;
      } on FileSystemException {
        r.error = tr(
          'Disk full or folder not writable',
          'Disco pieno o cartella non scrivibile',
        );
        fatal = true;
        break;
      } on Object catch (e) {
        if (_end.isCompleted) break;
        r.error = e is _Retry
            ? e.message
            : tr('Stream interrupted', 'Stream interrotto');
      }
      _broken = true;
      await Future.any([Future<void>.delayed(owner.retryAfter), _end.future]);
    }
    end();
    await _out?.close();
    r.paused = false;
  }

  Future<void> _write(List<int> bytes, String extension) async {
    if (r.paused) return;
    if (_out == null) {
      // Created right away: two recordings that start together cannot take the
      // same name.
      if (r.file == null) {
        final folder = r.subfolder == null
            ? owner.directory
            : '${owner.directory}${Platform.pathSeparator}${r.subfolder}';
        r
          ..file = createFreeFile(
            folder,
            recordingBaseName(r.start, r.channel, r.title, template: r.nameAs),
            extension,
          ).uri.pathSegments.last
          ..directory = folder == owner.defaultDirectory ? null : folder;
      }
      _out = await owner.fileOf(r)!.open(mode: FileMode.writeOnlyAppend);
      owner._save();
    }
    await _out!.writeFrom(bytes);
    r.health.received(
      bytes.length,
      DateTime.now(),
      broken: _broken,
      steady: _steady,
    );
    _broken = false;
  }

  Future<HttpClientResponse> _get(Uri url) async {
    final req = await _client.getUrl(url).timeout(owner.stall);
    final res = await req.close().timeout(owner.stall);
    if (res.statusCode == HttpStatus.ok) return res;
    final body = await utf8.decodeStream(res).timeout(owner.stall);
    var message = tr('Stream not available', 'Stream non disponibile');
    try {
      message = (jsonDecode(body) as Map)['message'] as String? ?? message;
    } on Object {
      // It is not a JSON error from the server.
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
      throw _Fatal(
        tr(
          'Films and files are not recorded: they are already complete',
          'Film e file non si registrano: sono già completi',
        ),
      );
    }
    _continuity.reset();
    _steady = true;
    await for (final chunk in res.timeout(owner.stall)) {
      if (_end.isCompleted) return;
      await _write(chunk, 'ts');
      if (!r.paused) r.health.errors += _continuity.scan(chunk);
    }
  }

  Future<void> _hls(Uri url, String text) async {
    _steady = false;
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
      // Numbering restarted from scratch (failover or restart of the source).
      final restarted = last != null && p.first + p.segments.length <= last;
      final from = last == null || restarted
          ? (p.ended ? 0 : max(0, p.segments.length - 3))
          : max(0, last + 1 - p.first);
      // The source's window has moved on: those segments no longer exist. After
      // an interruption the clock already measures the gap.
      if (last != null && !restarted && !_broken && p.first > last + 1) {
        _missing((p.first - last - 1) * p.target);
      }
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
          r.error = tr(
            'A few seconds are missing: a segment did not arrive',
            'Manca qualche secondo: un segmento non è arrivato',
          );
          _missing(p.target);
        }
        _lastSegment = p.first + i;
      }
      if (p.ended) {
        r.endNow();
        return end();
      }
      final wait = Duration(milliseconds: max(500, p.target * 500));
      await Future.any([Future<void>.delayed(wait), _end.future]);
      if (_end.isCompleted) return;
      playlist = await _text(at);
    }
  }

  void _missing(int seconds) {
    if (!r.paused) r.health.hole(DateTime.now(), Duration(seconds: seconds));
  }

  static _Fatal get _noAudio => _Fatal(
    tr(
      'Separate audio and video: this channel cannot be recorded yet',
      'Audio e video separati: questo canale non si può ancora registrare',
    ),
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

/// Variant with the most bandwidth of a main HLS playlist, among those with the
/// audio inside the video. `null` if there are none.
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

/// What is needed of an HLS playlist of segments.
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
        unsupported = tr(
          'Encrypted stream: it cannot be recorded',
          'Stream cifrato: non si può registrare',
        );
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

  static String get _ranges => tr(
    'HLS format with byte ranges not supported',
    'Formato HLS a intervalli di byte non supportato',
  );

  /// Number of the first segment.
  final int first;

  /// Maximum duration of a segment, in seconds.
  final int target;
  final List<({String uri, String? map})> segments;
  final bool ended;

  /// Why it cannot be recorded (`null` = it can).
  final String? unsupported;
}
