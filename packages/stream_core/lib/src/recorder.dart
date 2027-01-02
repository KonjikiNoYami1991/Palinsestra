// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'dash_reader.dart';
import 'aes_cbc.dart';
import 'free_space.dart';
import 'mp4_merger.dart';
import 'outputs.dart';
import 'recording_health.dart';
import 'track_merger.dart';
import 'ts_merger.dart';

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
    this.doubt,
    this.checked,
    this.position,
    this.owner,
    this.via,
    this.playlist,
    this.size,
    this.paused = false,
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
    doubt: j['doubt'] as String?,
    checked: DateTime.tryParse(j['checked'] as String? ?? ''),
    position: j['position'] as Map<String, Object?>?,
    owner: j['owner'] as String?,
    via: j['via'] as String?,
    playlist: j['playlist'] as String?,
    size: j['size'] as int?,
    paused: j['paused'] == true,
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

  /// Counts a stretch without data at the start or at the end of the programme
  /// (the margins are there to be used up): a channel always takes some seconds
  /// to open.
  void missing({required DateTime from, required DateTime to}) {
    final length = to.difference(from);
    final usual = stop.difference(start) * 0.02;
    const least = Duration(seconds: 5), most = Duration(seconds: 20);
    if (length > (usual < least ? least : (usual > most ? most : usual))) {
      health.hole(from, length);
    }
  }

  /// Name of the file in the recordings folder (from the first byte).
  String? file;

  /// Folder of the file, if it is not the initial one
  /// ([Recorder.defaultDirectory]).
  String? directory;

  /// Last problem (even if the recording then went on).
  String? error;

  /// Why, going by the last look at the channel, this scheduled recording would
  /// not succeed (`null` = no known reason).
  String? doubt;

  /// When the channel was last looked at, before the time of the recording.
  DateTime? checked;

  /// Where a recording under way has got to in the stream, to lose nothing that
  /// the source still has after a restart (see [TrackMerger.position]).
  Map<String, Object?>? position;

  /// User of the server it is made for (`null` = who sees everything): only
  /// the channels they see are used.
  final String? owner;

  /// Channel it is really recorded from, if it is not [channelId]: the same one
  /// in another playlist, because there it is not protected. [playlist] is its
  /// name.
  String? via;
  String? playlist;

  /// What to tell the user: the problem met, or the one expected.
  String? get notice => error ?? doubt;

  /// Automatic rule that created it (`null` = chosen by hand).
  final String? rule;

  /// Folder inside the recordings folder, chosen by the rule (`null` = none).
  final String? subfolder;

  /// File name template of the rule (`null` = the standard name), see
  /// [recordingBaseName].
  final String? nameAs;

  RecordingHealth health;

  /// Bytes of the file (`null` = not known yet). Kept here because the folder may
  /// be on a NAS that is off: whoever shows the list must not wait for it.
  int? size;

  /// Paused by choice of whoever is recording: the connection stays open but
  /// nothing is written.
  bool paused;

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
    'doubt': ?doubt,
    'checked': ?checked?.toUtc().toIso8601String(),
    if (state == RecordingState.recording) 'position': ?position,
    'owner': ?owner,
    'via': ?via,
    'playlist': ?playlist,
    'size': ?size,
    if (paused) 'paused': true,
    if (health.bytes > 0) 'health': health.toJson(),
  };
}

/// A channel to record from, with the name of its playlist.
typedef RecordingVersion = ({String id, String playlist});

/// Outcome of a look at a channel before recording it. [problem] is in words
/// for the user (`null` = nothing against it); [lasting]: it would be the same
/// at the time of the recording.
typedef RecordingCheck = ({String? problem, bool lasting});

/// Problem a new attempt does not solve.
final class _Fatal implements Exception {
  const _Fatal(this.message);
  final String message;
}

/// Passing problem: retry until the end time.
class _Retry implements Exception {
  const _Retry(this.message);
  final String message;
}

/// The playlist says it is over, but the channel was live: the encoder is
/// starting again, or the event has ended.
final class _ClosedBySource extends _Retry {
  _ClosedBySource() : super(Recorder.closedBySource);
}

