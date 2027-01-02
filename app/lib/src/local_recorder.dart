// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart' show onDisk;

import 'library_controller.dart';
import 'server_recorder.dart' show ServerRecorder, programmeEnd;
import 'settings.dart';

/// A recording being watched, of this device or of a server: not a channel.
bool isRecording(ChannelNode c) => const {
  LocalRecorder.recordingSource,
  ServerRecorder.recordingSource,
}.contains(c.primary.source.id);

/// The channel a recording being watched was made from, for the parental
/// control (none: it is no longer in the playlists).
final recordedFrom = Expando<ChannelKey>();

/// Records on the computer, without a server: same engine as Palinsestra
/// Server.
///
/// Channels go through an address reachable only from this computer: whoever
/// watches and whoever records the same channel thus use **a single**
/// connection to the source (see [relayUrl]). It only records while the app is
/// open.
class LocalRecorder extends ChangeNotifier {
  LocalRecorder._(
    this.library,
    this.settings,
    this._http,
    this._hub,
    this._root,
    this._free,
    this._defaultDirectory,
  );

  /// [root] is the data folder (list and rules); [directory] the default one
  /// for the files.
  static Future<LocalRecorder> start({
    required LibraryController library,
    required AppSettings settings,
    required String root,
    PluginResolver? resolver,
    String? directory,
    Future<int?> Function(String directory) free = freeSpace,
    Duration checkEvery = const Duration(seconds: 5),
  }) async {
    final out = LocalRecorder._(
      library,
      settings,
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      StreamHub(resolver: resolver),
      root,
      free,
      directory ?? await defaultDirectory(),
    );
    await out._begin(checkEvery);
    return out;
  }

  final LibraryController library;
  final AppSettings settings;
  final HttpServer _http;
  final StreamHub _hub;
  final String _root;
  final Future<int?> Function(String directory) _free;
  final String _defaultDirectory;
  late final Recorder _recorder;
  late final AutoRecorder _auto;
  late final _alerts = RecordingAlerts(
    _recorder,
    File('$_root${Platform.pathSeparator}alerts-seen.json'),
  );

  /// Space running out, recordings that failed or came out badly.
  Future<List<Alert>> alerts() => _alerts.read();
  void alertSeen(String id) => _alerts.dismiss([id]);
  final _key = base64Url.encode([
    for (var i = 0, r = Random.secure(); i < 24; i++) r.nextInt(256),
  ]);

  /// Parental control: `false` = neither recorded nor watched.
  Future<bool> Function(ChannelNode channel)? allowed;

  /// Parental control: a copy of a channel in a locked place is not used in the
  /// place of the one asked for.
  bool Function(ChannelNode channel)? locked;

  /// True while something is playing: the channels to record are not looked at
  /// in the meantime, because many subscriptions give a single connection.
  bool Function()? watching;

  /// Asks for confirmation to quit while recording.
  Future<bool> Function()? confirmExit;

  ChannelLibrary? _indexed;
  ChannelIndex _index = ChannelIndex.empty;
  bool _closed = false;

  /// The system's Videos folder, with `Palinsestra` inside.
  static Future<String> defaultDirectory() async {
    final env = Platform.environment;
    final home = env['USERPROFILE'] ?? env['HOME'] ?? Directory.current.path;
    final sep = Platform.pathSeparator;
    var videos = '$home$sep${Platform.isMacOS ? 'Movies' : 'Videos'}';
    if (Platform.isLinux) {
      try {
        final r = await Process.run('xdg-user-dir', ['VIDEOS']);
        final path = (r.stdout as String).trim();
        if (r.exitCode == 0 && path.isNotEmpty && path != home) videos = path;
      } on Object {
        // xdg-user-dir missing: ~/Videos will do.
      }
    }
    return '$videos${sep}Palinsestra';
  }

  /// How long the start waits for the folder of the recordings to answer.
  static const _patience = Duration(seconds: 3);

