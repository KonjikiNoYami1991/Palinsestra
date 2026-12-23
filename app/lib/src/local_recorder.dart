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

import 'library_controller.dart';
import 'server_recorder.dart' show programmeEnd;
import 'settings.dart';

/// Registra sul computer, senza server: stesso motore di Palinsestra Server.
///
/// I canali passano da un indirizzo raggiungibile solo da questo computer:
/// chi guarda e chi registra lo stesso canale usano così **un solo**
/// collegamento verso la sorgente (vedi [relayUrl]). Si registra solo con
/// l'app aperta.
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

  /// [root] è la cartella dei dati (elenco e regole); [directory] quella
  /// predefinita dei file.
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
    out._begin(checkEvery);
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
  final _key = base64Url.encode([
    for (var i = 0, r = Random.secure(); i < 24; i++) r.nextInt(256),
  ]);

  /// Controllo parentale: `false` = non si registra né si guarda.
  Future<bool> Function(ChannelNode channel)? allowed;

  /// Chiede conferma per uscire mentre si registra.
  Future<bool> Function()? confirmExit;

  ChannelLibrary? _indexed;
  ChannelIndex _index = ChannelIndex.empty;
  bool _closed = false;

  /// Cartella Video del sistema, con dentro `Palinsestra`.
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
        // xdg-user-dir assente: va bene ~/Videos.
      }
    }
    return '$videos${sep}Palinsestra';
  }

  void _begin(Duration checkEvery) {
    _http.listen((r) => unawaited(_serve(r)), onError: (_) {});
    _recorder = Recorder(
      defaultDirectory: _defaultDirectory,
      directory: settings.recordingsDir,
      indexFile: '$_root${Platform.pathSeparator}recordings.json',
      streamUrl: (id) => Uri.parse(_urlOf(id)),
      log: debugPrint,
      titleFor: _titleFor,
      free: _free,
      checkEvery: checkEvery,
      offMessage: 'Palinsestra era chiusa',
      onChange: _changed,
    );
    _auto = AutoRecorder(
      backend: library.backend,
      recorder: _recorder,
      index: () => library.library == null ? null : index,
      file: File('$_root${Platform.pathSeparator}record-rules.json'),
      log: debugPrint,
    );
    _applySettings();
    settings.addListener(_applySettings);
    library.addListener(_onLibrary);
    _recorder.start();
    _auto.start();
  }

  void _applySettings() => _recorder
    ..directory = settings.recordingsDir ?? _defaultDirectory
    ..minFree = settings.minFreeGb * 1000 * 1000 * 1000
    ..before = Duration(minutes: settings.marginBefore)
    ..after = Duration(minutes: settings.marginAfter);

  void _onLibrary() {
    // Le regole aspettano i canali.
    if (library.library != null && !identical(library.library, _indexed)) {
      index;
      unawaited(_auto.run());
    }
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  /// Canali con gli identificativi usati dalle registrazioni.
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

  /// Il canale di una registrazione, se è ancora nelle playlist.
  ChannelNode? nodeOf(Recording r) => index[r.channelId]?.node;

  String get directory => _recorder.directory;
  String get standardDirectory => _defaultDirectory;
  Future<int?> freeBytes() => _free(directory);

  List<Recording> get all => _recorder.all;
  List<RecordRule> get rules => _auto.rules;
  File? fileOf(Recording r) => _recorder.fileOf(r);
  int sizeOf(Recording r) => _recorder.sizeOf(r);

  /// Pausa e ripresa: il tratto in pausa non finisce nel file.
  void setPaused(Recording r, bool on) => _recorder.setPaused(r, on);

  /// Sta registrando qualcosa adesso.
  bool get active => all.any((r) => r.state == RecordingState.recording);

  /// Registrazione in corso di [node].
  Recording? recordingOf(ChannelNode node) {
    final running = all.where((r) => r.state == RecordingState.recording);
    if (running.isEmpty) return null;
    final id = channelOf(node)?.id;
    return running.where((r) => r.channelId == id).firstOrNull;
  }

  /// Vero se l'app sa registrare questo canale (http, WorldLiveTV).
  bool canRecord(ChannelNode node) =>
      !StreamHub.isFile(node.primary) &&
      (channelOf(node)?.relayable(_hub.resolver).isNotEmpty ?? false);

  /// Da dove guardare [node] mentre lo si registra (`null` = come sempre).
  String? relayUrl(ChannelNode node) {
    final r = recordingOf(node);
    return r == null ? null : _urlOf(r.channelId);
  }

  String _urlOf(String id) =>
      'http://127.0.0.1:${_http.port}/stream/$id?k=$_key';

  /// Perché ora non si può registrare (`null` = si può).
  Future<String?> spaceProblem() async {
    Directory(directory).createSync(recursive: true);
    return _recorder.spaceProblem();
  }

  /// Registra [node] da [start] (o da adesso) a [stop]. Senza [title] si usa
  /// quello della guida.
  Future<Recording> record(
    ChannelNode node, {
    DateTime? start,
    required DateTime stop,
    String? title,
  }) {
    final c = channelOf(node);
    if (c == null) throw StateError('canale sconosciuto');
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

  /// Registrazione, in programma o in corso, proprio di [p] su [node].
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

  /// Avviso se tra [from] e [to] si registra anche un altro canale: servono
  /// più collegamenti insieme, e molti abbonamenti ne danno uno solo.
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
        : 'Alla stessa ora registro anche "${other.title}" su '
              '${other.channel}: servono due collegamenti insieme';
  }

  Future<void> stop(Recording r) => _recorder.stop(r);

  /// Annulla o elimina, file compreso. Può fallire se il file è aperto (su
  /// Windows non si elimina un file in uso).
  Future<void> remove(Recording r) => _recorder.remove(r);

  Future<void> saveRule(RecordRule rule) async {
    await _auto.save(rule);
    _changed();
  }

  Future<void> removeRule(String id) async {
    await _auto.remove(id);
    _changed();
  }

  Future<List<FoundProgramme>> preview(RecordRule rule) => _auto.preview(rule);

  static const recordingSource = 'local-recordings';

  /// La registrazione come "canale" da guardare nel player.
  ChannelNode asChannel(Recording r) {
    final title = r.title.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final path = fileOf(r)!.path;
    final library = LibraryBuilder(const LibraryRules()).build([
      LoadedPlaylist(
        const PlaylistSource(
          id: recordingSource,
          name: 'Registrazioni',
          kind: SourceKind.file,
          location: '',
        ),
        M3uDocument.parseString('#EXTM3U\n#EXTINF:1,$title\n$path\n'),
      ),
    ]);
    return library.root.allChannels.first;
  }

  Future<String?> _titleFor(String id, DateTime from, DateTime to) async {
    final v = index[id]?.node.primary;
    final key = v == null ? null : epgKeyOf(v);
    if (key == null) return null;
    final found = await library.backend.programmes([key], from, to);
    // La trasmissione che occupa la parte più lunga.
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
          ..write(jsonEncode({'message': e.message}));
        await res.close();
      } on Object {
        // Il player se n'è già andato.
      }
    } on Object {
      try {
        await res.close();
      } on Object {
        // Idem.
      }
    }
  }

  /// Uscita dall'app: ciò che è in corso riprende alla prossima apertura, se
  /// l'orario non è passato.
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