/// The key of an encrypted stream does not arrive: no segment can be read.
final class _NoKey extends _Retry {
  const _NoKey(super.message);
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
    this.versions,
    required this.log,
    this.titleFor,
    this.retryAfter = const Duration(seconds: 3),
    this.stall = const Duration(seconds: 30),
    this.minFree = defaultMinFree,
    this.before = Duration.zero,
    this.after = Duration.zero,
    this.checkEvery = const Duration(seconds: 5),
    this.closedFor = const Duration(minutes: 5),
    this.free = freeSpace,
    this._offMessage,
    this.onChange,
    this.mayCheck,
    this.ready,
    this.checkAhead = const Duration(minutes: 10),
    String? directory,
  }) : directory = directory ?? defaultDirectory;

  final String defaultDirectory;

  /// Folder of the next recordings: those already begun stay where they are.
  String directory;
  final String indexFile;

  /// Local address of a channel's stream, token included.
  final Uri Function(String channelId) streamUrl;

  /// Where a channel can be recorded from, best first, for [Recording.owner]
  /// (see [ChannelIndex.forRecording]). `null` or empty = only from itself.
  final List<RecordingVersion> Function(String channelId, String? owner)?
  versions;

  List<RecordingVersion> _versionsOf(String channelId, String? owner) {
    final all = versions?.call(channelId, owner) ?? const [];
    return all.isEmpty ? [(id: channelId, playlist: '')] : all;
  }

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

  /// How long a live channel must go on saying it is over to be believed: an
  /// encoder that starts again says it too, and is back after a moment.
  final Duration closedFor;
  static String get closedBySource =>
      tr('The source closed the stream', 'La sorgente ha chiuso lo stream');

  /// How often to check times and space.
  final Duration checkEvery;
  final Future<int?> Function(String directory) free;

  /// List or state of a recording changed.
  final void Function()? onChange;

  /// True if [check] can open the channel now without disturbing anyone: many
  /// subscriptions give a single connection. `null` = nothing is opened before
  /// its time.
  final bool Function(String channelId)? mayCheck;

  /// True when the channels are known: before that no recording begins, and the
  /// wait is not an error. `null` = always.
  final bool Function()? ready;

  /// How long before the start the channel is looked at again.
  final Duration checkAhead;

  /// Nearer than this to the start the recording itself will tell.
  static const checkMargin = Duration(seconds: 30);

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

  /// The same without the cost of sorting, for whoever looks at them for every
  /// programme of a guide.
  Iterable<Recording> get unsorted => _all.values;

  Recording? operator [](String id) => _all[id];

  /// Folder of the file of [r].
  String folderOf(Recording r) =>
      r.file == null ? directory : r.directory ?? defaultDirectory;

  File? fileOf(Recording r) =>
      r.file == null ? null : File('${folderOf(r)}/${r.file}');

  int sizeOf(Recording r) => r.size ?? 0;

  /// Looks at the file for its size; the one already known if the disk does not
  /// answer.
  Future<int> _measure(Recording r) async {
    final f = fileOf(r);
    if (f == null) return 0;
    try {
      r.size = await onDisk(
        folderOf(r),
        () async => await f.exists() ? await f.length() : 0,
      );
    } on FileSystemException {
      // The known one stays.
    }
    return sizeOf(r);
  }

  /// Files may have been deleted or moved by hand while the program was off.
  Future<void> _measureAll() async {
    for (final r in _all.values.toList()) {
      if (_closed) return;
      if (r.state != RecordingState.recording && r.file != null) {
        await _measure(r);
      }
    }
    onChange?.call();
  }

  /// When [start] was called: of what came before nothing is known.
  DateTime? startedAt;

  void start() {
    startedAt = DateTime.now();
    final index = File(indexFile);
    if (index.existsSync()) {
      try {
        for (final j in jsonDecode(index.readAsStringSync()) as List) {
          final r = Recording.fromJson(j as Map<String, Object?>);
          _all[r.id] = r;
        }
        _readRunning();
      } on FileSystemException {
        rethrow;
      } on Object {
        // A damaged list (power cut) must not keep the server or the app off:
        // the recorded files are still in their folder.
        index.copySync('$indexFile.rotto');
        log(
          tr(
            'Unreadable list of recordings set aside: $indexFile.rotto',
            'Elenco delle registrazioni illeggibile messo da parte: '
                '$indexFile.rotto',
          ),
        );
      }
    }
    unawaited(_begin());
    _timer = Timer.periodic(checkEvery, (_) => _tick());
  }

  Future<void> _begin() async {
    final folder = directory;
    try {
      await onDisk(folder, () => Directory(folder).create(recursive: true));
    } on FileSystemException {
      // A disconnected USB disk or a NAS that is off: it is retried at every
      // recording.
    }
    unawaited(_measureAll());
    await _tick();
  }

  /// Closing of the server: the recordings under way stay "under way", so they
  /// resume at restart.
  Future<void> close() async {
    _timer?.cancel();
    _closed = true;
    for (final c in _checks.toList()) {
      c.close();
    }
    final jobs = _running.values.toList();
    for (final j in jobs) {
      j.end();
    }
    // A disk that does not answer must not keep the program from closing.
    await Future.wait([for (final j in jobs) j.finished])
        .timeout(const Duration(seconds: 20), onTimeout: () => const []);
    if (_all.isNotEmpty) _store(flush: true);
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
    String? owner,
    RecordingCheck? check,
  }) async {
    final lead = before ?? this.before;
    final name = title ?? await _titleOf(channelId, start, stop) ?? untitled;
    final now = DateTime.now();
    var at = now.microsecondsSinceEpoch;
    while (_all.containsKey('$at')) {
      at++;
    }
    final id = '$at';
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
      owner: owner,
    );
    if (check != null) _learn(r, check);
    _save();
    if (_held == 0) unawaited(_tick());
    return r;
  }

  int _held = 0;
  bool _waiting = false;

  /// Many changes in a row, such as a rule that finds thousands of programmes:
  /// the list is written only at the end (and at every check meanwhile), not once
  /// for each.
  Future<T> together<T>(Future<T> Function() changes) async {
    _held++;
    try {
      return await changes();
    } finally {
      if (--_held == 0 && _waiting) {
        _save();
        unawaited(_tick());
      }
    }
  }

  /// Opens the channel for a moment, as a recording would, and says if it can
  /// be recorded. Only the playlists are read, or the first bytes of a
  /// continuous stream. One version of the channel that can is enough.
  Future<RecordingCheck> check(String channelId, {String? owner}) async {
    RecordingCheck? worst;
    for (final v in _versionsOf(channelId, owner)) {
      if (_closed) break;
      final found = await _checkOne(v.id);
      if (found.problem == null) return found;
      // One that may still open counts more than one that never will.
      if (worst == null || worst.lasting && !found.lasting) worst = found;
    }
    return worst ?? (problem: unavailable, lasting: false);
  }

  Future<RecordingCheck> _checkOne(String channelId) async {
    final source = _Source(stall);
    _checks.add(source);
    try {
      await source.probe(streamUrl(channelId));
      return (problem: null, lasting: false);
    } on _Fatal catch (e) {
      return (problem: e.message, lasting: true);
    } on _Retry catch (e) {
      return (problem: e.message, lasting: false);
    } on Object {
      return (problem: unavailable, lasting: false);
    } finally {
      _checks.remove(source);
      source.close();
    }
  }

  final _checks = <_Source>{};

  static String get unavailable =>
      tr('Stream not available', 'Stream non disponibile');

  static void _learn(Recording r, RecordingCheck c) {
    r.checked = DateTime.now();
    r.doubt = switch (c) {
      (problem: null, lasting: _) => null,
      (:final problem?, lasting: true) => tr(
        'It would not succeed: $problem',
        'Così non riuscirebbe: $problem',
      ),
      (:final problem?, lasting: false) => tr(
        'The channel does not open now ($problem): it will be tried again '
            'at the time',
        'Adesso il canale non si apre ($problem): all\'ora giusta si riprova',
      ),
    };
  }

  bool _looking = false;

  /// Looks at the channels of the scheduled recordings, one at a time: as soon
  /// as they are scheduled and again shortly before they begin.
  Future<void> _look() async {
    if (_looking || _closed || mayCheck == null) return;
    final now = DateTime.now();
    bool due(Recording r) {
      if (r.state != RecordingState.scheduled ||
          r.from.difference(now) < checkMargin) {
        return false;
      }
      final last = r.checked;
      if (last == null) return true;
      if (r.from.difference(now) > checkAhead) return false;
      return last.isBefore(r.from.subtract(checkAhead)) ||
          r.doubt != null && now.difference(last) > checkAhead ~/ 5;
    }

    final next =
        (_all.values.where((r) => due(r) && mayCheck!(r.channelId)).toList()
              ..sort((a, b) => a.from.compareTo(b.from)))
            .firstOrNull;
    if (next == null) return;
    _looking = true;
    try {
      final found = await check(next.channelId, owner: next.owner);
      if (_closed) return;
      for (final r in _all.values.toList()) {
        // The other episodes of the same channel have the same answer.
        if (r.channelId != next.channelId || r.owner != next.owner || !due(r)) {
          continue;
        }
        _learn(r, found);
        if (r.doubt != null) log('${r.title}: ${r.doubt}');
      }
      _save();
    } finally {
      _looking = false;
    }
  }

  /// Pause and resume of a recording under way, in the same file.
  void setPaused(Recording r, bool on) {
    if (!_running.containsKey(r.id) || r.paused == on) return;
    r.paused = on;
    on ? r.health.pause() : r.health.resume(DateTime.now());
    _save();
  }

  /// Stops a recording under way, keeping the file.
  Future<void> stop(Recording r) async {
    final job = _running[r.id];
    if (job == null) {
      // Under way, but waiting for space or for the channels after a restart.
      if (r.state != RecordingState.recording) return;
      r.endNow();
      return _finish(r);
    }
    r.endNow();
    job.end();
    await job.finished;
  }

  /// Cancels or deletes, file included.
  Future<void> remove(Recording r) async {
    await stop(r);
    if (fileOf(r) case final f?) {
      await onDisk(folderOf(r), () async {
        if (await f.exists()) await f.delete();
      });
    }
    _all.remove(r.id);
    _save();
  }

  void _save() {
    if (_held > 0) {
      _waiting = true;
      return;
    }
    _waiting = false;
    _store(flush: true);
    onChange?.call();
  }

  String get _runningFile => '$indexFile.now';

  /// Where the recordings under way have got to, in a small file of its own: it
  /// is written at every segment, and the whole list can weigh megabytes.
  void _storeRunning() {
    try {
      final now = {
        for (final id in _running.keys)
          if (_all[id] case final r? when r.state == RecordingState.recording)
            id: {
              'size': ?r.size,
              'position': ?r.position,
              'health': r.health.toJson(),
            },
      };
      if (now.isEmpty) {
        final old = File(_runningFile);
        if (old.existsSync()) old.deleteSync();
        return;
      }
      File('$_runningFile.tmp')
        ..writeAsStringSync(jsonEncode(now))
        ..renameSync(_runningFile);
    } on FileSystemException {
      // The list, which says more, is tried again at every check.
      _unsaved = true;
    }
  }

  void _readRunning() {
    try {
      final file = File(_runningFile);
      if (!file.existsSync()) return;
      final now = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      for (final MapEntry(key: id, :value) in now.entries) {
        final r = _all[id], saved = value! as Map<String, Object?>;
        final size = saved['size'] as int? ?? 0;
        // Older than the list: the program was changed in between.
        if (r == null ||
            r.state != RecordingState.recording ||
            size < (r.size ?? 0)) {
          continue;
        }
        r
          ..size = size
          ..position = saved['position'] as Map<String, Object?>?
          ..health = RecordingHealth.fromJson(saved['health']);
      }
    } on Object {
      // The list alone is enough to go on, a few seconds further back.
    }
  }

  /// The list could not be written: it is tried again at every check.
  bool _unsaved = false;

  void _store({required bool flush}) {
    try {
      final tmp = File('$indexFile.tmp')
        ..writeAsStringSync(
          jsonEncode([for (final r in _all.values) r.toJson()]),
          flush: flush,
        );
      tmp.renameSync(indexFile);
      _unsaved = false;
    } on FileSystemException catch (e) {
      // Full disk: whoever is watching and the recordings in other folders go
      // on, and the list stays in memory.
      if (!_unsaved) {
        log(
          tr(
            'The list of recordings cannot be saved for now: ${e.osError?.message ?? e.message}',
            'Per ora l\'elenco delle registrazioni non si può salvare: ${e.osError?.message ?? e.message}',
          ),
        );
      }
      _unsaved = true;
    }
  }

  /// One check at a time; whoever arrives during a round asks for another.
  Future<void> _tick() {
    final now = _checking;
    if (now == null) {
      return _checking = _check().whenComplete(() => _checking = null);
    }
    return _queued ??= now.then((_) {}, onError: (_) {}).then((_) {
      _queued = null;
      return _tick();
    });
  }

  Future<void>? _queued;

  Future<void> _check() async {
    if (_closed) return;
    if (_unsaved || _waiting) _store(flush: true);
    for (final job in _running.values.toList()) {
      // Their timers do not count the time the computer slept.
      if (!job.r.to.isAfter(DateTime.now())) job.end();
    }
    if (_running.isNotEmpty) _storeRunning();
    // Space problems of every folder needed now.
    final folders = {
      for (final r in _all.values)
        if (_running.containsKey(r.id) ||
            (r.state.index < RecordingState.done.index &&
                !r.from.isAfter(DateTime.now())))
          folderOf(r),
    };
    unawaited(_look());
    if (folders.isEmpty) return;
    final problems = {for (final f in folders) f: await spaceProblem(f)};
    if (_closed) return;
    // A failed reading does not stop whoever is already recording: a truly full
    // disk gives a write error anyway.
    for (final job in _running.values.toList()) {
      if (problems[folderOf(job.r)] != lowSpace) continue;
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
        await _finish(r);
        if (_closed) return;
        continue;
      }
      // Folder changed at this very instant: more about it at the next round.
      if (!problems.containsKey(folderOf(r))) continue;
      if (ready?.call() == false) continue;
      final problem = problems[folderOf(r)];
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
      r
        ..state = RecordingState.recording
        ..doubt = null;
      final job = _running[r.id] = _Job(this, r);
      log(
        tr(
          'Recording started: ${r.title}',
          'Registrazione iniziata: ${r.title}',
        ),
      );
      unawaited(
        job.run().whenComplete(() async {
          // Half a second of margin: timers round off.
          final now = DateTime.now().add(const Duration(milliseconds: 500));
          if (job.fatal || !r.to.isAfter(now)) await _finish(r);
          _running.remove(r.id);
          if (!_closed) _storeRunning();
          job.done();
        }),
      );
      _save();
    }
  }

  final _finishing = <String, Future<void>>{};

  Future<void> _finish(Recording r) =>
      _finishing[r.id] ??= _complete(r)
          .whenComplete(() => unawaited(_finishing.remove(r.id)));

  Future<void> _complete(Recording r) async {
    final file = fileOf(r);
    if (file != null && file.path.endsWith('.mp4') && await _measure(r) > 0) {
      try {
        await onDisk(
          folderOf(r),
          () => Mp4Merger.finishAside(file.path),
          limit: const Duration(minutes: 10),
        );
      } on Object {
        // Without an index it plays just the same.
      }
    }
    final some = await _measure(r) > 0;
    // What is missing up to the end of the programme: nothing arrived any more.
    if (some) {
      if (r.health.reached case final last? when !r.paused) {
        r.missing(from: last, to: r.stop);
      }
    }
    r
      ..paused = false
      ..state = some ? RecordingState.done : RecordingState.failed;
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
  late final _source = _Source(owner.stall);
  RandomAccessFile? _out;

  /// Last HLS segment written, between one attempt and the next too.
  final _sequence = _Sequence();
  String? _map;
  bool fatal = false;

  /// Only for continuous streams: each HLS segment may number from scratch.
  final _continuity = TsContinuity();

  /// The next data arrives after an interruption.
  bool _broken = false;

  /// Data already taken from the source could not be written.
  bool _unwritten = false;
  bool _steady = false;

  Future<void> get finished => _finished.future;
  void done() => _finished.complete();

  void end() {
    if (_end.isCompleted) return;
    _end.complete();
    _timer.cancel();
    _source.close();
  }

  /// The playlists of this channel go on without an end: one that says it is over
  /// belongs to a source that is starting again, not to a complete video.
  late bool _live = r.position?['live'] == true;

  /// Since when it says so.
  DateTime? _closedSince;

  /// When something new last came out of a playlist.
  DateTime? _news;

  /// How many times the same segment did not arrive, and whether the one before
  /// was given up too.
  int _tries = 0;
  bool _gaveUp = false;

  /// Bytes surely in the file when a write failed: what follows is removed.
  int? _sound;
  bool _opened = false;

  /// Version being recorded, and how many attempts in a row gave nothing.
  late String? _version = r.file == null ? null : r.via ?? r.channelId;
  int _failures = 0;

  /// Versions that cannot be recorded, with the reason.
  final _refused = <String, String>{};

  /// The version to record from now (`null` = none is left). It stays on the
  /// same one while it works; it takes more to leave it once the file exists,
  /// because another source may have another format.
  String? _choose() {
    final all = owner
        ._versionsOf(r.channelId, r.owner)
        .where((v) => !_refused.containsKey(v.id))
        .toList();
    if (all.isEmpty) return null;
    final now = all.indexWhere((v) => v.id == _version);
    final stay = now >= 0 && _failures < (r.file == null ? 1 : 3);
    final next = all[stay ? now : (now + 1) % all.length];
    if (next.id != _version) {
      // Its segments have numbers and a clock of their own.
      if (_version != null) {
        _sequence.last = null;
        _map = null;
        _reader = null;
        _news = null;
        for (final x in _renditions.values) {
          x
            ..last = null
            ..map = null
            ..news = null
            ..jump = true;
        }
        _switched = true;
      }
      _version = next.id;
      _failures = 0;
    }
    final own = next.id == r.channelId;
    r
      ..via = own ? null : next.id
      ..playlist = own ? null : next.playlist;
    return next.id;
  }

  bool _switched = false;

  Future<void> run() async {
    // After an abrupt stop only the file knows how much is there.
    if (r.file != null) await owner._measure(r);
    while (!_end.isCompleted) {
      final version = _choose();
      if (version == null) {
        r.error = _refused.values.firstOrNull ?? Recorder.unavailable;
        fatal = true;
        break;
      }
      final before = r.health.bytes;
      try {
        await _capture(owner.streamUrl(version));
      } on _Fatal catch (e) {
        if (_end.isCompleted) break;
        // Perhaps the same channel can be recorded from another playlist.
        _refused[version] = e.message;
        continue;
      } on FileSystemException {
        if (_end.isCompleted) break;
        // A NAS that restarts is back in a moment: the programme goes on, and the
        // attempts with it. If the disk is really full, `_check` stops here.
        r.error = tr(
          'Disk full or folder not writable',
          'Disco pieno o cartella non scrivibile',
        );
        await _leaveFile();
      } on Object catch (e) {
        if (_end.isCompleted) break;
        r.error = e is _Retry
            ? e.message
            : tr('Stream interrupted', 'Stream interrotto');
        if (e is _ClosedBySource) {
          final since = _closedSince ??= DateTime.now();
          if (DateTime.now().difference(since) >= owner.closedFor) {
            fatal = true;
            break;
          }
        }
      }
      if (r.health.bytes > before) _closedSince = null;
      _failures = r.health.bytes > before ? 0 : _failures + 1;
      _broken = true;
      await Future.any([Future<void>.delayed(owner.retryAfter), _end.future]);
    }
    final natural = !r.to.isAfter(
      DateTime.now().add(const Duration(seconds: 1)),
    );
    end();
    if (!fatal && !owner._closed && !r.paused) await _tail(wait: natural);
    try {
      await _drain(all: true);
    } on FileSystemException {
      // The disk is full: what is already written stays.
    }
    await _leaveFile();
  }

  /// Closes the file; the next piece opens it again.
  Future<void> _leaveFile() async {
    final out = _out;
    _out = null;
    _sound = r.size;
    try {
      await out?.close().timeout(const Duration(seconds: 15));
    } on Object {
      // The disk does not answer, or refuses: there is nothing else to do.
    }
  }

  String get _folder => owner.folderOf(r);

  Future<void> _write(List<int> bytes, String extension) async {
    if (r.paused) return;
    if (_out == null) {
      // Created right away: two recordings that start together cannot take the
      // same name.
      if (r.file == null) {
        // What went wrong with another version no longer matters.
        if (_switched) r.error = null;
        final folder = r.subfolder == null
            ? owner.directory
            : '${owner.directory}${Platform.pathSeparator}${r.subfolder}';
        final name = recordingBaseName(
          r.start,
          r.channel,
          r.title,
          template: r.nameAs,
        );
        final created = await onDisk(
          folder,
          () => _createAside(folder, name, extension),
        );
        r
          ..file = created
          ..size = 0
          ..directory = folder == owner.defaultDirectory ? null : folder;
      }
      // After a restart: with the clock of the source, or the numbers of its
      // segments, the loss is measured exactly, otherwise by the time that went
      // by. After an abrupt stop only the file knows that something was there.
      final file = owner.fileOf(r)!;
      if (_steady && !_opened && owner.sizeOf(r) > 0) {
        r.health.resume(await onDisk(_folder, file.lastModified));
        _broken = true;
      }
      final out = await onDisk(
        _folder,
        () => file.open(mode: FileMode.writeOnlyAppend),
      );
      _out = out;
      // Of a write that failed a part may be there.
      if (_sound case final n? when await out.length() > n) {
        await out.truncate(n);
        await out.setPosition(n);
      }
      if (r.health.bytes == 0) {
        r.missing(from: r.start, to: DateTime.now());
      }
      _opened = true;
      owner._save();
    }
    await onDisk(
      _folder,
      () => _out!.writeFrom(bytes),
      limit: const Duration(seconds: 30),
    );
    r.size = owner.sizeOf(r) + bytes.length;
    r.health.received(
      bytes.length,
      DateTime.now(),
      broken: _broken || _unwritten,
      steady: _steady,
    );
    _broken = _unwritten = false;
  }

  /// Away from who is watching: the folder of a NAS can take its time.
  static Future<String> _createAside(
    String folder,
    String name,
    String extension,
  ) => Isolate.run(
    () => createFreeFile(folder, name, extension).uri.pathSegments.last,
  );

  /// Nothing new for a while: the source repeats the same playlist, which is how
  /// many channels die.
  void _expectNews(DateTime? last, MediaPlaylist p) {
    final wait = owner.stall > Duration(seconds: p.target * 4)
        ? owner.stall
        : Duration(seconds: p.target * 4);
    if (last != null && DateTime.now().difference(last) > wait) {
      throw _Retry(
        tr(
          'The channel sends nothing new',
          'Il canale non manda più niente di nuovo',
        ),
      );
    }
  }

  Future<void> _capture(Uri url) async {
    final res = await _source.get(url);
    final type = res.headers.contentType?.mimeType ?? '';
    if (type.contains('mpegurl')) {
      return _hls(url, await utf8.decodeStream(res).timeout(owner.stall));
    }
    if (type.contains('dash+xml')) {
      return _dash(url, await utf8.decodeStream(res).timeout(owner.stall));
    }
    _Source.refuseFiles(res, live: r.health.bytes > 0);
    _sameFormat('ts');
    _continuity.reset();
    _steady = true;
    await for (final chunk in res.timeout(owner.stall)) {
      if (_end.isCompleted) return;
      await _write(chunk, 'ts');
      if (!r.paused) r.health.errors += _continuity.scan(chunk);
    }
  }

  /// A file cannot go on in another container.
  void _sameFormat(String extension) {
    if (r.file?.endsWith('.$extension') == false) throw _otherFormat;
  }

  Future<void> _hls(Uri url, String text) async {
    _steady = false;
    var at = url;
    var playlist = text;
    if (text.contains('#EXT-X-STREAM-INF') || _merger != null) {
      final choice = text.contains('#EXT-X-STREAM-INF')
          ? chooseHls(text) ?? (throw _Source.empty)
          : (video: '$url', audio: const <HlsAudio>[]);
      // Once begun this way, it goes on this way: a copy of the channel may
      // have the audio inside the video.
      if (choice.audio.isNotEmpty || _merger != null) {
        return _separate(url, choice);
      }
      at = url.resolve(choice.video);
      playlist = await _source.text(at);
    }
    // After a restart it goes on from the last segment written.
    if (_sequence.last == null && _out == null && owner.sizeOf(r) > 0) {
      if (r.position
          case {'version': final String version, 'segment': final int segment}
          when version == _version) {
        _sequence.last = segment;
        _map = r.position!['map'] as String?;
      }
    }
    while (!_end.isCompleted) {
      final p = MediaPlaylist.parse(playlist);
      if (p.unsupported case final why?) throw _Fatal(why);
      if (!p.ended) _live = true;
      // Nothing to take from a copy that is closed too: what it still shows is
      // already in the file.
      if (p.ended && _live && _sequence.last == null) throw _ClosedBySource();
      if (p.segments.isNotEmpty) {
        _sameFormat(p.segments.last.map == null ? 'ts' : 'mp4');
      }
      final last = _sequence.last;
      final (:from, :restarted) = _sequence.next(p, live: _live);
      // The source's window has moved on: those segments no longer exist. After
      // an interruption the clock already measures the gap.
      if (last != null && !restarted && !_broken && p.first > last + 1) {
        _missing((p.first - last - 1) * p.target);
      }
      if (from < p.segments.length || _news == null) {
        _news = DateTime.now();
      } else if (!p.ended) {
        _expectNews(_news, p);
      }
      var again = false;
      for (var i = from; i < p.segments.length; i++) {
        if (_end.isCompleted) return;
        final s = p.segments[i];
        if (s.map case final map? when map != _map) {
          await _write(await _source.init(at, s), 'mp4');
          _map = map;
        }
        try {
          await _write(
            await _source.segment(at, s),
            _map == null ? 'ts' : 'mp4',
          );
          _tries = 0;
          _gaveUp = false;
        } on FileSystemException {
          rethrow;
        } on _NoKey {
          rethrow;
        } on Object {
          if (_end.isCompleted) return;
          // The source often still has it a moment later.
          if (_tries < 2) {
            _tries++;
            again = true;
            break;
          }
          _tries = 0;
          // Two in a row: it is not the segment but the connection, and as soon
          // as it is back these may still be there.
          if (_gaveUp) rethrow;
          _gaveUp = true;
          r.error = _hole;
          _missing(p.target);
        }
        _sequence.last = p.first + i;
        r.position = {
          'version': _version,
          'segment': _sequence.last,
          'map': ?_map,
          'live': _live,
        };
        owner._storeRunning();
      }
      if (p.ended && !again) {
        if (_live) throw _ClosedBySource();
        r.endNow();
        return end();
      }
      final wait = Duration(milliseconds: max(500, p.target * 500));
      await Future.any([Future<void>.delayed(wait), _end.future]);
      if (_end.isCompleted) return;
      playlist = await _source.text(at);
    }
  }

  static String get _hole => tr(
    'A few seconds are missing: a segment did not arrive',
    'Manca qualche secondo: un segmento non è arrivato',
  );

  // ------------------------------------------------ separate audio and video

  TrackMerger? _merger;
  final _renditions = <String, _Rendition>{};
  Future<void> _writing = Future.value();
  bool _wasPaused = false;
  int _clocks = 0;

  /// Video and audio in playlists of their own.
  Future<void> _separate(Uri url, HlsChoice choice) => _together([
    for (final (i, x) in [
      (uri: choice.video, name: '', language: null, described: false),
      ...choice.audio,
    ].indexed)
      _rendition(i, x.name, x.language, described: x.described)
        ..dash = null
        ..track.shift = 0
        ..at = url.resolve(x.uri),
  ]);

  _Rendition _rendition(
    int i,
    String name,
    String? language, {
    required bool described,
  }) => _renditions['${i == 0 ? 'video' : name}|$language'] ??= _Rendition(
    MergeTrack('$i', name: name, language: language, described: described),
  );

  /// Manifest of the DASH channel, between one attempt and the next too.
  DashReader? _reader;
  Future<void>? _reading;

  /// A DASH channel: always one track at a time, like HLS with separate audio.
  Future<void> _dash(Uri url, String text) async {
    final reader = _reader ??= DashReader();
    _readDash(reader, text, url, live: _live);
    _manifest = url;
    final all = [
      for (final (i, t) in reader.tracks.indexed)
        _rendition(i, t.name, t.language, described: t.described)
          ..dash = t
          ..at = url,
    ];
    await _together(all);
  }

  late Uri _manifest;

  static void _readDash(
    DashReader reader,
    String text,
    Uri url, {
    bool live = false,
  }) {
    try {
      reader.read(text, url);
    } on DashRefused catch (e) {
      if (e.finished && live) throw _ClosedBySource();
      throw e.finished ? _Source.complete : _Fatal(e.message);
    }
  }

  /// The segments [x] has now.
  Future<MediaPlaylist> _listOf(_Rendition x, _Source source) async {
    final track = x.dash, reader = _reader;
    if (track == null || reader == null) {
      return MediaPlaylist.parse(await source.text(x.at));
    }
    // One reading of the manifest is good for all the tracks.
    if (reader.age > const Duration(milliseconds: 900)) {
      await (_reading ??= () async {
        try {
          _readDash(
            reader,
            await source.text(_manifest),
            _manifest,
            live: _live,
          );
        } finally {
          _reading = null;
        }
      }());
    }
    try {
      return reader.playlist(track);
    } on DashRefused catch (e) {
      throw _Fatal(e.message);
    }
  }

  /// Each of [all] is followed by itself, the video first, and the merger puts
  /// them in a single file.
  Future<void> _together(List<_Rendition> all) async {
    final first = <MediaPlaylist>[];
    for (final x in all.toList()) {
      try {
        first.add(await _listOf(x, _source));
      } on Object {
        // Without one of the other languages it goes on just the same.
        if (first.length < 2) rethrow;
        all.remove(x);
      }
    }
    for (final p in first) {
      if (p.unsupported case final why?) throw _Fatal(why);
    }
    final mp4 = _Source.kindOf(first);
    if (_merger case final old? when (old is Mp4Merger) != mp4) {
      throw _otherFormat;
    }
    final resumed = _merger == null && r.file != null;
    final merger = _merger ??= await _mergerFor(mp4: mp4);
    if (first.any((p) => !p.ended)) _live = true;
    for (final x in all) {
      if (!merger.tracks.contains(x.track)) merger.tracks.add(x.track);
    }
    if (r.position case final saved?
        when resumed && !saved.containsKey('segment')) {
      final from = merger.restore(saved, (name) => _renditions[name]?.track);
      for (final x in all) {
        if (!from.containsKey(x.track)) continue;
        // The last segment may have been written only in part.
        x.last = x.dash == null
            ? from[x.track]! - 1
            : x.dash!.lastBefore(merger.reached(x.track) ?? 0);
      }
    }
    // Nothing to take from a copy that is closed too: what it still shows is
    // already in the file.
    if (_live &&
        first.every((p) => p.ended) &&
        all.every((x) => x.last == null)) {
      throw _ClosedBySource();
    }
    // The playlists are read at slightly different moments: a track that began
    // one segment after the video would leave the first seconds silent. What
    // comes before the first picture is thrown away.
    final before = r.file == null
        ? first.first.lastSeconds(3) + first.first.target
        : null;
    for (final x in all) {
      x.track.coming = true;
    }
    var stopped = false;
    Object? failure;
    await Future.wait([
      for (final (i, x) in all.indexed)
        () async {
          var playlist = first[i];
          while (!stopped && !_end.isCompleted) {
            try {
              x.track.coming = true;
              final over = await _follow(
                x,
                playlist,
                () => stopped,
                seconds: i == 0 ? null : before,
                leads: i == 0,
              );
              x.track.coming = false;
              if (over) return;
              final wait = Duration(
                milliseconds: max(500, playlist.target * 500),
              );
              await Future.any([Future<void>.delayed(wait), _end.future]);
              if (stopped || _end.isCompleted) return;
              playlist = await _listOf(x, _source);
            } on Object catch (e) {
              x.track.coming = false;
              // Without one of the other languages it goes on just the same.
              final minor = i > 1 && e is! _Fatal && e is! FileSystemException;
              if (!minor) {
                failure ??= e;
                stopped = true;
                return;
              }
              await Future.any([
                Future<void>.delayed(owner.retryAfter),
                _end.future,
              ]);
            }
          }
        }(),
    ]);
    if (failure case final e?) throw e;
    if (!_end.isCompleted) {
      if (_live) throw _ClosedBySource();
      r.endNow();
      end();
    }
  }

  static _Retry get _otherFormat => _Retry(
    tr(
      'The channel changed format halfway through: the file keeps what was '
          'recorded before',
      'Il canale ha cambiato formato a metà: nel file resta quello registrato '
          'prima',
    ),
  );

  Future<TrackMerger> _mergerFor({required bool mp4}) async {
    final merger = mp4 ? Mp4Merger() : TsMerger();
    _sameFormat(merger.extension);
    if (owner.fileOf(r) case final file?
        when merger is Mp4Merger && await owner._measure(r) > 0) {
      await onDisk(
        _folder,
        () => merger.resumeAside(file),
        limit: const Duration(minutes: 10),
      );
      await owner._measure(r);
    }
    return merger;
  }

  /// Takes the new segments of [x]. True if the playlist is over. At first it
  /// takes the last three, or those of the last [seconds].
  Future<bool> _follow(
    _Rendition x,
    MediaPlaylist p,
    bool Function() stopped, {
    double? seconds,
    bool leads = false,
  }) async {
    if (p.unsupported case final why?) throw _Fatal(why);
    final merger = _merger!;
    final (:from, :restarted) = x.sequence.next(
      p,
      seconds: seconds,
      live: _live,
    );
    if (restarted) x.jump = true;
    if (from < p.segments.length || x.news == null) {
      x.news = DateTime.now();
    } else if (leads && !p.ended) {
      _expectNews(x.news, p);
    }
    for (var i = from; i < p.segments.length; i++) {
      while (merger.isAhead(x.track) && !_end.isCompleted && !stopped()) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (_end.isCompleted || stopped()) return false;
      final s = p.segments[i];
      if (s.jump) x.jump = true;
      try {
        if (s.map case final map? when map != x.map && merger is Mp4Merger) {
          final init = await _source.init(x.at, s);
          merger.setInit(x.track, init);
          x.map = map;
        }
        if ((s.map != null) != (merger is Mp4Merger)) throw _Source.mixed;
        final data = await _source.segment(x.at, s);
        if (_end.isCompleted) return false;
        x.track.shift = s.shift;
        merger.add(x.track, data, jump: x.jump, number: p.first + i);
        x
          ..jump = false
          ..tries = 0;
      } on MergeRefused catch (e) {
        throw _Fatal(e.message);
      } on _Fatal {
        rethrow;
      } on _NoKey {
        rethrow;
      } on Object {
        if (_end.isCompleted) return false;
        // The source often still has it a moment later. With DASH the time says
        // that it should be there: it may be a little behind.
        final behind = x.dash != null && i >= p.segments.length - 2;
        if (x.tries < (behind ? 5 : 2)) {
          x.tries++;
          return false;
        }
        x.tries = 0;
        r.error = _hole;
      }
      x.last = p.first + i;
      await _drain();
    }
    return p.ended;
  }

  /// The segments of the tracks do not come out together: without the last ones
  /// of the audio the file would end in silence, without those of the video with
  /// sound alone. With [wait] those not yet
  /// published are waited for, for a little.
  Future<void> _tail({required bool wait}) async {
    final merger = _merger;
    if (merger == null) return;
    final source = _Source(const Duration(seconds: 5));
    final until = DateTime.now().add(Duration(seconds: wait ? 15 : 3));
    Future<void> reach(Iterable<_Rendition> those, int goal) async {
      bool isBehind(MergeTrack t) {
        final at = merger.reached(t);
        return at != null && goal - at > TrackMerger.second ~/ 2;
      }

      try {
        await Future.wait([
          for (final x in those)
            () async {
              while (isBehind(x.track) &&
                  !owner._closed &&
                  DateTime.now().isBefore(until)) {
                final p = await _listOf(x, source);
                final next = (x.last ?? -1) + 1 - p.first;
                if (next < 0 || p.unsupported != null) return;
                if (next >= p.segments.length) {
                  if (!wait || p.ended) return;
                  await Future<void>.delayed(const Duration(seconds: 1));
                  continue;
                }
                final s = p.segments[next];
                if (s.map != x.map) return;
                final data = await source.segment(x.at, s);
                x.track.shift = s.shift;
                merger.add(
                  x.track,
                  data,
                  jump: s.jump,
                  number: x.last = p.first + next,
                );
              }
            }(),
        ]).timeout(until.difference(DateTime.now()));
      } on Object {
        // What has arrived is enough.
      }
    }

    int? furthest(Iterable<MergeTrack> those) => those
        .map(merger.reached)
        .nonNulls
        .fold<int?>(null, (a, b) => max(a ?? b, b));
    try {
      // First the video gets to where the sound is, then the sound to where the
      // video ends: their segments may be cut at different points.
      final all = _renditions.values;
      await reach(all.take(1), furthest(merger.tracks) ?? 0);
      await reach(all.skip(1), furthest(merger.tracks.take(1)) ?? 0);
    } finally {
      source.close();
    }
  }

  /// Writes what is ready, one at a time.
  Future<void> _drain({bool all = false}) {
    final before = _writing;
    final now = () async {
      await before;
      final merger = _merger;
      if (merger == null) return;
      if (r.paused) {
        _wasPaused = true;
        return merger.discard();
      }
      if (_wasPaused) {
        _wasPaused = false;
        merger.rebase();
      }
      // What is missing is measured on the clock of the source: after an
      // interruption it may still have everything.
      if (merger.clocks == _clocks) _broken = false;
      _clocks = merger.clocks;
      if (merger.lost > 0) {
        _missing((merger.lost / TrackMerger.second).ceil());
        merger.lost = 0;
      }
      if (all && !owner._closed) merger.alignEnd();
      final ready = merger.take(all: all).toList();
      try {
        for (final bytes in ready) {
          await _write(bytes, merger.extension);
        }
      } on FileSystemException {
        // These are gone from the merger: the loss is measured by the time.
        _unwritten = true;
        rethrow;
      }
      if (ready.isNotEmpty) {
        r.position = merger.position(
          (t) => _renditions.entries.firstWhere((e) => e.value.track == t).key,
        );
        r.position?['live'] = _live;
        owner._storeRunning();
      }
      if (merger is Mp4Merger && merger.changed) {
        merger.changed = false;
        r.error = tr(
          'The channel changed format halfway through: from there on the '
              'recording may not play',
          'Il canale ha cambiato formato a metà: da lì in poi la registrazione '
              'potrebbe non vedersi',
        );
      }
    }();
    _writing = now.then((_) {}, onError: (_) {});
    return now;
  }

  void _missing(int seconds) {
    if (!r.paused) r.health.hole(DateTime.now(), Duration(seconds: seconds));
  }
}