  Future<void> _begin(Duration checkEvery) async {
    // A NAS that is off can hold whoever asks for minutes, and the window of
    // the app with it: then it starts from the usual folder.
    final answers = await Directory(settings.recordingsDir ?? _defaultDirectory)
        .create(recursive: true)
        .then((_) => true, onError: (_) => true)
        .timeout(_patience, onTimeout: () => false);
    _http.listen((r) => unawaited(_serve(r)), onError: (_) {});
    _recorder = Recorder(
      defaultDirectory: _defaultDirectory,
      directory: settings.recordingsDir,
      indexFile: '$_root${Platform.pathSeparator}recordings.json',
      streamUrl: (id) => Uri.parse(_urlOf(id)),
      versions: (id, _) => [
        if (index[id] case final c?)
          for (final v in _recordFrom(c))
            (id: v.id, playlist: (v.chosen ?? v.node.primary).source.name),
      ],
      log: debugPrint,
      titleFor: _titleFor,
      free: _free,
      checkEvery: checkEvery,
      offMessage: tr('Palinsestra was closed', 'Palinsestra era chiusa'),
      onChange: _changed,
      ready: () => library.library != null,
      mayCheck: (id) =>
          library.library != null &&
          !(watching?.call() ?? false) &&
          _hub.active.every(
            (s) => s.channelId.split('~').first == id.split('~').first,
          ),
    );
    _auto = AutoRecorder(
      backend: library.backend,
      recorder: _recorder,
      index: () => library.library == null ? null : index,
      file: File('$_root${Platform.pathSeparator}record-rules.json'),
      log: debugPrint,
      problemOf: (c, _) => _problemOf(c),
      sourceOf: (c, _) => _recordFrom(c).firstOrNull ?? c,
    );
    _applySettings();
    settings.addListener(_applySettings);
    library.addListener(_onLibrary);
    if (!answers) _recorder.directory = _defaultDirectory;
    _recorder.start();
    _applySettings();
    _auto.start();
  }

  void _applySettings() => _recorder
    ..directory = settings.recordingsDir ?? _defaultDirectory
    ..minFree = settings.minFreeGb * 1000 * 1000 * 1000
    ..before = Duration(minutes: settings.marginBefore)
    ..after = Duration(minutes: settings.marginAfter);