/// Which segments of a live playlist are still to be taken.
final class _Sequence {
  /// Last one taken.
  int? last;

  /// Since when the playlists end before [last].
  DateTime? _back;

  /// Index of the first segment to take from [p]. At first the last three, or
  /// those of the last [seconds].
  ///
  /// [live]: the channel never ends, whatever this playlist says.
  ({int from, bool restarted}) next(
    MediaPlaylist p, {
    double? seconds,
    bool live = false,
  }) {
    final size = p.segments.length, last = this.last;
    final ended = p.ended && !live;
    int recent(double? s) => ended
        ? 0
        : s == null
        ? max(0, size - 3)
        : p.lastOf(s);
    if (last == null) return (from: recent(seconds), restarted: false);
    final behind = last + 1 - p.first - size;
    if (behind <= 0) {
      _back = null;
      return (from: max(0, last + 1 - p.first), restarted: false);
    }
    // One node of a CDN can be a little behind the others: an older playlist
    // for a moment does not mean that the numbering began again (failover or
    // restart of the source). That one goes far back, or lasts.
    final now = DateTime.now(), since = now.difference(_back ??= now);
    if (!ended &&
        behind <= max(10, size) &&
        since < Duration(seconds: p.target * 3)) {
      return (from: size, restarted: false);
    }
    _back = null;
    return (
      from: recent(p.lastSeconds(3) + since.inMilliseconds / 1000),
      restarted: true,
    );
  }
}

/// A rendition being recorded.
final class _Rendition {
  _Rendition(this.track);

  final MergeTrack track;

  /// Address its segments start from.
  late Uri at;

  /// Track of a DASH channel (`null` = HLS).
  DashTrack? dash;

  /// Attempts at a segment that may not be out yet.
  int tries = 0;

  final sequence = _Sequence();

  /// When something new last came out of its playlist.
  DateTime? news;

  /// Last segment taken, between one attempt and the next too.
  int? get last => sequence.last;
  set last(int? n) => sequence.last = n;
  String? map;

  /// The next segment may have another clock.
  bool jump = false;
}

/// Reads the streams from the server itself, like a player.
final class _Source {
  _Source(this.stall);

  final Duration stall;
  final _client = NetworkOptions.client();

  /// Connections being opened: closing in that instant would give an error that
  /// nobody can catch (it belongs to Dart's client).
  int _opening = 0;
  bool _closed = false;

  void close() {
    _closed = true;
    if (_opening == 0) _client.close(force: true);
  }

  Future<HttpClientRequest> _open(Uri url) async {
    _opening++;
    try {
      return await _client.getUrl(url);
    } finally {
      _opening--;
      if (_closed) close();
    }
  }

  Future<HttpClientResponse> get(Uri url) async {
    final req = await _open(url).timeout(stall);
    req.followRedirects = false;
    final res = await req.close().timeout(stall);
    if (res.statusCode == HttpStatus.ok) return res;
    final body = await utf8.decodeStream(res).timeout(stall);
    var message = Recorder.unavailable;
    var protected = false;
    try {
      final data = jsonDecode(body) as Map;
      message = data['message'] as String? ?? message;
      protected = data['protected'] == true;
    } on Object {
      // It is not a JSON error from the server.
    }
    throw protected ? _Fatal(ServedChannel.notRecordedDrm) : _Retry(message);
  }