  void _onLibrary() {
    // The rules wait for the channels.
    if (library.library != null && !identical(library.library, _indexed)) {
      index;
      unawaited(_auto.run());
    }
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  /// Channels with the identifiers used by the recordings.
  ChannelIndex get index {
    final now = library.library;
    if (now != null && !identical(now, _indexed)) {
      _indexed = now;
      _index = ChannelIndex.of(now);
    }
    return _index;
  }

  ServedChannel? channelOf(ChannelNode node) =>
      index.channels.where((c) => c.node.key == node.key).firstOrNull;

  /// The channel of a recording, if it is still in the playlists.
  ChannelNode? nodeOf(Recording r) => index[r.channelId]?.node;

  String get directory => _recorder.directory;
  String get standardDirectory => _defaultDirectory;
  Future<int?> freeBytes() => _free(directory);

  List<Recording> get all => _recorder.all;
  List<RecordRule> get rules => _auto.rules;
  File? fileOf(Recording r) => _recorder.fileOf(r);
  int sizeOf(Recording r) => _recorder.sizeOf(r);

  /// Pause and resume: the paused stretch does not end up in the file.
  void setPaused(Recording r, bool on) => _recorder.setPaused(r, on);

  /// It is recording something right now.
  bool get active => all.any((r) => r.state == RecordingState.recording);

  /// Recording in progress of [node].
  Recording? recordingOf(ChannelNode node) {
    final running = all.where((r) => r.state == RecordingState.recording);
    if (running.isEmpty) return null;
    final id = channelOf(node)?.id;
    return running.where((r) => r.channelId == id).firstOrNull;
  }

  /// True if the app can record this channel (http, WorldLiveTV).
  bool canRecord(ChannelNode node) => recordingProblem(node) == null;

  /// The channel and its other versions, the open ones first.
  List<ServedChannel> _recordFrom(ServedChannel c) =>
      StreamHub.isFile(c.node.primary)
      ? const []
      : index.forRecording(c, _hub.resolver, sees: _unlocked);

  bool _unlocked(ServedChannel c) => !(locked?.call(c.node) ?? false);

  String? _problemOf(ServedChannel c) => StreamHub.isFile(c.node.primary)
      ? ServedChannel.notRecordedLink
      : index.recordingProblem(c, _hub.resolver, sees: _unlocked);

  /// Where to watch [node] from while it is being recorded (`null` = as
  /// always, also if the recording is taken from another playlist).
  String? relayUrl(ChannelNode node) {
    final r = recordingOf(node);
    return r == null || r.via != null ? null : _urlOf(r.channelId);
  }

  String _urlOf(String id) =>
      'http://127.0.0.1:${_http.port}/stream/$id?k=$_key';

  /// Why recording is not possible now (`null` = it is).
  Future<String?> spaceProblem() async {
    final folder = directory;
    try {
      await onDisk(
        folder,
        () => Directory(folder).create(recursive: true),
        limit: const Duration(seconds: 5),
      );
    } on FileSystemException catch (e) {
      // Off, or not to be written in: said now, not at the time of recording.
      return [e.message, e.osError?.message, folder].nonNulls.join(' · ');
    }
    return _recorder.spaceProblem();
  }

  /// Records [node] from [start] (or from now) to [stop]. Without [title] the
  /// guide's is used.
  Future<Recording> record(
    ChannelNode node, {
    DateTime? start,
    required DateTime stop,
    String? title,
  }) {
    final c = channelOf(node);
    if (c == null) {
      throw StateError(tr('unknown channel', 'canale sconosciuto'));
    }
    return _recorder.add(
      channelId: c.id,
      channel: node.name,
      start: start ?? DateTime.now(),
      stop: stop,
      title: title == null || title.trim().isEmpty ? null : title.trim(),
    );
  }

  Future<Recording> recordProgramme(
    ChannelNode node,
    EpgProgramme p, {
    required DateTime now,
  }) => record(
    node,
    title: AutoRecorder.titleOf(p),
    start: p.start.isAfter(now) ? p.start : now,
    stop: programmeEnd(p),
  );

  /// Recording, scheduled or in progress, of exactly [p] on [node].
  Recording? find(ChannelNode node, EpgProgramme p) {
    final id = channelOf(node)?.id;
    const close = Duration(minutes: 1);
    return all
        .where(
          (r) =>
              r.channelId == id &&
              r.state.index < RecordingState.done.index &&
              r.stop.difference(programmeEnd(p)).abs() <= close &&
              (r.start.difference(p.start).abs() <= close ||
                  r.start.isAfter(p.start)),
        )
        .firstOrNull;
  }

  /// Warning if another channel is also being recorded between [from] and [to]:
  /// it takes several connections at once, and many subscriptions give only
  /// one.
  String? conflict(ChannelNode node, DateTime from, DateTime to) {
    final id = channelOf(node)?.id;
    final other = all
        .where(
          (r) =>
              r.channelId != id &&
              r.state.index < RecordingState.done.index &&
              r.start.isBefore(to) &&
              r.stop.isAfter(from),
        )
        .firstOrNull;
    return other == null
        ? null
        : tr(
            'At the same time “${other.title}” on ${other.channel} is being '
                'recorded too: two connections together are needed',
            'Alla stessa ora registro anche "${other.title}" su '
                '${other.channel}: servono due collegamenti insieme',
          );
  }

  Future<void> stop(Recording r) => _recorder.stop(r);

  /// Cancels or deletes, file included. It can fail if the file is open
  /// (Windows does not delete a file in use).
  Future<void> remove(Recording r) => _recorder.remove(r);

  Future<void> saveRule(RecordRule rule) async {
    await _auto.save(rule);
    _changed();
  }

  Future<void> removeRule(String id) async {
    await _auto.remove(id);
    _changed();
  }

  Future<List<FoundProgramme>> preview(
    RecordRule rule, {
    Map<String, String>? blocked,
  }) => _auto.preview(rule, blocked: blocked);

  /// Episodes a rule took so far, and programmes it left out at the last
  /// round because the provider had no free connection.
  int madeBy(String rule) => _auto.madeBy(rule);
  int skippedBy(String rule) => _auto.skippedBy(rule);

  /// Channels a rule cannot record (DRM, YouTube…): name and reason.
  Map<String, String> blockedBy(String rule) => _auto.blockedBy(rule);

  /// Why the app cannot record this channel (`null` = it can).
  String? recordingProblem(ChannelNode node) => switch (channelOf(node)) {
    final c? => _problemOf(c),
    null => ServedChannel.notRecordedLink,
  };

  /// The rules as the text of a file, the same the server writes and reads.
  String exportRules() =>
      const JsonEncoder.withIndent('  ').convert(_auto.export(_auto.rules));

  /// Adds the rules of an exported file; channels this library does not
  /// have are left out of the rule. Throws [FormatException].
  Future<int> importRules(String text) async {
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw FormatException(
        tr(
          'Not a Palinsestra rules file',
          'Non è un file di regole di Palinsestra',
        ),
      );
    }
    final n = await _auto.import(
      data,
      check: (r) {
        final known = [for (final id in r.channelIds) ?index[id]];
        // A rule for channels that are all missing would record everywhere.
        if (known.isEmpty && r.channelIds.isNotEmpty && r.groups.isEmpty) {
          throw FormatException(
            tr(
              'The rule “${r.name}” is for channels that are not here',
              'La regola «${r.name}» è per canali che qui non ci sono',
            ),
          );
        }
        return RecordRule.fromJson({
          ...r.toJson(),
          'channelIds': [for (final c in known) c.id],
          'channelNames': [for (final c in known) c.node.name],
        });
      },
    );
    notifyListeners();
    return n;
  }