  Future<String> text(Uri u) async =>
      utf8.decode(await bytes(u), allowMalformed: true);

  Future<Uint8List> bytes(Uri u) async {
    final out = BytesBuilder(copy: false);
    await for (final c in (await get(u)).timeout(stall)) {
      out.add(c);
    }
    return out.takeBytes();
  }

  final _keys = <Uri, Future<Uint8List>>{};

  /// A segment as it was before the encryption of the transport, if there is
  /// one (see [HlsKey]).
  Future<Uint8List> segment(Uri base, HlsSegment s) async =>
      _clear(await bytes(base.resolve(s.uri)), base, s.key);

  /// Initialisation of [s].
  Future<Uint8List> init(Uri base, HlsSegment s) async =>
      _clear(await bytes(base.resolve(s.map!)), base, s.mapKey);

  Future<Uint8List> _clear(Uint8List data, Uri base, HlsKey? key) async {
    if (key == null) return data;
    final secret = await keyOf(base, key), iv = key.iv;
    // Elsewhere: a segment can be ten megabytes, and who is watching does not
    // have to wait.
    return Isolate.run(() => decryptAes128(data, secret, iv));
  }

  /// The key, as the source gives it to any player. Asked only once, by all
  /// the tracks together.
  Future<Uint8List> keyOf(Uri base, HlsKey key) async {
    final at = base.resolve(key.uri);
    if (_keys.length > 20 && !_keys.containsKey(at)) _keys.clear();
    final asked = _keys[at] ??= _key(at);
    try {
      return await asked;
    } on Object {
      if (identical(_keys[at], asked)) unawaited(_keys.remove(at));
      rethrow;
    }
  }