  static const recordingSource = 'local-recordings';

  /// The recording as a "channel" to watch in the player.
  ChannelNode asChannel(Recording r) {
    final title = r.title.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final path = fileOf(r)!.path;
    final library = const LibraryBuilder(LibraryRules()).build([
      LoadedPlaylist(
        PlaylistSource(
          id: recordingSource,
          name: tr('Recordings', 'Registrazioni'),
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString(
          '#EXTM3U\n#EXTINF:1 tvg-id="${ServerRecorder.keyOf(r.id)}",$title\n'
          '$path\n',
        ),
      ),
    ]);
    final node = library.root.allChannels.first;
    recordedFrom[node] = nodeOf(r)?.key;
    return node;
  }

  Future<String?> _titleFor(String id, DateTime from, DateTime to) async {
    final v = index[id]?.node.primary;
    final key = v == null ? null : epgKeyOf(v);
    if (key == null) return null;
    final found = await library.backend.programmes([key], from, to);
    // The programme that takes up the longest part.
    Duration share(EpgProgramme p) {
      final a = p.start.isAfter(from) ? p.start : from;
      final end = programmeEnd(p);
      return (end.isBefore(to) ? end : to).difference(a);
    }

    final list = found[key] ?? const <EpgProgramme>[];
    if (list.isEmpty) return null;
    return AutoRecorder.titleOf(
      list.reduce((a, b) => share(b) > share(a) ? b : a),
    );
  }

  Future<void> _serve(HttpRequest req) async {
    final res = req.response;
    try {
      final path = req.uri.pathSegments;
      final query = 'k=$_key';
      if (req.uri.queryParameters['k'] == _key) {
        if (path case ['stream', final id]) {
          if (index[id] case final channel?) {
            return await _hub.serve(req, channel, query: query);
          }
        } else if (path case ['stream', final id, final part]) {
          return await _hub.servePart(req, id, part, query: query);
        }
      }
      res.statusCode = HttpStatus.notFound;
      await res.close();
    } on StreamUnavailable catch (e) {
      try {
        res
          ..statusCode = HttpStatus.badGateway
          ..write(
            jsonEncode({
              'message': e.message,
              if (e.protected) 'protected': true,
            }),
          );
        await res.close();
      } on Object {
        // The player has already left.
      }
    } on Object {
      try {
        await res.close();
      } on Object {
        // Same here.
      }
    }
  }

  /// Exit from the app: whatever is in progress resumes at the next start, if
  /// its time has not passed.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    settings.removeListener(_applySettings);
    library.removeListener(_onLibrary);
    await _auto.close();
    await _recorder.close();
    await _hub.close();
    await _http.close(force: true);
  }
}