  Future<Uint8List> _key(Uri at) async {
    final Uint8List data;
    try {
      data = await bytes(at);
    } on _Fatal {
      rethrow;
    } on Object {
      throw _NoKey(
        tr(
          'The key of the stream does not arrive',
          'La chiave del flusso non arriva',
        ),
      );
    }
    // Something else, such as a page or a licence: it is not ours to open.
    if (data.length != 16) throw _Fatal(MediaPlaylist.encrypted);
    return data;
  }

  /// Throws if [url] cannot be recorded.
  Future<void> probe(Uri url) async {
    final res = await get(url);
    final type = res.headers.contentType?.mimeType ?? '';
    if (type.contains('dash+xml')) {
      return _probeDash(url, await utf8.decodeStream(res).timeout(stall));
    }
    if (!type.contains('mpegurl')) {
      refuseFiles(res);
      await res.timeout(stall).first;
      return;
    }
    final text = await utf8.decodeStream(res).timeout(stall);
    final lists = [(url, text)];
    if (text.contains('#EXT-X-STREAM-INF')) {
      final choice = chooseHls(text) ?? (throw empty);
      lists.clear();
      for (final uri in [choice.video, for (final a in choice.audio) a.uri]) {
        final at = url.resolve(uri);
        lists.add((at, await this.text(at)));
      }
    }
    final parsed = [for (final (_, t) in lists) MediaPlaylist.parse(t)];
    for (final p in parsed) {
      if (p.unsupported case final why?) throw _Fatal(why);
    }
    kindOf(parsed);
    for (final (i, p) in parsed.indexed) {
      if (p.segments.lastOrNull?.key case final key?) {
        await keyOf(lists[i].$1, key);
      }
    }
    final last = parsed.first.segments.lastOrNull;
    if (last?.map != null &&
        isProtectedInit(await init(lists.first.$1, last!))) {
      throw _Fatal(ServedChannel.notRecordedDrm);
    }
  }

  Future<void> _probeDash(Uri url, String text) async {
    final reader = DashReader();
    _Job._readDash(reader, text, url);
    try {
      for (final t in reader.tracks) {
        final last = reader.playlist(t).segments.lastOrNull;
        if (last == null) {
          if (t.sound) continue;
          throw empty;
        }
        if (isProtectedInit(await init(url, last))) {
          throw _Fatal(ServedChannel.notRecordedDrm);
        }
      }
    } on DashRefused catch (e) {
      throw _Fatal(e.message);
    }
  }

  /// True if the segments are MP4, false if they are MPEG-TS. Throws if the
  /// tracks are not alike.
  static bool kindOf(List<MediaPlaylist> all) {
    final kinds = {
      for (final p in all)
        if (p.segments.isNotEmpty) p.segments.last.map != null,
    };
    if (kinds.length > 1) throw mixed;
    return kinds.firstOrNull ??
        (throw _Retry(tr('The stream is empty', 'Il flusso è vuoto')));
  }

  static _Fatal get mixed => _Fatal(
    tr(
      'Audio and video in two different formats: they cannot be put in a '
          'single file',
      'Audio e video in due formati diversi: non si possono mettere in un solo '
          'file',
    ),
  );

  /// A film says how long it is. So does a notice of a few words, or an empty
  /// answer: there the channel may come back, as it may if it was [live] until a
  /// moment ago.
  static void refuseFiles(HttpClientResponse res, {bool live = false}) {
    if (res.contentLength < 0) return;
    throw live || res.contentLength < 1 << 20
        ? _Retry(Recorder.unavailable)
        : complete;
  }

  static _Fatal get complete => _Fatal(
    tr(
      'Films and files are not recorded: they are already complete',
      'Film e file non si registrano: sono già completi',
    ),
  );
  static _Retry get empty => _Retry(
    tr('The source does not send a stream', 'La sorgente non manda uno stream'),
  );
}

/// An audio track with a playlist of its own.
typedef HlsAudio = ({
  String uri,
  String name,
  String? language,
  bool described,
});

/// What to record of a main HLS playlist. [audio] is empty if the sound is
/// inside the video.
typedef HlsChoice = ({String video, List<HlsAudio> audio});

Map<String, String> _attributes(String l) => {
  for (final m in RegExp(
    r'([A-Z0-9-]+)=("[^"]*"|[^,]*)',
  ).allMatches(l.substring(l.indexOf(':') + 1)))
    m[1]!: m[2]!.replaceAll('"', '').trim(),
};

/// The variant with the most bandwidth of a main HLS playlist, with all its
/// separate audio tracks, the default one first. `null` if there are none.
HlsChoice? chooseHls(String master) {
  final lines = const LineSplitter().convert(master);
  String? best, group;
  var bandwidth = -1;
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
    final a = _attributes(lines[i]);
    final uri = lines
        .skip(i + 1)
        .where((l) => l.trim().isNotEmpty && !l.startsWith('#'))
        .firstOrNull;
    final b = int.tryParse(a['BANDWIDTH'] ?? '') ?? 0;
    if (uri != null && b > bandwidth) {
      best = uri.trim();
      group = a['AUDIO'];
      bandwidth = b;
    }
  }
  if (best == null) return null;
  final audio = <HlsAudio>[];
  for (final l in lines) {
    if (group == null || !l.startsWith('#EXT-X-MEDIA:')) continue;
    final a = _attributes(l), uri = a['URI'];
    if (a['TYPE'] != 'AUDIO' || a['GROUP-ID'] != group) continue;
    if (uri == null || uri == best || audio.any((x) => x.uri == uri)) continue;
    final one = (
      uri: uri,
      name: a['NAME'] ?? '',
      language: a['LANGUAGE'],
      described: (a['CHARACTERISTICS'] ?? '').contains('describes-video'),
    );
    a['DEFAULT'] == 'YES' ? audio.insert(0, one) : audio.add(one);
  }
  return (video: best, audio: audio.take(8).toList());
}

/// Key of segments encrypted with plain AES-128: the playlist says where it
/// is, and the source gives it to whoever can read the playlist. It is not a
/// DRM: with one of those the key only comes with a licence, and the channel is
/// refused ([MediaPlaylist.unsupported]).
final class HlsKey {
  const HlsKey(this.uri, this.iv);

  final String uri;
  final Uint8List iv;
}

/// [jump]: the clock may change from here. [mapKey] is the key of [map].
/// [shift]: see [MergeTrack.shift].
typedef HlsSegment = ({
  String uri,
  String? map,
  bool jump,
  HlsKey? key,
  HlsKey? mapKey,
  double seconds,
  int shift,
});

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
    var jump = false;
    double? seconds;
    Map<String, String>? cipher;
    HlsKey? mapKey;
    final segments = <HlsSegment>[];
    HlsKey? key() {
      final c = cipher;
      if (c == null) return null;
      // Without a vector it is the number of the segment.
      final hex = (c['IV'] ?? '').replaceFirst(RegExp('^0[xX]'), '');
      final n = c['IV'] == null
          ? BigInt.from(first + segments.length)
          : BigInt.tryParse(hex, radix: 16) ?? BigInt.zero;
      return HlsKey(
        c['URI']!,
        Uint8List.fromList([
          for (var i = 15; i >= 0; i--) (n >> (i * 8)).toUnsigned(8).toInt(),
        ]),
      );
    }

    for (final raw in const LineSplitter().convert(text)) {
      final l = raw.trim();
      if (l.isEmpty) continue;
      if (!l.startsWith('#')) {
        segments.add((
          uri: l,
          map: map,
          jump: jump,
          key: key(),
          mapKey: map == null ? null : mapKey,
          seconds: seconds ?? target.toDouble(),
          shift: 0,
        ));
        jump = false;
        seconds = null;
        continue;
      }
      final value = l.substring(l.indexOf(':') + 1);
      if (l.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        first = int.tryParse(value) ?? 0;
      } else if (l.startsWith('#EXT-X-TARGETDURATION:')) {
        target = int.tryParse(value) ?? target;
      } else if (l.startsWith('#EXTINF:')) {
        seconds = double.tryParse(value.split(',').first.trim());
      } else if (l.startsWith('#EXT-X-ENDLIST')) {
        ended = true;
      } else if (l == '#EXT-X-DISCONTINUITY') {
        jump = true;
      } else if (l.startsWith('#EXT-X-MAP:')) {
        map = RegExp('URI="([^"]*)"').firstMatch(l)?[1];
        mapKey = key();
        if (l.contains('BYTERANGE=')) unsupported = _ranges;
      } else if (l.startsWith('#EXT-X-BYTERANGE:')) {
        unsupported = _ranges;
      } else if (l.startsWith('#EXT-X-KEY:')) {
        final a = _attributes(l), uri = a['URI'] ?? '';
        final scheme = Uri.tryParse(uri)?.scheme ?? '?';
        if (a['METHOD'] == 'NONE') {
          cipher = null;
        } else if (a['METHOD'] == 'AES-128' &&
            (a['KEYFORMAT'] ?? 'identity') == 'identity' &&
            uri.isNotEmpty &&
            const {'', 'http', 'https'}.contains(scheme)) {
          cipher = a;
        } else {
          unsupported = encrypted;
        }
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

  static String get encrypted => tr(
    'Encrypted stream: it cannot be recorded',
    'Stream cifrato: non si può registrare',
  );

  static String get _ranges => tr(
    'HLS format with byte ranges not supported',
    'Formato HLS a intervalli di byte non supportato',
  );

  /// Number of the first segment.
  final int first;

  /// Maximum duration of a segment, in seconds.
  final int target;

  final List<HlsSegment> segments;
  final bool ended;

  /// Length of the last [n] segments.
  double lastSeconds(int n) => segments
      .skip(max(0, segments.length - n))
      .fold(0, (sum, s) => sum + s.seconds);

  /// From which segment there are at least [seconds] until the end.
  int lastOf(double seconds) {
    var i = segments.length;
    for (var sum = 0.0; i > 0 && sum < seconds;) {
      sum += segments[--i].seconds;
    }
    return i;
  }

  /// Why it cannot be recorded (`null` = it can).
  final String? unsupported;
}
