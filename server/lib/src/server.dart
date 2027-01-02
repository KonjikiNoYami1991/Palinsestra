// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart' show Pace, isDiskFull, onDisk;

import 'access.dart';
import 'backup.dart';
import 'config.dart';
import 'convert.dart';
import 'devices.dart';
import 'films.dart';
import 'hls_js.dart';
import 'protected.dart';
import 'shaka_js.dart';
import 'json_file.dart';
import 'json_pieces.dart';
import 'lists.dart';
import 'mpegts_js.dart';
import 'parental.dart';
import 'settings.dart';
import 'shared_state.dart';
import 'tidy.dart';
import 'tv.dart';
import 'tv_page.dart';
import 'updates.dart';
import 'users.dart';
import 'vault.dart';
import 'viewing.dart';
import 'vpn_keys.dart';
import 'web_page.dart';
import 'youtube.dart';

/// Error to send to the client as JSON.
final class ApiError implements Exception {
  const ApiError(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;
}

/// The server: API, playlist, guide, streams and administration page.
final class PalinsestraServer {
  PalinsestraServer._(
    this.config,
    this.tokens,
    this.backend,
    this.hub,
    this.settings,
    this.users,
    this.backup,
    this.vpn,
    this._http,
    this._log,
    this._free,
    this._deviceKeys,
    this._syncEvery,
    this._vpnHelper,
  );

  /// Starts the server. It answers right away; the playlists load in the
  /// meantime.
  static Future<PalinsestraServer> start(
    ServerConfig config, {
    required Backend backend,
    required AccessTokens tokens,
    StreamHub? hub,
    SecretStore? vpnKeys,
    String? vpnHelper,
    SecretStore? deviceKeys,
    Duration syncEvery = const Duration(seconds: 15),
    Future<int?> Function(String directory) free = freeSpace,
    void Function(String message) log = print,
  }) async {
    try {
      Directory(config.playlistDir).createSync(recursive: true);
    } on FileSystemException {
      // A disconnected or read-only disk must not prevent the start.
      log(
        tr(
          'The playlist folder cannot be reached',
          'La cartella delle playlist non è raggiungibile',
        ),
      );
    }
    final root = config.dataDir.root;
    final settings = ServerSettings.load(
      config,
      File('$root/settings.json'),
      log,
    );
    ProtectionMemory.current = ProtectionMemory(File('$root/protection.json'));
    final server = PalinsestraServer._(
      config,
      tokens,
      backend,
      hub ?? StreamHub(),
      settings,
      ServerUsers.load(File('$root/users.json'), log),
      BackupJob(
        backend,
        directory: config.backupDir,
        every: Duration(hours: settings.backupHours),
        keep: settings.backupKeep,
        log: log,
      ),
      VpnService(
        File('$root/vpn.json'),
        secrets: vpnKeys ?? FileSecretStore.beside(root),
        apply: backend.setRoutes,
        helper: vpnHelper,
        // `no_proxy` only fools mpv, which is not here.
        environment: const {},
        log: log,
      ),
      await HttpServer.bind(config.host, config.port),
      log,
      free,
      deviceKeys ?? FileSecretStore(File('$root/${DeviceKeys.fileName}')),
      syncEvery,
      vpnHelper,
    );
    server._updates = backend.libraryUpdates.listen(server._apply);
    server._http.listen(
      (r) => withLanguage(
        acceptedLanguage(r.headers.value(HttpHeaders.acceptLanguageHeader)),
        () => unawaited(server._handle(r)),
      ),
      onError: (Object e) => log(tr('Network error: $e', 'Errore di rete: $e')),
    );
    server.ready = server._load();
    unawaited(server.ready.then((_) => server.devices.start()));
    server.backup.start();
    server.updates.start();
    server.films.start();
    unawaited(server.ready.then((_) => server._checkFilms()));
    server.recorder.start();
    // The rules wait for the library: the channels' identifiers.
    server.auto.start();
    unawaited(server.ready.then((_) => server.auto.run()));
    return server;
  }

  final ServerConfig config;
  final AccessTokens tokens;
  final Backend backend;
  final StreamHub hub;
  final ServerSettings settings;
  final ServerUsers users;
  final BackupJob backup;

  /// The server's VPNs, the same as the app's: they apply to what the server
  /// downloads and relays, hence to every device that links to it.
  final VpnService vpn;
  late final CountryRescue _rescue = CountryRescue(vpn, resolver: hub.resolver);
  late final Recorder recorder = Recorder(
    defaultDirectory: config.recordingsDir,
    directory: settings.recordingsDir,
    indexFile: '${config.dataDir.root}/recordings.json',
    log: _log,
    titleFor: _titleFor,
    minFree: settings.minFreeGb * 1000000000,
    before: Duration(minutes: settings.marginBefore),
    after: Duration(minutes: settings.marginAfter),
    free: _free,
    // The server's own key: a recording scheduled with the PIN does not need it
    // again when it begins.
    streamUrl: (id) =>
        _self.replace(path: '/stream/$id', query: 'token=$_inside'),
    mayCheck: _mayCheck,
    versions: (id, owner) => [
      if (_index?[id] case final c?)
        for (final v in _recordFrom(c, owner))
          (id: v.id, playlist: (v.chosen ?? v.node.primary).source.name),
    ],
    ready: () => _index != null,
  );

  late final RecordingAlerts recordingAlerts = RecordingAlerts(
    recorder,
    File('${config.dataDir.root}/alerts-seen.json'),
  );

  /// A channel is looked at only if nothing else is open: many subscriptions
  /// give a single connection.
  bool _mayCheck(String id) =>
      _index != null &&
      hub.active.every(
        (s) => s.channelId.split('~').first == id.split('~').first,
      );

  /// Where [c] can be recorded from, among what the user [owner] sees (`null` =
  /// everything).
  List<ServedChannel> _recordFrom(ServedChannel c, String? owner) =>
      _index!.forRecording(c, hub.resolver, sees: _seenBy(owner));

  bool Function(ServedChannel c)? _seenBy(String? owner) {
    if (owner == null) return null;
    final user = users.all.where((u) => u.id == owner).firstOrNull;
    return user?.sees ?? (_) => false;
  }

  /// Name of the playlist a protected channel is recorded from, for the pages.
  String? _openVersion(ServedChannel c, String? owner) {
    if (c.protection == Protection.free) return null;
    final v = _recordFrom(c, owner).firstOrNull;
    return v == null || v.id == c.id || v.protection != Protection.free
        ? null
        : (v.chosen ?? v.node.primary).source.name;
  }

  late final SharedStates shared = SharedStates(
    Directory('${config.dataDir.root}/sync'),
    _log,
  );
  late final AutoRecorder auto = AutoRecorder(
    backend: backend,
    recorder: recorder,
    index: () => _index,
    file: File('${config.dataDir.root}/record-rules.json'),
    log: _log,
    problemOf: (c, rule) =>
        rule.withoutPin &&
            parental.enabled &&
            parental.on(lists.library).locks(c.node.key)
        ? _locked.message
        : _index!.recordingProblem(c, hub.resolver, sees: _seenBy(rule.owner)),
    sourceOf: (c, owner) => _recordFrom(c, owner).firstOrNull ?? c,
  );
  late final ViewingStates viewing = ViewingStates(
    Directory('${config.dataDir.root}/sync'),
    _log,
  );
  late final Films films = Films(
    backend,
    File('${config.dataDir.root}/film-sources.json'),
    _log,
  );
  late final ServerParental parental = ServerParental(
    File('${config.dataDir.root}/parental.json'),
    _log,
    changed: _cutBlocked,
  );
  late final ServerLists lists = ServerLists(
    backend,
    File('${config.dataDir.root}/lists.json'),
    _log,
    apply: _apply,
    changed: _reindex,
    sourcesChanged: _checkFilms,
  );
  late final ServerDevices devices = ServerDevices(
    lists,
    root: config.dataDir.root,
    keys: _deviceKeys,
    log: _log,
    every: _syncEvery,
  );

  /// Installed version, new versions and request to update.
  late final ServerUpdates updates = ServerUpdates(
    install: config.installFile == null
        ? null
        : ServerInstall.read(File(config.installFile!)),
    request: File('${config.dataDir.root}/update-request'),
    jobDir: Directory(config.updateDir),
    hours: () => settings.updateHours,
    log: _log,
  );

  /// Puts Palinsestra on TVs and offers it to phones for download.
  late final TvInstaller installer = TvInstaller(
    folder: Directory('${config.dataDir.root}/installers'),
    helper: _vpnHelper,
    log: _log,
  );
  Timer? _installerIdle;

  /// Prepares for browsers the streams they cannot read on their own.
  late final Converter converter = Converter(
    folder: Directory('${config.dataDir.cache}/web'),
    local: (path) => _self.resolve(
      path.contains('{token}')
          ? path.replaceFirst('{token}', _inside)
          : '$path${path.contains('?') ? '&' : '?'}token=$_inside',
    ),
    maxVideo: () => settings.maxConversions,
    log: _log,
  );

  /// Key of ffmpeg and of the recorder, which read from the server itself: it
  /// lives only in memory, so a real token never appears in the process list.
  final _inside = newToken();
  final _listsPage = ListsPageTokens();
  final pairing = TvPairing();
  late final protected = ProtectedViewing(
    throughVpn: (route) => vpn.enabled && vpn.profileOf(route) != null,
  );
  final HttpServer _http;
  final void Function(String message) _log;
  final Future<int?> Function(String directory) _free;
  final SecretStore _deviceKeys;
  final Duration _syncEvery;
  final String? _vpnHelper;
  final _started = DateTime.now();
  late final StreamSubscription<LibraryUpdate> _updates;

  /// The first load of the playlists is finished.
  late final Future<void> ready;

  /// `null` until the library is ready: better to say "retry" than to give a
  /// player an empty playlist.
  ChannelIndex? _index;
  LibraryUpdate? _latest;
  GroupNode? _tree;

  int get port => _http.port;

  /// The server as seen from this machine.
  Uri get _self => Uri(
    scheme: 'http',
    host: switch (_http.address.address) {
      '0.0.0.0' => '127.0.0.1',
      '::' => '::1',
      final address => address,
    },
    port: port,
    path: '/',
  );

  Future<void> _load() async {
    try {
      // Before any download: everyone must know which way to go.
      await vpn.start();
      _apply(await backend.start());
      _log(
        tr(
          'Library ready: ${_index?.channels.length ?? 0} channels',
          'Libreria pronta: ${_index?.channels.length ?? 0} canali',
        ),
      );
    } on Object catch (e) {
      _log(
        tr(
          'Loading the library failed: $e',
          'Caricamento della libreria non riuscito: $e',
        ),
      );
    }
  }

  late final tidy = Tidy(backend, _apply);

  void _apply(LibraryUpdate u) {
    if (_latest case final old? when u.seq <= old.seq) return;
    _latest = u;
    lists.take(u);
    _reindex(fresh: u.library != null);
  }

  /// The library, the order of the groups or the numbers have changed.
  void _reindex({bool fresh = true}) {
    if (lists.library case final library? when fresh) {
      final index = ChannelIndex.of(
        library,
        groupOrder: lists.groupOrder,
        numbers: ChannelNumbers(lists.numbers),
      );
      // First: nobody must see, even for a moment, what is hidden from them.
      users.follow(index.groups);
      _index = index;
      _tree = library.root;
      auto.followGroups();
      if (hub.resolver case final WltvCatalog component) {
        unawaited(
          ProtectionMemory.current
              .prepare(library, component)
              .onError<WltvException>((_, _) {}),
        );
      }
    }
    devices.sync.libraryChanged();
  }

  /// Sources changed: films and series follow, without making anyone wait.
  void _checkFilms({String? force}) => unawaited(
    films
        .check(force: force)
        .onError<Object>(
          (e, _) => _log(
            tr(
              'Films and series: ${e.runtimeType}',
              'Film e serie: ${e.runtimeType}',
            ),
          ),
        ),
  );

  Future<void> close() async {
    backup.stop();
    parental.close();
    updates.close();
    await devices.close();
    _installerIdle?.cancel();
    await installer.close();
    films.close();
    await converter.close();
    await auto.close();
    await recorder.close();
    protected.close();
    await hub.close();
    await vpn.close();
    await _http.close(force: true);
    await _updates.cancel();
    await backend.close();
  }

  // ---------------------------------------------------------------- requests

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer');
    try {
      await _route(req);
    } on ApiError catch (e) {
      await _error(res, e.status, e.code, e.message);
    } on RemoteRefused catch (e) {
      await _error(res, 400, 'refused', e.message);
    } on DeviceException catch (e) {
      await _error(res, HttpStatus.badGateway, 'device', e.message);
    } on StreamUnavailable catch (e) {
      await _error(
        res,
        HttpStatus.badGateway,
        'stream',
        e.message,
        official: e.official,
        protected: e.protected,
        link: e.link,
      );
    } on ConversionException catch (e) {
      res.statusCode = HttpStatus.badGateway;
      await _json(res, {
        'error': e.code,
        'message': e.message,
        'official': ?e.official,
      });
    } on XtreamException catch (e) {
      await _error(res, HttpStatus.badGateway, 'catalogue', e.message);
    } on WltvException catch (e) {
      await _error(res, HttpStatus.badGateway, 'worldlive', e.message);
    } on PinRefused catch (e) {
      await _refusedPin(res, e);
    } on VaultReadOnlyException catch (e) {
      await _error(res, HttpStatus.conflict, 'credentials', '$e');
    } on Object catch (e) {
      if (e is FileSystemException && isDiskFull(e)) {
        _log(
          tr(
            'Disk full: a ${req.method} request was not saved',
            'Disco pieno: una richiesta ${req.method} non è stata salvata',
          ),
        );
        await _error(
          res,
          HttpStatus.insufficientStorage,
          'disk_full',
          tr(
            'The server\'s disk is full: free some space and try again',
            'Il disco del server è pieno: libera un po\' di spazio e riprova',
          ),
        );
        return;
      }
      // Only the type: the text could contain addresses.
      _log(
        tr(
          'Internal error on ${req.method}: ${e.runtimeType}',
          'Errore interno su ${req.method}: ${e.runtimeType}',
        ),
      );
      await _error(
        res,
        500,
        'internal',
        tr('Internal server error', 'Errore interno del server'),
      );
    }
  }

  Future<void> _error(
    HttpResponse res,
    int status,
    String code,
    String message, {
    OfficialVideo? official,
    bool protected = false,
    String? link,
  }) async {
    try {
      res.statusCode = status;
      if (status == HttpStatus.unauthorized) {
        res.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
      }
      if (status == HttpStatus.serviceUnavailable) {
        res.headers.set(HttpHeaders.retryAfterHeader, '10');
      }
      await _json(res, {
        'error': code,
        'message': message,
        'official': ?official?.toLink(),
        if (protected) 'protected': true,
        'link': ?link,
      });
    } on Object {
      // Response already begun: all that can be done is close.
      await res.close().then<void>((_) {}, onError: (_) {});
    }
  }

  Future<void> _json(HttpResponse res, Object? data) async =>
      _jsonBytes(res, await jsonInPieces(data));

  Future<void> _jsonBytes(HttpResponse res, List<int> bytes) {
    res.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    res
      ..contentLength = bytes.length
      ..add(bytes);
    return res.close();
  }

  Future<void> _route(HttpRequest req) async {
    final from = req.connectionInfo?.remoteAddress;
    if (!config.allowRemote && (from == null || !isLocalNetwork(from))) {
      throw ApiError(
        HttpStatus.forbidden,
        'not_local',
        tr(
          'The server accepts only the local network',
          'Il server accetta solo la rete locale',
        ),
      );
    }
    final List<String> path;
    try {
      path = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
    } on FormatException {
      throw ApiError(
        400,
        'invalid',
        tr('Invalid address', 'Indirizzo non valido'),
      );
    }
    switch (path) {
      case []:
        // The official players, and only those, can be shown inside the page.
        return _asset(
          req,
          'text/html',
          webHtml,
          policy: '$_tvPolicy; $_officialPlayers',
        );
      case ['web', ...final rest]:
        return _web(req, rest);
      case ['admin']:
        if (req.uri.path.endsWith('/')) {
          return req.response.redirect(Uri(path: '../admin'));
        }
        return _asset(
          req,
          'text/html',
          adminHtml,
          policy: '$_adminPolicy; img-src data:',
        );
      // It is downloaded by phones and TVs, which have no access keys.
      case ['installa', ...final rest]:
        if (rest.isEmpty && !req.uri.path.endsWith('/')) {
          return req.response.redirect(Uri(path: 'installa/'));
        }
        await _useInstaller();
        if (!await DownloadPage.serve(req, rest, installer.packages)) {
          throw _notFound;
        }
        return;
      case ['admin.css']:
        return _asset(req, 'text/css', adminCss);
      case ['admin.js']:
        return _asset(req, 'text/javascript', adminJs);
      case ['tidy.js']:
        return _asset(req, 'text/javascript', tidyJs);
      case ['lists', ...final rest]:
        return _lists(req, rest);
      case ['tv']:
        if (req.uri.path.endsWith('/')) {
          // The page's addresses are relative to "/tv".
          return req.response.redirect(Uri(path: '../tv'));
        }
        return _asset(
          req,
          'text/html',
          tvHtml,
          policy: '$_tvPolicy; $_officialPlayers',
        );
      case ['tv', 'tv.css']:
        return _asset(req, 'text/css', tvCss);
      case ['tv', 'tv.js']:
        return _asset(req, 'text/javascript', tvJs);
      case ['tv', 'rules.js']:
        return _asset(req, 'text/javascript', tvRulesJs);
      case ['tv', 'extra.js']:
        return _asset(req, 'text/javascript', tvExtraJs);
      case ['tv', 'probe.js']:
        return _asset(req, 'text/javascript', tvProbeJs);
      case ['tv', 'qr.js']:
        return _asset(req, 'text/javascript', tvQrJs);
      case ['tv', 'info.js']:
        return _asset(req, 'text/javascript', tvInfoJs);
      case ['tv', 'saver.js']:
        return _asset(req, 'text/javascript', tvSaverJs);
      case ['tv', 'parental.js']:
        return _asset(req, 'text/javascript', tvParentalJs);
      case ['tv', 'keys.js']:
        return _asset(req, 'text/javascript', tvKeysJs);
      case ['tv', 'playback.js']:
        return _asset(req, 'text/javascript', tvPlaybackJs);
      case ['tv', 'official.js']:
        return _asset(req, 'text/javascript', tvOfficialJs);
      case ['tv', 'youtube']:
        return _youtube(req);
      case ['tv', 'guide.js']:
        return _asset(req, 'text/javascript', tvGuideJs);
      case ['tv', 'mpegts.js']:
        return _library64(req, mpegtsJsGz);
      case ['tv', 'shaka.js']:
        return _library64(req, shakaJsGz);
      case ['tv', 'pair']:
        _allow(req, const {'POST'});
        final (:code, :key) = pairing.begin();
        return _json(req.response, {'code': code, 'key': key});
      case ['tv', 'pair', final key]:
        _allow(req, const {'GET'});
        final found = pairing.collect(key) ?? (throw _notFound);
        return _json(req.response, {
          'token': found.token,
          'control': ?found.control,
        });
      case ['tv', 'channels']:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _jsonBytes(
          req.response,
          await _tvChannelList(
            viewer,
            all: req.uri.queryParameters['all'] == '1',
            drm: req.uri.queryParameters['drm'] == '1',
          ),
        );
      case ['tv', 'now']:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(req.response, await _tvNow(req, viewer));
      case ['tv', 'guide-state']:
        _viewer(req);
        _allow(req, const {'GET'});
        final guides = await backend.guides();
        return _json(req.response, {
          'sources': guides.length,
          'loading':
              guides.isNotEmpty && guides.every((g) => g.importedAt == null) ||
              await backend.collectingLogos(),
          'logos': backend.logosVersion,
        });
      case ['tv', 'guide']:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(req.response, await _tvGuide(req, viewer));
      case ['tv', 'link']:
        return _channelLink(req, _viewer(req));
      case ['tv', 'vpn']:
        return _channelVpn(req, _viewer(req));
      case ['health']:
        _allow(req, const {'GET', 'HEAD'});
        // The TV app checks the address from another origin.
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        return _json(req.response, {'status': 'ok', 'ready': _index != null});
      case ['playlist.m3u' || 'playlist.m3u8']:
        return _playlist(req, _viewer(req));
      case ['epg.xml']:
        return _xmltv(req, _viewer(req), zipped: false);
      case ['epg.xml.gz']:
        return _xmltv(req, _viewer(req), zipped: true);
      case ['tv', 'protected', final id]:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(
          req.response,
          await protected.open(
            _open(viewer, id),
            hub.resolver,
            viewer: viewer.token,
          ),
        );
      case ['protected', final key, final what]:
        return _protected(req, _viewer(req), key, what);
      case ['stream' || 'replay' || 'movie' || 'series', ...]:
        // What a source sends may claim to be a page: opened by itself, its
        // scripts must not run as ours. Videos still play.
        req.response.headers.set(
          'Content-Security-Policy',
          "default-src 'none'; media-src 'self'; style-src 'unsafe-inline'; "
              "form-action 'none'",
        );
        return _video(req, path);
      case ['recordings', final id]:
        return _recordingFile(req, _viewer(req), id);
      case ['tv', 'recordings']:
        // Those who can only watch see only the finished ones.
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(req.response, [
          for (final r in _recordings(req, viewer))
            if (viewer.control || (r! as Map)['state'] == 'done') r,
        ]);
      case ['tv', 'films', ...final rest]:
        _allow(req, const {'GET'});
        return _films(req, _viewer(req), rest);
      case ['player_api.php']:
        return _xtream(req);
      case ['viewing']:
        return _viewing(req, _viewer(req));
      case ['sync']:
        return _sync(req, _viewer(req));
      // From the TV and the app: each only for what they can see.
      case ['v1', 'recordings' || 'rules' || 'alerts', ...]:
        final viewer = _viewer(req);
        if (!viewer.control) throw _denied;
        return _recordingApi(req, path.sublist(1), viewer);
      case ['v1', 'search']:
        _allow(req, const {'GET'});
        return _json(req.response, await _search(req, _viewer(req)));
      case ['v1', 'channels', final id, 'guide']:
        _allow(req, const {'GET'});
        return _json(req.response, await _guide(req, id, _viewer(req)));
      case ['parental', ...final rest]:
        return _parental(req, rest);
      case ['v1', 'parental']:
        return _manageParental(req);
      case ['v1', ...final rest]:
        _needAdmin(req);
        return _api(req, rest);
    }
    throw _notFound;
  }

  /// The `tv/remote/` page on the server's playlists: groups, order, LCN.
  Future<void> _lists(HttpRequest req, List<String> path) async {
    switch (path) {
      case []:
        if (!req.uri.path.endsWith('/')) {
          // The page's addresses are relative to "/lists/".
          return req.response.redirect(Uri(path: 'lists/'));
        }
        return _asset(req, 'text/html', remoteHtml);
      case ['remote.css']:
        return _asset(req, 'text/css', remoteCss);
      case ['remote.js']:
        return _asset(req, 'text/javascript', remoteJs);
      case ['login']:
        throw ApiError(
          400,
          'login',
          tr(
            'No code is needed here: go back to the server\'s page and open '
                '“Groups and order” again',
            'Qui non serve un codice: torna alla pagina del server e apri di '
                'nuovo «Gruppi e ordine»',
          ),
        );
      case ['api', final name]:
        final token = _headerToken(req);
        if (!_listsPage.accepts(token)) throw _denied;
        final manager = lists.manager;
        if (name == 'state') {
          _allow(req, const {'GET'});
          return _json(req.response, manager.state());
        }
        _allow(req, const {'POST'});
        final data = await _body(req, max: 4000000);
        if (name == 'leave') {
          _listsPage.revoke(token);
          return _json(req.response, const <String, Object?>{});
        }
        if (manager.read('/api/$name', data) case final found?) {
          return _json(req.response, await found);
        }
        final action = manager.action('/api/$name') ?? (throw _notFound);
        return _json(req.response, await manager.run(action, data));
    }
    throw _notFound;
  }

  /// Favourites and reminders shared among a viewer's devices: each user has
  /// their own, those with the common token share theirs.
  Future<void> _sync(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'PUT'});
    final owner = viewer.user?.id;
    if (req.method == 'PUT') {
      final body = await _body(req, max: 1024 * 1024);
      final rev = _typed<int>(body, 'rev') ?? 0;
      var state = _typed<Map<String, Object?>>(body, 'state');
      if (state == null) {
        throw ApiError(400, 'invalid', tr('state: missing', 'state: manca'));
      }
      // What was kept from it must not look removed.
      state = _withHidden(viewer, state, shared.read(owner));
      if (!shared.save(owner, rev, SyncState.fromJson(state))) {
        // Another device got there first: it receives the current state.
        req.response.statusCode = HttpStatus.conflict;
      }
    }
    return _json(req.response, _withoutHidden(viewer, shared.read(owner)));
  }

  static ApiError get _notFound =>
      ApiError(404, 'not_found', tr('Not found', 'Non trovato'));

  void _allow(HttpRequest req, Set<String> methods) {
    if (methods.contains(req.method)) return;
    req.response.headers.set(HttpHeaders.allowHeader, methods.join(', '));
    throw ApiError(
      405,
      'method',
      tr('Method not allowed', 'Metodo non ammesso'),
    );
  }

  /// Token from the header; in the address only for what players open, so the
  /// administration one does not end up in histories and logs.
  void _needAdmin(HttpRequest req) {
    if (tokens.levelOf(_headerToken(req)) != AccessLevel.admin) throw _denied;
  }

  static ApiError get _denied => ApiError(
    HttpStatus.unauthorized,
    'unauthorized',
    tr('Token missing or not valid', 'Token mancante o non valido'),
  );

  /// Who is watching: a user, or "everyone" with the players' common token.
  ///
  /// Recording is only possible with the token in the header: the one in the
  /// addresses is for watching and nothing else.
  _Viewer _viewer(HttpRequest req, {String? token}) {
    final header = _headerToken(req);
    final given = header ?? token ?? req.uri.queryParameters['token'];
    final grant = parental.grant(given);
    var who = _identify(
      grant?.base ?? given,
      inHeader: header != null || grant != null,
    );
    if (grant != null && header == null) who = who.onlyWatching;
    if (!parental.enabled ||
        who.token == _inside ||
        parental.freeUsers.contains(who.user?.id)) {
      return who;
    }
    return parental.open(grant)
        ? who.unlocked(grant!)
        : who.lockedBy(parental.on(lists.library));
  }

  /// As in the header, but an unlock counts for who made it.
  String? _credential(HttpRequest req) {
    final header = _headerToken(req);
    return parental.grant(header)?.base ?? header;
  }

  _Viewer _identify(String? given, {required bool inHeader}) {
    final header = inHeader ? given : null;
    final level = tokens.levelOf(given);
    if (level != AccessLevel.none &&
        !(level == AccessLevel.control && header == null)) {
      // Never the administration token in rewritten addresses.
      return _Viewer(
        tokens.player,
        null,
        control: header != null && level.index >= AccessLevel.control.index,
      );
    }
    if (given != null && sameToken(given, _inside)) {
      return _Viewer(_inside, null);
    }
    if (given != null) {
      if (users.byToken(given) case final u?) return _Viewer(u.token, u);
      if (header != null) {
        for (final u in users.all) {
          if (sameToken(header, tokens.controlOf(u.token))) {
            return _Viewer(u.token, u, control: u.canRecord);
          }
        }
      }
    }
    throw _denied;
  }

  /// Streams, catch-ups and films, with their pieces.
  Future<void> _video(HttpRequest req, List<String> path) async {
    switch (path) {
      case ['stream', final id]:
        return _stream(req, _viewer(req), id);
      case ['stream', final id, final part]:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        final c = _index?[id];
        if (c == null ? viewer.lock != null : !viewer.sees(c)) throw _notFound;
        if (c != null && viewer.locked(c)) throw _locked;
        return hub.servePart(req, id, part, query: 'token=${viewer.token}');
      case ['replay', final id]:
        return _replay(req, _viewer(req), id);
      case ['replay', final key, final part]:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        _open(viewer, key.split('-').first);
        return hub.servePart(req, key, part, query: 'token=${viewer.token}');
      case [('movie' || 'series') && final kind, _, final token, final file]:
        return _film(req, _viewer(req, token: token), kind, file);
      case ['movie' || 'series', _, final token, final key, final part]:
        final viewer = _viewer(req, token: token);
        _allow(req, const {'GET'});
        // `movie-7` or `series-31`, as [Films.channel] names them.
        final n = int.tryParse(key.split('-').last) ?? (throw _notFound);
        await _openTitle(
          viewer,
          _kind(key.split('-').first),
          n,
          episode: key.startsWith('series'),
        );
        return hub.servePart(req, key, part, query: 'token=${viewer.token}');
    }
    throw _notFound;
  }

  // -------------------------------------------------------- parental control

  static ApiError get _locked => ApiError(
    423,
    'locked',
    tr(
      'Blocked by parental control: the PIN is needed',
      'Bloccato dal controllo parentale: serve il PIN',
    ),
  );

  /// Channel [id], if [viewer] can see it and parental control lets it open.
  ServedChannel _open(_Viewer viewer, String id) {
    final c = _library[id];
    if (c == null || !viewer.sees(c)) throw _notFound;
    if (viewer.locked(c)) throw _locked;
    return c;
  }

  Future<void> _openTitle(
    _Viewer viewer,
    MediaKind kind,
    int id, {
    bool episode = false,
  }) async {
    if (viewer.lock case final lock?) {
      if (await films.locks(lock.rules, kind, id, episode: episode)) {
        throw _locked;
      }
    }
  }

  bool _lockedRecording(_Viewer viewer, Recording r) {
    final lock = viewer.lock;
    if (lock == null) return false;
    // If the channel no longer exists, it cannot be told: the PIN is asked.
    final c = _index?[r.channelId];
    return c == null || lock.locks(c.node.key);
  }

  /// As for the channels: `false` = blocked, but now unlocked.
  bool? _pinOf(_Viewer viewer, Recording r) => _lockedRecording(viewer, r)
      ? true
      : viewer.grant != null &&
            _lockedRecording(viewer.lockedBy(parental.on(lists.library)), r)
      ? false
      : null;

  bool _lockedRule(_Viewer viewer, RecordRule r) => r.channelIds.any((id) {
    final c = _index?[id];
    return c != null && viewer.locked(c);
  });

  /// Responses and conversions in progress, to be cut when what they show is
  /// blocked again.
  final _watching = <_Watching>{};

  void _cutBlocked() => _cut(
    (w) => switch (_stillLocked(w.viewer)) {
      final lock? => w.locked(lock),
      null => false,
    },
  );

  /// A user removed, with new addresses or with other hidden groups: what they
  /// can no longer open stops too.
  void _cutUsers() => _cut((w) {
    final old = w.viewer.user;
    if (old == null) return false;
    final now = users[old.id];
    return now == null ||
        now.token != old.token ||
        (w.channel != null && !now.sees(w.channel!));
  });

  void _cut(bool Function(_Watching w) gone) {
    final now = _watching.where(gone).toSet();
    for (final w in now) {
      w.cut();
    }
    _watching.removeAll(now);
  }

  /// What is blocked for [viewer] at this moment (`null` = nothing).
  ParentalView? _stillLocked(_Viewer viewer) =>
      !parental.enabled ||
          viewer.token == _inside ||
          parental.freeUsers.contains(viewer.user?.id) ||
          parental.open(viewer.grant)
      ? null
      : parental.on(lists.library);

  Future<void> _watched(
    HttpRequest req,
    _Viewer viewer,
    bool Function(ParentalView lock) locked,
    Future<void> Function() work, {
    ServedChannel? channel,
  }) async {
    final w = _Watching(
      viewer,
      locked,
      () => req.response.deadline = const Duration(milliseconds: 1),
      channel,
    );
    _watching.add(w);
    try {
      await work();
    } finally {
      _watching.remove(w);
    }
  }

  Future<void> _refusedPin(HttpResponse res, PinRefused e) {
    final left = e.wait;
    final minutes = ((left?.inSeconds ?? 0) / 60).ceil();
    res.statusCode = left == null ? HttpStatus.forbidden : 429;
    return _json(res, {
      'error': left == null ? 'pin' : 'pin_wait',
      'message': left == null
          ? tr('Wrong PIN', 'PIN sbagliato')
          : tr(
              'Too many wrong PINs: try again in $minutes min',
              'Troppi PIN sbagliati: riprova tra $minutes min',
            ),
      'wait': ?left?.inSeconds,
    });
  }

  /// State for the pages (`null` = the control is off or not for this viewer).
  Map<String, Object?>? _parentalState(_Viewer viewer) =>
      viewer.lock == null && viewer.grant == null
      ? null
      : {
          'locked': viewer.lock != null,
          'until': ?_time(viewer.grant?.until),
          'manage': viewer.user == null,
        };

  /// Unlock and lock again, for whoever watches.
  Future<void> _parental(HttpRequest req, List<String> path) async {
    final viewer = _viewer(req);
    switch ((req.method, path)) {
      case ('GET', []):
        return _json(req.response, {'state': _parentalState(viewer)});
      case ('POST', ['unlock']):
        final body = await _body(req);
        // `check`: the PIN is asked for again, to confirm something.
        final again =
            viewer.grant != null && (_typed<bool>(body, 'check') ?? false);
        if (viewer.lock == null && !again) {
          return _json(req.response, {'state': _parentalState(viewer)});
        }
        final minutes = _typed<num>(body, 'minutes') ?? 60;
        if (!(minutes >= 1 && minutes <= 720)) {
          throw ApiError(
            400,
            'invalid',
            tr('minutes: between 1 and 720', 'minutes: tra 1 e 720'),
          );
        }
        await parental.check(_typed<String>(body, 'pin')?.trim() ?? '');
        if (again && viewer.lock == null) {
          return _json(req.response, {'state': _parentalState(viewer)});
        }
        return _json(
          req.response,
          _granted(req, Duration(seconds: (minutes * 60).round())),
        );
      case ('POST', ['lock']):
        if (viewer.grant case final g?) parental.lock(g);
        return _json(req.response, const <String, Object?>{});
    }
    throw _notFound;
  }

  Map<String, Object?> _granted(HttpRequest req, Duration length) {
    final given = _headerToken(req) ?? req.uri.queryParameters['token']!;
    final g = parental.unlock(parental.grant(given)?.base ?? given, length);
    return {'token': g.token, 'until': _time(g.until)};
  }

  /// What is blocked, for the administrator and for the devices of those who
  /// see everything. With a PIN it takes an unlock.
  Future<void> _manageParental(HttpRequest req) async {
    _allow(req, const {'GET', 'PATCH'});
    final viewer = _viewer(req);
    if (viewer.user != null || !viewer.control) throw _denied;
    final on = parental.enabled;
    if (on && !parental.open(viewer.grant)) throw _locked;
    Map<String, Object?>? granted;
    if (req.method == 'PATCH') {
      final body = await _body(req, max: 4 * 1024 * 1024);
      final pin = _typed<String>(body, 'pin');
      final off = _typed<bool>(body, 'off') ?? false;
      if (pin != null && !ParentalPin.valid(pin)) {
        throw ApiError(
          400,
          'invalid',
          tr('The PIN has 4 to 8 digits', 'Il PIN ha da 4 a 8 cifre'),
        );
      }
      if (!on && pin == null) {
        throw ApiError(
          400,
          'invalid',
          tr('pin: choose a PIN first', 'pin: prima scegli un PIN'),
        );
      }
      // Being unlocked is not enough to change the PIN or remove it.
      if (on && (pin != null || off)) {
        await parental.check(_typed<String>(body, 'current') ?? '');
      }
      if (off) {
        parental.turnOff();
      } else {
        _setRules(body);
        if (pin != null) {
          await parental.setPin(pin);
          granted = _granted(req, const Duration(minutes: 15));
        }
      }
    }
    final rules = parental.rules;
    return _json(req.response, {
      'enabled': parental.enabled,
      ...?granted,
      'hideAdult': rules.hideAdult,
      'extraKeywords': rules.extraKeywords,
      'keywords': ParentalRules.adultKeywords,
      'groups': [
        if (_tree case final root?)
          for (final g in _within(root))
            {
              'id': g.pathKey,
              'name': g.path.join(' › '),
              'locked': rules.blocksGroup(g.pathKey),
              'adult': g.path.any(rules.isAdult),
            },
      ],
      'channels': [
        for (final c in _index?.channels ?? const <ServedChannel>[])
          if (rules.channels.contains(c.node.key.value))
            {'id': c.id, 'name': c.node.name},
      ],
      'sources': [
        for (final p in _latest?.sources ?? const <PlaylistSource>[])
          {'id': p.id, 'name': p.name, 'locked': rules.sources.contains(p.id)},
      ],
      'users': [
        for (final u in users.all)
          {
            'id': u.id,
            'name': u.name,
            'free': parental.freeUsers.contains(u.id),
          },
      ],
    });
  }

  static Iterable<GroupNode> _within(GroupNode g) sync* {
    for (final s in g.groups) {
      yield s;
      yield* _within(s);
    }
  }

  /// `items` (`{kind, id, on}`), `hideAdult` and `extraKeywords`.
  void _setRules(Map<String, Object?> body) {
    final hide = _typed<bool>(body, 'hideAdult');
    final words = _typed<List<Object?>>(body, 'extraKeywords');
    final rules = ParentalRules.fromJson(parental.rules.toJson());
    final free = {...parental.freeUsers};
    void toggle(Set<String> all, String id, bool on) =>
        on ? all.add(id) : all.remove(id);
    for (final i in _typed<List<Object?>>(body, 'items') ?? const <Object?>[]) {
      switch (i) {
        case {'kind': 'channel', 'id': final String id, 'on': final bool on}
            when _library[id.split('~').first] != null:
          final c = _library[id.split('~').first]!;
          toggle(rules.channels, c.node.key.value, on);
        case {'kind': 'group', 'id': final String id, 'on': final bool on}
            when !on || _within(_tree!).any((g) => g.pathKey == id):
          rules.blockGroup(id, on);
        // As the apps see it: the group of the playlist made by the server.
        case {'kind': 'title', 'id': final String title, 'on': final bool on}:
          for (final g in _tree == null ? <GroupNode>[] : _within(_tree!)) {
            if (g.path.join(' | ') == title) rules.blockGroup(g.pathKey, on);
          }
        case {'kind': 'source', 'id': final String id, 'on': final bool on}
            when !on || (_latest?.sources.any((p) => p.id == id) ?? false):
          toggle(rules.sources, id, on);
        case {'kind': 'user', 'id': final String id, 'on': final bool on}
            when !on || users[id] != null:
          toggle(free, id, on);
        default:
          throw ApiError(
            400,
            'invalid',
            tr('items: unknown element', 'items: elemento sconosciuto'),
          );
      }
    }
    if (hide != null) rules.hideAdult = hide;
    if (words != null) {
      rules.extraKeywords = words.whereType<String>().take(200);
    }
    parental.rules = rules;
    parental.freeUsers
      ..clear()
      ..addAll(free);
    parental.save();
  }

  bool _hiddenId(_Viewer viewer, Object? id) {
    final c = _index?['$id'];
    return c != null && !viewer.sees(c);
  }

  /// Reminders say the title and the channel: not those of hidden channels.
  Map<String, Object?> _withoutHidden(_Viewer viewer, Map<String, Object?> m) {
    if (viewer.lock == null) return m;
    final state = m['state'];
    return state is! Map<String, Object?>
        ? m
        : {
            ...m,
            'state': {
              ...state,
              for (final part in ['reminders', 'series'])
                if (state[part] case final Map<String, Object?> all)
                  part: {
                    for (final MapEntry(:key, :value) in all.entries)
                      if (value is! Map || !_hiddenId(viewer, value['channel']))
                        key: value,
                  },
            },
          };
  }

  Map<String, Object?> _withHidden(
    _Viewer viewer,
    Map<String, Object?> state,
    Map<String, Object?> saved,
  ) {
    final old = saved['state'];
    if (viewer.lock == null || old is! Map<String, Object?>) return state;
    return {
      ...state,
      for (final part in ['reminders', 'series'])
        part: {
          if (state[part] case final Map<String, Object?> all) ...all,
          if (old[part] case final Map<String, Object?> all)
            for (final MapEntry(:key, :value) in all.entries)
              if (value is Map && _hiddenId(viewer, value['channel']))
                key: value,
        },
    };
  }

  /// Recording token of whoever watches with [token] (`null` if they cannot).
  String? _controlFor(String? token) {
    if (token == null) return null;
    if (sameToken(token, tokens.player)) return tokens.control;
    final user = users.byToken(token);
    return user != null && user.canRecord ? tokens.controlOf(user.token) : null;
  }

  static String? _headerToken(HttpRequest req) {
    final header = req.headers.value(HttpHeaders.authorizationHeader);
    if (header != null && header.toLowerCase().startsWith('bearer ')) {
      return header.substring(7).trim();
    }
    return null;
  }

  static const _adminPolicy =
      "default-src 'none'; script-src 'self'; style-src 'self'; "
      "connect-src 'self'; form-action 'none'; base-uri 'none'; "
      "frame-ancestors 'none'";

  /// As above, plus the logos (wherever they are) and the videos.
  static const _tvPolicy =
      "$_adminPolicy; img-src 'self' http: https: data:; "
      // `data:`: Shaka Player's empty subtitle tracks.
      "media-src 'self' blob: data:";

  static const _officialPlayers =
      'frame-src https://www.youtube.com https://player.twitch.tv '
      'https://clips.twitch.tv';

  Future<void> _asset(
    HttpRequest req,
    String type,
    String text, {
    String policy = _adminPolicy,
  }) {
    _allow(req, const {'GET', 'HEAD'});
    final bytes = utf8.encode(text);
    req.response.headers
      ..set(HttpHeaders.contentTypeHeader, '$type; charset=utf-8')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..set('X-Frame-Options', 'DENY')
      ..set('Content-Security-Policy', policy);
    req.response
      ..contentLength = bytes.length
      ..add(req.method == 'HEAD' ? const [] : bytes);
    return req.response.close();
  }

  static final _unpacked = Map<String, Uint8List>.identity();

  Future<void> _library64(HttpRequest req, String zipped) {
    _allow(req, const {'GET', 'HEAD'});
    final bytes = _unpacked[zipped] ??= base64.decode(zipped);
    req.response.headers
      ..set(HttpHeaders.contentTypeHeader, 'text/javascript; charset=utf-8')
      ..set(HttpHeaders.contentEncodingHeader, 'gzip')
      ..set(HttpHeaders.cacheControlHeader, 'max-age=86400');
    req.response
      ..contentLength = bytes.length
      ..add(req.method == 'HEAD' ? const [] : bytes);
    return req.response.close();
  }

  // ----------------------------------------------------- outputs for players

  ChannelIndex get _library =>
      _index ??
      (throw ApiError(
        HttpStatus.serviceUnavailable,
        'loading',
        tr(
          'The library is still loading',
          'La libreria si sta ancora caricando',
        ),
      ));

  String _base(HttpRequest req) =>
      config.publicUrl ?? 'http://${req.requestedUri.authority}';

  Future<void> _playlist(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'HEAD'});
    final base = _base(req);
    final index = viewer.filter(_library);
    final pace = Pace(), text = BytesBuilder(copy: false);
    for (final entry in playlistPieces(
      index,
      logos: await backend.channelLogos(),
      lock: viewer.lock,
      base: base,
      token: viewer.token,
      resolver: hub.resolver,
      providerLinks: viewer.user?.providerLinks ?? false,
    )) {
      text.add(utf8.encode(entry));
      await pace.rest();
    }
    // Finished recordings can be seen from every player, as a group.
    for (final r in recorder.all) {
      if (r.state != RecordingState.done ||
          !_seesRecording(viewer, r) ||
          _lockedRecording(viewer, r)) {
        continue;
      }
      final length = r.to.difference(r.from).inSeconds;
      final day = r.start.toLocal().toIso8601String().substring(0, 16);
      text.add(
        utf8.encode(
          playlistEntry(
            title: '${r.title} (${r.channel}, ${day.replaceFirst('T', ' ')})',
            group: tr('Recordings', 'Registrazioni'),
            url: '$base/recordings/${r.id}?token=${viewer.token}',
            seconds: length,
          ),
        ),
      );
    }
    final bytes = text.takeBytes();
    req.response.headers
      ..set(HttpHeaders.contentTypeHeader, 'audio/x-mpegurl; charset=utf-8')
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    req.response.contentLength = bytes.length;
    if (req.method == 'GET') req.response.add(bytes);
    await req.response.close();
  }

  /// A recording is visible if its channel is. If the channel no longer exists,
  /// whoever has hidden groups does not see it: it could come from one of
  /// those.
  bool _seesRecording(_Viewer viewer, Recording r) {
    final user = viewer.user;
    final c = _index?[r.channelId];
    if (c != null && (viewer.lock?.hides(c.node.key) ?? false)) return false;
    if (user == null) return true;
    if (!user.recordings) return false;
    return c == null ? user.hiddenGroups.isEmpty : user.sees(c);
  }

  Future<void> _xmltv(
    HttpRequest req,
    _Viewer viewer, {
    required bool zipped,
  }) async {
    _allow(req, const {'GET', 'HEAD'});
    final index = viewer.filter(_library);
    // An empty guide would look fine: players would keep it for hours.
    final guides = await backend.guides();
    if (guides.isNotEmpty && guides.every((g) => g.importedAt == null)) {
      throw ApiError(
        HttpStatus.serviceUnavailable,
        'loading',
        tr(
          'The guide is still downloading',
          'La guida si sta ancora scaricando',
        ),
      );
    }
    final res = req.response
      ..headers.set(
        HttpHeaders.contentTypeHeader,
        zipped ? 'application/gzip' : 'application/xml; charset=utf-8',
      )
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    if (req.method == 'GET') {
      final now = DateTime.now().toUtc();
      final from = now.subtract(const Duration(days: 1));
      final to = now.add(const Duration(days: 8));
      final text = buildXmltv(index, (ids) async {
        final found = await backend.programmes(
          [for (final id in ids) (tvgId: id, shift: Duration.zero)],
          from,
          to,
        );
        return {for (final e in found.entries) e.key.tvgId: e.value};
      }, logos: await backend.channelLogos()).transform(utf8.encoder);
      await res.addStream(zipped ? text.transform(gzip.encoder) : text);
    }
    await res.close();
  }

  Future<void> _stream(HttpRequest req, _Viewer viewer, String id) async {
    _allow(req, const {'GET', 'HEAD'});
    final channel = _open(viewer, id);
    // Some players try with HEAD first: the source is not opened.
    if (req.method == 'HEAD') return req.response.close();
    return _watched(
      req,
      viewer,
      (lock) => lock.locks(channel.node.key),
      () => _relayed(req, channel, 'token=${viewer.token}'),
      channel: channel,
    );
  }

  Future<void> _relayed(
    HttpRequest req,
    ServedChannel channel,
    String query,
  ) async {
    // Data saving of whoever watches: a height, or 0 for the lightest quality.
    final max = int.tryParse(req.uri.queryParameters['max'] ?? '');
    try {
      await hub.serve(req, channel, query: query, maxHeight: max);
    } on StreamUnavailable catch (e) {
      if (e.official != null) rethrow;
      // Perhaps it is blocked by country: as in the app, its VPNs are tried.
      final route = channel.node.primary.route;
      if (vpn.profiles.isEmpty || vpn.decided(route)) rethrow;
      final why = await _rescue(channel.node);
      if (vpn.decided(route)) {
        return hub.serve(req, channel, query: query, maxHeight: max);
      }
      if (why != null) throw StreamUnavailable(why);
      rethrow;
    }
  }

  /// A piece or the licence of a protected channel opened with
  /// `/tv/protected/<id>`.
  Future<void> _protected(
    HttpRequest req,
    _Viewer viewer,
    String key,
    String what,
  ) async {
    _allow(req, {
      if (what == 'license') 'POST' else ...const ['GET', 'HEAD'],
    });
    final view = protected[(key: key, viewer: viewer.token)];
    if (view == null || (what != 'fetch' && what != 'license')) {
      throw _notFound;
    }
    if (viewer.lock != null) _open(viewer, view.channel);
    final relay = view.relay;
    // It comes from elsewhere: opened by itself it must not run as one of our
    // pages.
    req.response.headers
      ..set('Content-Security-Policy', "default-src 'none'; sandbox")
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    try {
      if (what == 'fetch') {
        final q = req.uri.queryParameters;
        await relay.fetch(
          req,
          Uri.tryParse(q['u'] ?? ''),
          manifest: q['t'] == 'manifest',
        );
        if (view.refused) {
          view.refused = false;
          return await _json(req.response, {
            'refused': tr(
              'The playlist has decryption keys that the broadcaster did not '
                  'publish: Palinsestra does not use them.',
              'La playlist contiene chiavi che chi trasmette non ha '
                  'pubblicato: Palinsestra non le usa.',
            ),
          });
        }
      } else {
        final body = await _body(req, max: 2000000);
        final about = body['headers'];
        await relay.license(
          req,
          base64.decode('${body['challenge'] ?? ''}'),
          system: '${body['system'] ?? ''}',
          embedded: Uri.tryParse('${body['url'] ?? ''}'),
          about: {
            'session': body['session'],
            'kid': body['kid'],
            'init': body['init'],
            if (about is Map) 'headers': about,
          },
        );
      }
    } on ApiError {
      rethrow;
    } on Object {
      // Never the details: they may contain addresses with credentials.
      try {
        req.response.statusCode = HttpStatus.badGateway;
      } on StateError {
        // Already halfway.
      }
    }
    await req.response.close().then<void>((_) {}, onError: (_) {});
  }

  // -------------------------------------------------------------------- VPN

  Map<String, Object?> _vpn() => {
    'available': vpn.available,
    'enabled': vpn.enabled,
    'auto': vpn.auto,
    'everything': vpn.everything,
    'problem': vpn.problem,
    'profiles': [
      for (final p in vpn.profiles)
        {
          ...p.toJson(),
          'kindName': p.kindName,
          'state': vpn.stateOf(p.id).name,
          'problem': vpn.problemOf(p.id),
          // What is being watched or recorded through it right now.
          'using': [
            if (vpn.enabled)
              for (final s in hub.active)
                if (_index?[s.channelId]?.node.primary.route case final route?
                    when vpn.profileOf(route)?.id == p.id)
                  s.name,
          ],
        },
    ],
    'rules': [for (final r in vpn.rules) r.toJson()],
  };

  /// Groups and playlists that can have a VPN.
  List<Map<String, Object?>> _vpnTargets() {
    final out = <String, Map<String, Object?>>{};
    void visit(GroupNode g) {
      if (RouteTarget.group(g) case final target? when g.path.isNotEmpty) {
        out.putIfAbsent(
          target,
          () => {'target': target, 'label': g.path.join(' › ')},
        );
      }
      g.groups.forEach(visit);
    }

    if (_tree case final root?) visit(root);
    // With a single playlist the tree does not name it.
    for (final c in _index?.channels ?? const <ServedChannel>[]) {
      final s = c.node.primary.source;
      out.putIfAbsent(
        RouteTarget.source(s.id),
        () => {
          'target': RouteTarget.source(s.id),
          'label': 'Playlist ${s.name}',
        },
      );
    }
    return out.values.toList();
  }

  VpnProfile _vpnProfile(String id) => vpn.profile(id) ?? (throw _notFound);

  /// `null` = normal network.
  String? _vpnChoice(Map<String, Object?> body, String key) {
    final id = _text(body, key);
    if (id != null) _vpnProfile(id);
    return id;
  }

  Future<void> _addVpn(Map<String, Object?> body) async {
    final config = _typed<String>(body, 'config');
    if (config == null || config.trim().isEmpty) {
      throw ApiError(
        400,
        'invalid',
        tr(
          'config: the VPN file is missing',
          'config: manca il file della VPN',
        ),
      );
    }
    try {
      await vpn.add(
        _text(body, 'name') ?? '',
        config,
        username: _typed<String>(body, 'username') ?? '',
        password: _typed<String>(body, 'password') ?? '',
      );
    } on VpnLoginNeeded catch (e) {
      throw ApiError(HttpStatus.unprocessableEntity, 'login', e.message);
    } on VpnException catch (e) {
      throw ApiError(400, 'vpn', e.message);
    }
  }

  Future<void> _editVpn(String id, Map<String, Object?> body) async {
    _vpnProfile(id);
    final country = _typed<String>(body, 'country')?.trim().toLowerCase();
    if (country != null && !RegExp(r'^([a-z]{2})?$').hasMatch(country)) {
      throw ApiError(
        400,
        'invalid',
        tr('country: two letters, such as ch', 'country: due lettere, come ch'),
      );
    }
    final block = _typed<bool>(body, 'block');
    final user = _typed<String>(body, 'username');
    if (country != null) vpn.setCountry(id, country);
    if (block != null) await vpn.setBlock(id, block);
    if (user != null) {
      await vpn.setLogin(id, user, _typed<String>(body, 'password') ?? '');
    }
  }

  Future<void> _setVpnRule(Map<String, Object?> body) async {
    final id = _vpnChoice(body, 'vpn');
    // Many together: `items` is a list of `{channel}` or `{target}`.
    if (_typed<List<Object?>>(body, 'items') case final items?) {
      final groups = {for (final t in _vpnTargets()) t['target']: t['label']};
      return vpn.setRules([
        for (final i in items)
          switch (i) {
            {'channel': final String c} when _library[c] != null => VpnRule(
              target: _targetOf(_library[c]!),
              label: _library[c]!.node.name,
              vpn: id,
            ),
            {'target': final String t} when groups[t] != null => VpnRule(
              target: t,
              label: groups[t]! as String,
              vpn: id,
            ),
            _ => throw _notFound,
          },
      ]);
    }
    if (_text(body, 'channel') case final channel?) {
      final c = _library[channel] ?? (throw _notFound);
      return vpn.setRule(
        VpnRule(target: _targetOf(c), label: c.node.name, vpn: id),
      );
    }
    final target = _typed<String>(body, 'target');
    final found =
        _vpnTargets().where((t) => t['target'] == target).firstOrNull ??
        (throw _notFound);
    await vpn.setRule(
      VpnRule(target: target!, label: found['label']! as String, vpn: id),
    );
  }

  static String _targetOf(ServedChannel c) => c.node.primary.route.first;

  /// Which way a channel goes, for whoever watches from a linked app or TV:
  /// it can be read and chosen. With `of=group` or `of=playlist` it applies to
  /// its group or its playlist. It is a choice for everyone, so a user with
  /// limits of their own can only read it.
  Future<void> _channelLink(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET'});
    final id = req.uri.queryParameters['channel'] ?? '';
    // With a variant's id the answer is still for the channel.
    final channel = _open(viewer, id.split('~').first);
    // The provider's link may contain the credentials of the subscription:
    // only for the administrator, or for whoever has been allowed.
    final provider =
        tokens.levelOf(_credential(req)) == AccessLevel.admin ||
        (viewer.user?.providerLinks ?? false);
    final base = _base(req);
    final versions = <Object?>[];
    for (final v in channel.versions) {
      final chosen = v.chosen!;
      final vid = identical(chosen, channel.node.primary) ? channel.id : v.id;
      final server = v.relayable(hub.resolver).firstOrNull == chosen
          ? '$base/stream/$vid?token=${viewer.token}'
          : null;
      // For protected channels only the address is given, never keys or
      // licences.
      final url = provider ? chosen.entry.streamUrl : server;
      if (url == null) continue;
      versions.add({
        'id': vid,
        'name': chosen.title,
        'url': url,
        'hidden': coverLink(url),
        'server': ?server,
        if (server != null) 'serverHidden': coverLink(server),
        'source': chosen.source.name,
      });
    }
    return _json(req.response, {'versions': versions, 'provider': provider});
  }

  Future<void> _channelVpn(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'PUT'});
    final id = req.uri.queryParameters['channel'];
    if (id == null && req.method == 'GET') {
      // For the marks of the linked apps, which have the list from the M3U.
      return _json(req.response, {
        'channels': {
          if (vpn.enabled)
            for (final c in _index?.channels ?? const <ServedChannel>[])
              if (viewer.sees(c))
                c.id: ?vpn.profileOf(c.node.primary.route)?.name,
        },
      });
    }
    final channel = _library[id ?? ''];
    if (channel == null || !viewer.sees(channel)) throw _notFound;
    final route = channel.node.primary.route;
    final levels = {
      'channel': (0, channel.node.name),
      if (route.length > 2)
        'group': (1, channel.node.primary.entry.group ?? ''),
      if (route.length > 1)
        'playlist': (route.length - 1, channel.node.primary.source.name),
    };
    final (index, label) =
        levels[req.uri.queryParameters['of'] ?? 'channel'] ?? (throw _notFound);
    final target = route[index];
    if (req.method == 'PUT') {
      if (viewer.user != null) {
        throw ApiError(
          HttpStatus.forbidden,
          'user',
          tr(
            'Whoever manages the server chooses the VPN',
            'La VPN la sceglie chi amministra il server',
          ),
        );
      }
      final body = await _body(req);
      if (_typed<bool>(body, 'inherit') ?? false) {
        await vpn.clearRule(target);
      } else {
        await vpn.choose(
          route,
          index,
          label,
          _vpnChoice(body, 'vpn'),
          only: _typed<bool>(body, 'only') ?? false,
        );
      }
    }
    final chosen = route.sublist(index);
    return _json(req.response, {
      'enabled': vpn.enabled,
      'editable': viewer.user == null,
      'levels': [...levels.keys],
      'label': label,
      // A choice made right here; if there is none the wider one applies.
      'own': vpn.rule(target) != null,
      'vpn': vpn.profileOf(chosen)?.id,
      'inherited': vpn.profileOf(chosen.sublist(1))?.id,
      // Everything in one go, for whoever chooses in a single step.
      'scopes': [
        for (final MapEntry(:key, :value) in levels.entries)
          {
            'of': key,
            'label': value.$2,
            'own': vpn.rule(route[value.$1]) != null,
            'vpn': vpn.rule(route[value.$1])?.vpn,
          },
      ],
      'why': switch (vpn.reasonOf(route)) {
        final r? => {'label': r.label, 'channel': r.target == route.first},
        _ => null,
      },
      'profiles': [
        for (final p in vpn.profiles)
          {'id': p.id, 'name': p.name, 'state': vpn.stateOf(p.id).name},
      ],
    });
  }

  /// File of a finished recording, with `Range` for seeking.
  Future<void> _recordingFile(
    HttpRequest req,
    _Viewer viewer,
    String id,
  ) async {
    _allow(req, const {'GET', 'HEAD'});
    final r = recorder[id];
    final file = r == null ? null : recorder.fileOf(r);
    if (r == null ||
        r.state != RecordingState.done ||
        !_seesRecording(viewer, r) ||
        file == null) {
      throw _notFound;
    }
    if (_lockedRecording(viewer, r)) throw _locked;
    final FileStat stat;
    try {
      stat = await onDisk(recorder.folderOf(r), file.stat);
    } on FileSystemException catch (e) {
      throw _unreachable(e);
    }
    if (stat.type != FileSystemEntityType.file) throw _notFound;
    final size = stat.size;
    final res = req.response;
    res.headers
      ..set(
        HttpHeaders.contentTypeHeader,
        file.path.endsWith('.mp4') ? 'video/mp4' : 'video/mp2t',
      )
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    var start = 0, end = size;
    final m = RegExp(r'^bytes=(\d*)-(\d*)$')
        .firstMatch(req.headers.value(HttpHeaders.rangeHeader)?.trim() ?? '');
    if (m != null && (m[1]!.isNotEmpty || m[2]!.isNotEmpty)) {
      final a = int.tryParse(m[1]!), b = int.tryParse(m[2]!);
      start = a ?? (size - (b ?? 0)).clamp(0, size);
      end = a == null || b == null ? size : (b + 1).clamp(0, size);
      if (start >= size || end <= start) {
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        throw ApiError(
          416,
          'range',
          tr('Invalid interval', 'Intervallo non valido'),
        );
      }
      res
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${end - 1}/$size',
        );
    }
    res.contentLength = end - start;
    try {
      await _watched(
        req,
        viewer,
        (_) => _lockedRecording(viewer.lockedBy(parental.on(lists.library)), r),
        () async {
          if (req.method == 'GET') {
            await res.addStream(file.openRead(start, end));
          }
          await res.close();
        },
      );
    } on Object {
      // Client gone.
    }
  }

  // ------------------------------------------------------- from the browser

  /// Replaced by the tests.
  YoutubeUsers youtubeUsers = YoutubeUsers();

  /// The identifier of a YouTube channel whose link has only a name.
  Future<void> _youtube(HttpRequest req) async {
    _allow(req, const {'GET'});
    _viewer(req);
    final q = req.uri.queryParameters;
    final id = switch ((q['user'], q['name'])) {
      (final user?, _) => await youtubeUsers.channelOf(user),
      (_, final name?) => await youtubeUsers.channelNamed(
        name,
        q['title'] ?? '',
      ),
      _ => null,
    };
    if (id == null) throw _notFound;
    return _json(req.response, {'id': id});
  }

  /// The page for watching and what it needs.
  Future<void> _web(HttpRequest req, List<String> path) async {
    switch (path) {
      case ['app.css']:
        return _asset(req, 'text/css', webCss);
      case ['app.js']:
        return _asset(req, 'text/javascript', webAppJs);
      case ['player.js']:
        return _asset(req, 'text/javascript', webPlayerJs);
      case ['library.js']:
        return _asset(req, 'text/javascript', webLibraryJs);
      case ['watch.js']:
        return _asset(req, 'text/javascript', webWatchJs);
      case ['hls.js']:
        return _library64(req, hlsJsGz);
      case ['me']:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(req.response, {
          'token': viewer.token,
          'control': ?(viewer.control ? _controlFor(viewer.own) : null),
          'name': viewer.user?.name,
          'admin': tokens.levelOf(_credential(req)) == AccessLevel.admin,
          'parental': ?_parentalState(viewer),
        });
      case ['youtube']:
        return _youtube(req);
      case ['play']:
        _allow(req, const {'POST'});
        final viewer = _viewer(req);
        return _json(req.response, await _prepare(await _body(req), viewer));
      case ['play', final key]:
        _allow(req, const {'DELETE'});
        _leaveConversion(key);
        return _json(req.response, const <String, Object?>{});
      case ['play', final key, final name]:
        _allow(req, const {'GET', 'HEAD'});
        final part =
            await converter.read(_conversions[key] ?? '', name) ??
            (throw _notFound);
        req.response.headers
          ..set(HttpHeaders.contentTypeHeader, part.type)
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        req.response.contentLength = part.bytes.length;
        if (req.method == 'GET') req.response.add(part.bytes);
        return req.response.close();
    }
    throw _notFound;
  }

  /// Prepares a channel, a catch-up, a film or a recording for a browser that
  /// cannot read it on its own. Only what [viewer] can already see.
  Future<Map<String, Object?>> _prepare(
    Map<String, Object?> body,
    _Viewer viewer,
  ) async {
    final id = _text(body, 'id') ?? (throw _notFound);
    final at = (_typed<num>(body, 'at') ?? 0).toDouble();
    final caps = _typed<List<Object?>>(body, 'caps') ?? const [];
    if (!at.isFinite || at < 0 || at > 1e6 || caps.length > 20) {
      throw ApiError(
        400,
        'invalid',
        tr('at, caps: invalid values', 'at, caps: valori non validi'),
      );
    }
    final kind = _text(body, 'kind');
    final String path;
    // Whether what is being prepared is blocked, if the PIN is needed again.
    var locked = (ParentalView lock) => false;
    ServedChannel? channel;
    switch (kind) {
      case 'channel' || 'replay':
        final c = channel = _open(viewer, id);
        locked = (lock) => lock.locks(c.node.key);
        final start = _typed<int>(body, 'start');
        final end = _typed<int>(body, 'end');
        path = kind == 'channel'
            ? 'stream/$id'
            : 'replay/$id?start=$start&end=$end';
      case 'movie' || 'series':
        final format = _text(body, 'format') ?? 'mp4';
        final n = int.tryParse(id);
        if (n == null ||
            !RegExp(r'^[A-Za-z0-9]{1,8}$').hasMatch(format) ||
            await films.channel(viewer.user, _kind(kind), n, format) == null) {
          throw _notFound;
        }
        await _openTitle(viewer, _kind(kind), n, episode: kind == 'series');
        if (parental.enabled) {
          final blocked = await films.locks(
            parental.rules,
            _kind(kind),
            n,
            episode: kind == 'series',
          );
          locked = (_) => blocked;
        }
        path = '$kind/web/{token}/$n.$format';
      case 'recording':
        final r = recorder[id];
        if (r == null || !_seesRecording(viewer, r)) throw _notFound;
        if (_lockedRecording(viewer, r)) throw _locked;
        locked = (lock) => _lockedRecording(viewer.lockedBy(lock), r);
        path = 'recordings/${r.id}';
      default:
        throw ApiError(
          400,
          'invalid',
          tr('kind: unknown value', 'kind: valore sconosciuto'),
        );
    }
    final made = await converter.open(
      path,
      live: kind == 'channel' && tvKind(_library[id]!, hub.resolver) != 'file',
      at: at,
      caps: caps.whereType<String>().toSet(),
      audio: _typed<int>(body, 'audio'),
    );
    if (made['key'] case final String shared) {
      // Several people may share a conversion: each has a key of their own, which
      // stops working for them alone.
      final key = newToken();
      _conversions
        ..removeWhere((_, shared) => !converter.has(shared))
        ..[key] = shared;
      made
        ..['key'] = key
        ..['url'] = '${made['url']}'.replaceFirst(shared, key);
      final w = _Watching(viewer, locked, () => _leaveConversion(key), channel);
      _watching.add(w);
      // Blocked again while it was being prepared.
      if (_stillLocked(viewer) case final lock? when locked(lock)) {
        _cutBlocked();
      }
      Timer(ServerParental.maxUnlock, () => _watching.remove(w));
    }
    return made;
  }

  /// Key given to a viewer → conversion.
  final _conversions = <String, String>{};

  void _leaveConversion(String key) {
    if (_conversions.remove(key) case final shared?) converter.leave(shared);
  }

  // --------------------------------------------- catch-up, films and series

  /// Replays a programme from the source's archive: `start` and `end` in Unix
  /// seconds, as the playlist writes them.
  Future<void> _replay(HttpRequest req, _Viewer viewer, String id) async {
    _allow(req, const {'GET', 'HEAD'});
    final channel = _open(viewer, id);
    final found = channel.replay ?? (throw _notFound);
    final (variant, info) = found;
    final a = int.tryParse(req.uri.queryParameters['start'] ?? '');
    final b = int.tryParse(req.uri.queryParameters['end'] ?? '');
    if (a == null || b == null || a < 0 || b <= a || b - a > 86400) {
      throw ApiError(
        400,
        'invalid',
        tr('start, end: invalid times', 'start, end: orari non validi'),
      );
    }
    DateTime time(int s) =>
        DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
    final now = DateTime.now();
    if (!canReplay(info, time(a), now: now)) {
      throw ApiError(
        404,
        'archive',
        tr(
          'No longer (or not yet) in the archive',
          'Non è più (o non ancora) in archivio',
        ),
      );
    }
    final url = catchupUrl(
      variant.entry,
      info,
      start: time(a),
      end: time(b),
      now: now,
    );
    if (url == null) throw _notFound;
    if (req.method == 'HEAD') return req.response.close();
    final file = fileChannel(
      '$id-$a-$b',
      name: channel.node.name,
      url: url,
      source: variant.source,
      seconds: b - a,
      headers: variant.streamHeaders,
      from: variant,
    );
    await _watched(
      req,
      viewer,
      (lock) => lock.locks(channel.node.key),
      () => hub.serve(req, file, query: 'token=${viewer.token}'),
      channel: channel,
    );
  }

  static MediaKind _kind(String? name) => switch (name) {
    'movie' => MediaKind.movie,
    'series' => MediaKind.series,
    _ => throw _notFound,
  };

  /// Catalogue for the TV: `films/<movie|series>` (a page of titles),
  /// `…/categories`, `…/<id>` (title page).
  Future<void> _films(
    HttpRequest req,
    _Viewer viewer,
    List<String> path,
  ) async {
    final q = req.uri.queryParameters;
    final Object? data;
    switch (path) {
      case [final kind]:
        data = await films.page(
          viewer.user,
          _kind(kind),
          category: q['category'],
          text: q['q'] ?? '',
          sort:
              MediaSort.values.asNameMap()[q['sort'] ?? ''] ?? MediaSort.server,
          offset: (int.tryParse(q['offset'] ?? '') ?? 0).clamp(0, 1 << 31),
          limit: (int.tryParse(q['limit'] ?? '') ?? 60).clamp(1, 200),
          lock: viewer.lock?.rules,
        );
      case [final kind, 'categories']:
        data = await films.categories(
          viewer.user,
          _kind(kind),
          lock: viewer.lock?.rules,
        );
      case [final kind, final id]:
        final n = int.tryParse(id) ?? (throw _notFound);
        await _openTitle(viewer, _kind(kind), n);
        data = await films.details(viewer.user, _kind(kind), n);
      default:
        throw _notFound;
    }
    return _json(req.response, data ?? (throw _notFound));
  }

  /// Films and episodes, with the same addresses as an Xtream Codes server.
  Future<void> _film(
    HttpRequest req,
    _Viewer viewer,
    String kind,
    String file,
  ) async {
    _allow(req, const {'GET', 'HEAD'});
    final m = RegExp(r'^(\d{1,15})\.([A-Za-z0-9]{1,8})$').firstMatch(file);
    final channel = m == null
        ? null
        : await films.channel(
            viewer.user,
            _kind(kind),
            int.parse(m[1]!),
            m[2]!,
          );
    if (channel == null) throw _notFound;
    final id = int.parse(m![1]!), episode = kind == 'series';
    await _openTitle(viewer, _kind(kind), id, episode: episode);
    if (req.method == 'HEAD') return req.response.close();
    final blocked =
        parental.enabled &&
        await films.locks(parental.rules, _kind(kind), id, episode: episode);
    await _watched(
      req,
      viewer,
      (_) => blocked,
      () => hub.serve(req, channel, query: 'token=${viewer.token}'),
    );
  }

  /// `player_api.php`: films and series for the app and for players that know
  /// Xtream Codes (any user, password = players' token). The channels stay in
  /// the M3U playlist.
  Future<void> _xtream(HttpRequest req) async {
    _allow(req, const {'GET', 'POST'});
    final q = req.uri.queryParameters;
    final viewer = _viewer(req, token: q['password']);
    final res = req.response;
    int id(String key) => int.tryParse(q[key] ?? '') ?? (throw _notFound);
    switch (q['action']) {
      case null || '':
        final base = Uri.parse(_base(req));
        return _json(res, {
          'user_info': {
            'username': q['username'] ?? '',
            'auth': 1,
            'status': 'Active',
            'exp_date': null,
          },
          'server_info': {
            'url': base.host,
            'port': '${base.port}',
            'server_protocol': base.scheme,
          },
        });
      case 'get_vod_info':
        await _openTitle(viewer, MediaKind.movie, id('vod_id'));
        return _json(
          res,
          await films.xtreamDetails(
                viewer.user,
                MediaKind.movie,
                id('vod_id'),
              ) ??
              (throw _notFound),
        );
      case 'get_series_info':
        await _openTitle(viewer, MediaKind.series, id('series_id'));
        return _json(
          res,
          await films.xtreamDetails(
                viewer.user,
                MediaKind.series,
                id('series_id'),
              ) ??
              (throw _notFound),
        );
      case ('get_vod_categories' ||
              'get_vod_streams' ||
              'get_series_categories' ||
              'get_series') &&
          final action:
        res.headers
          ..contentType = ContentType.json
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        var first = true;
        await res.addStream(
          films.xtreamList(viewer.user, action, lock: viewer.lock?.rules).map((
            v,
          ) {
            final text = '${first ? '[' : ','}${jsonEncode(v)}';
            first = false;
            return utf8.encode(text);
          }),
        );
        res.write(first ? '[]' : ']');
        return res.close();
      default:
        return _json(res, const <Object?>[]);
    }
  }

  /// Films begun, watched and "My list", shared among the devices.
  Future<void> _viewing(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'POST'});
    final owner = viewer.user?.id;
    if (req.method == 'POST') {
      viewing.add(owner, await _body(req, max: 4 * 1024 * 1024));
    }
    final all = viewing.read(owner);
    final rules = viewer.lock?.rules;
    return _json(req.response, {
      for (final MapEntry(:key, :value) in all.entries)
        key: rules == null
            ? value
            : [
                for (final v in (value! as List).cast<Map<String, Object?>>())
                  if (!films.locksEntry(
                    rules,
                    v['id']! as int,
                    '${v['category'] ?? ''}',
                  ))
                    v,
              ],
    });
  }

  // -------------------------------------------------------------------- API

  Future<void> _api(HttpRequest req, List<String> path) async {
    final res = req.response;
    switch ((req.method, path)) {
      case ('GET', ['status']):
        return _json(res, await _status(req));
      case ('GET', ['channels']):
        return _json(
          res,
          await _channels(guide: req.uri.queryParameters['guide'] != '0'),
        );
      case ('GET', ['sources']):
        return _json(res, await _sources());
      case ('POST', ['sources']):
        final id = await _addSource(await _body(req));
        _checkFilms();
        res.statusCode = HttpStatus.created;
        return _json(res, await _source(id));
      case ('GET', ['duplicates']):
        return _json(res, await tidy.duplicates());
      case ('POST', ['duplicates']):
        return _json(res, await tidy.changeDuplicates(await _body(req)));
      case ('GET', ['derived']):
        return _json(res, await tidy.derived());
      case ('POST', ['derived']):
        final id = await tidy.create(
          await _body(req, max: 1024 * 1024),
          await _readSources(backend),
        );
        res.statusCode = HttpStatus.created;
        return _json(res, await _source(id));
      case ('PATCH', ['derived', final id]):
        await tidy.change(id, await _body(req), await _readSources(backend));
        return _json(res, await _source(id));
      case ('POST', ['derived', final id, 'pending']):
        final body = await _body(req, max: 4 * 1024 * 1024);
        return _json(res, await tidy.resolvePending(id, body));
      case ('POST', ['derived', final id, 'conflict']):
        return _json(res, await tidy.takeParent(id, await _body(req)));
      case ('GET', ['worldlive']):
        return _json(res, {
          'lists': [
            for (final l in await _worldLive().lists())
              {
                'id': l.id,
                'name': l.name,
                'groups': [
                  for (final g in l.groups) {'id': g.id, 'name': g.name},
                ],
              },
          ],
          // The choices already made, to reopen them: {playlist id: {list: [groups]}}.
          'chosen': await _worldLiveChosen(),
        });
      case ('POST', ['worldlive']):
        final id = await _addWorldLive(await _body(req));
        _checkFilms();
        res.statusCode = HttpStatus.created;
        return _json(res, await _source(id));
      case ('PATCH', ['sources', final id]):
        await _editSource(id, await _body(req));
        _checkFilms();
        return _json(res, await _source(id));
      case ('DELETE', ['sources', final id]):
        await _source(id);
        _apply(await backend.removeSource(id));
        _checkFilms();
        return _json(res, {'removed': id});
      case ('POST', ['refresh']):
        final id = req.uri.queryParameters['source'];
        if (id != null) await _source(id);
        _apply(await backend.refreshNow(sourceId: id));
        _checkFilms(force: id);
        return _json(res, await _sources());
      case ('GET', ['guides']):
        return _json(res, await _guides());
      case ('GET', ['guides', 'sources']):
        final found = lists.manager.read('/api/guideSources', const {});
        return _json(res, await found);
      case ('POST', ['guides', 'check']):
        final data = await _body(req);
        return _json(res, await lists.manager.read('/api/guideCheck', data));
      case ('POST', ['guides']):
        final body = await _body(req);
        if (body['pick'] case final pick?) {
          await lists.manager.guideSources.add(pick, lists);
        } else {
          await _addGuide(body);
        }
        res.statusCode = HttpStatus.created;
        return _json(res, await _guides());
      case ('POST', ['guides', 'remove']):
        // Several together; those of the playlists stay.
        await lists.manager.action('/api/guides')!({
          'remove':
              _typed<List<Object?>>(await _body(req), 'names') ?? const [],
        });
        return _json(res, await _guides());
      case ('DELETE', ['guides', final name]):
        if (!await backend.removeGuide(name)) throw _notFound;
        return _json(res, await _guides());
      case ('GET', ['settings']):
        return _json(res, settings.toJson());
      case ('PATCH', ['settings']):
        _changeSettings(await _body(req));
        return _json(res, settings.toJson());
      case ('GET', ['vpn']):
        return _json(res, _vpn());
      case ('POST', ['vpn']):
        await _addVpn(await _body(req, max: 512 * 1024));
        res.statusCode = HttpStatus.created;
        return _json(res, _vpn());
      case ('PATCH', ['vpn']):
        final body = await _body(req);
        final on = _typed<bool>(body, 'enabled');
        final auto = _typed<bool>(body, 'auto');
        if (body.containsKey('everything')) {
          await vpn.setEverything(_vpnChoice(body, 'everything'));
        }
        if (auto != null) vpn.setAuto(auto);
        if (on != null) await vpn.setEnabled(on);
        return _json(res, _vpn());
      case ('GET', ['vpn', 'targets']):
        return _json(res, _vpnTargets());
      case ('PUT', ['vpn', 'rules']):
        await _setVpnRule(await _body(req));
        return _json(res, _vpn());
      case ('DELETE', ['vpn', 'rules']):
        await vpn.clearRule(req.uri.queryParameters['target'] ?? '');
        return _json(res, _vpn());
      case ('PATCH', ['vpn', final id]):
        await _editVpn(id, await _body(req));
        return _json(res, _vpn());
      case ('DELETE', ['vpn', final id]):
        _vpnProfile(id);
        await vpn.remove(id);
        return _json(res, _vpn());
      case ('POST', ['vpn', final id, 'disconnect']):
        _vpnProfile(id);
        vpn.disconnect(id);
        return _json(res, _vpn());
      case ('POST', ['vpn', final id, 'test']):
        _vpnProfile(id);
        return _json(res, {'problem': await vpn.test(id)});
      case ('POST', ['lists']):
        return _json(res, {'token': _listsPage.issue()});
      case (_, ['devices', ...final rest]):
        return _devices(req, rest);
      case (_, ['installer', ...final rest]):
        return _installer(req, rest);
      case ('GET', ['groups']):
        return _json(res, [..._groups(), ...await films.groups()]);
      case ('POST', ['tv']):
        _pairTv(await _body(req));
        return _json(res, {'paired': true});
      // A device that watches with this token will also be able to record.
      case ('POST', ['control']):
        final token = _text(await _body(req), 'token');
        final control = _controlFor(token);
        if (control == null) {
          throw ApiError(
            403,
            'control',
            tr(
              'This address is not allowed to record',
              'Chi usa questo indirizzo non può registrare',
            ),
          );
        }
        return _json(res, {'control': control});
      case ('GET', ['users']):
        return _json(res, _users(req));
      case ('POST', ['users']):
        final name = _userName(await _body(req));
        users.add(name ?? (throw _noName));
        res.statusCode = HttpStatus.created;
        return _json(res, _users(req));
      case ('PATCH', ['users', final id]):
        _editUser(id, await _body(req));
        return _json(res, _users(req));
      case ('POST', ['users', final id, 'token']):
        users.save(
          (users[id] ?? (throw _notFound)).copyWith(token: newToken()),
        );
        _cutUsers();
        return _json(res, _users(req));
      case ('DELETE', ['users', final id]):
        if (users[id] == null) throw _notFound;
        users.remove(id);
        _cutUsers();
        shared.forget(id);
        viewing.forget(id);
        return _json(res, _users(req));
      case ('GET', ['update']):
        return _json(res, updates.toJson());
      case ('POST', ['update', 'check']):
        await updates.check();
        return _json(res, updates.toJson());
      case ('POST', ['update', 'run']):
        _runUpdate();
        res.statusCode = HttpStatus.accepted;
        return _json(res, updates.toJson());
      case ('GET', ['worldlive', 'addon']):
        return _addon(res, (a) => a.addonStatus());
      case ('POST', ['worldlive', 'addon', 'update']):
        return _addon(res, (a) => a.updateAddon());
      case ('POST', ['worldlive', 'addon', 'rollback']):
        return _addon(res, (a) => a.rollbackAddon());
      case ('GET', ['backups']):
        return _json(res, _backups());
      case ('POST', ['backups']):
        await backup.run();
        res.statusCode = HttpStatus.created;
        return _json(res, _backups());
    }
    throw _notFound;
  }

  /// Devices paired with the server and sync of their playlists. The
  /// comparisons go on by themselves: the page follows their state.
  Future<void> _devices(HttpRequest req, List<String> path) async {
    final service = devices.service, sync = devices.sync;
    ManagedDevice device(String id) => devices[id] ?? (throw _notFound);
    void later(Future<void> work) => unawaited(
      work.onError<Object>(
        (e, _) => _log(
          tr('Devices: ${e.runtimeType}', 'Dispositivi: ${e.runtimeType}'),
        ),
      ),
    );
    switch ((req.method, path)) {
      case ('GET', []):
        break;
      case ('POST', ['search']):
        await devices.search([
          req.requestedUri.host,
          if (config.publicUrl case final url?) Uri.parse(url).host,
        ], req.connectionInfo?.remoteAddress);
      case ('POST', ['sync']):
        later(sync.syncNow());
      case ('POST', []):
        final body = await _body(req);
        final address = service.parse(_text(body, 'address') ?? '');
        if (address == null) {
          throw ApiError(
            400,
            'invalid',
            tr(
              'Invalid address: type it like 192.168.1.50',
              'Indirizzo non valido: scrivilo come 192.168.1.50',
            ),
          );
        }
        final on = _typed<bool>(body, 'sync') ?? false;
        final listsOnly = _typed<bool>(body, 'listsOnly') ?? false;
        final d = await service.pair(address, _text(body, 'code') ?? '');
        if (on) later(sync.setOn(d, true, listsOnly: listsOnly));
        req.response.statusCode = HttpStatus.created;
      case ('PATCH', [final id]):
        final body = await _body(req);
        final d = device(id);
        final on = _typed<bool>(body, 'sync');
        final listsOnly = _typed<bool>(body, 'listsOnly');
        if (_text(body, 'name', max: 40) case final name?) {
          await service.rename(d, name);
        }
        if (on != null) {
          later(sync.setOn(d, on, listsOnly: listsOnly ?? false));
        } else if (listsOnly != null) {
          later(sync.setListsOnly(d, listsOnly));
        }
      case ('POST', [final id, 'missing']):
        final body = await _body(req);
        final d = device(id);
        final missing = sync
            .missingOf(d)
            .where((m) => m.pair.here == body['list'])
            .firstOrNull;
        final choice = MissingChoice.values.asNameMap()[body['choice']];
        if (missing == null || choice == null) throw _notFound;
        final work = sync.answer(d, missing, choice);
        later(work);
        // A moment is usually enough; with a slow TV the page does not wait.
        await Future.any([
          work.onError<Object>((_, _) {}),
          Future<void>.delayed(const Duration(seconds: 5)),
        ]);
      case ('DELETE', [final id]):
        await service.forget(device(id));
      default:
        throw _notFound;
    }
    return _json(req.response, devices.toJson());
  }

  /// The component stays open, with the key given to the TVs, only as long as
  /// someone is using it.
  Future<void> _useInstaller() async {
    void idle() {
      _installerIdle?.cancel();
      _installerIdle = Timer(const Duration(minutes: 15), () {
        if (installer.stage.busy) return idle();
        unawaited(installer.close());
      });
    }

    idle();
    await installer.open();
  }

  /// "Install on a TV": the page follows the state while [TvInstaller] works.
  Future<void> _installer(HttpRequest req, List<String> path) async {
    void later(Future<void> work) => unawaited(
      work.onError<Object>(
        (e, _) => _log(
          tr('Installer: ${e.runtimeType}', 'Installatore: ${e.runtimeType}'),
        ),
      ),
    );
    InstallTarget target(Map<String, Object?> body) {
      final address = InternetAddress.tryParse(_text(body, 'address') ?? '');
      final kind = _text(body, 'kind');
      if (address == null ||
          !isHomeAddress(address) ||
          (kind != 'android' && kind != 'lg')) {
        throw ApiError(
          400,
          'invalid',
          tr(
            'The TV\'s address on the home network is needed',
            'Serve l\'indirizzo della TV nella rete di casa',
          ),
        );
      }
      return installer.targets
              .where((t) => t.address == address.address && t.kind == kind)
              .firstOrNull ??
          InstallTarget(kind: kind!, address: address.address);
    }

    final busy = installer.stage.busy;
    if (!installer.available && req.method != 'GET') {
      throw ApiError(
        409,
        'missing',
        tr(
          'This server lacks the component for installing: update it',
          'A questo server manca il componente per installare: aggiornalo',
        ),
      );
    }
    switch ((req.method, path)) {
      case ('GET', []):
        // After a restart the files are there, but they must be read again.
        if (installer.available &&
            installer.packages.isEmpty &&
            installer.folder.existsSync() &&
            installer.folder.listSync().isNotEmpty) {
          await _useInstaller();
        }
      case ('POST', ['search']):
        await _useInstaller();
        final host = InternetAddress.tryParse(
          _text(await _body(req), 'address') ?? '',
        );
        later(
          installer.search(
            host: host?.address,
            near: await ServerDevices.neighbours([
              req.requestedUri.host,
              if (config.publicUrl case final url?) Uri.parse(url).host,
            ], req.connectionInfo?.remoteAddress),
          ),
        );
      case ('POST', ['files']):
        await _useInstaller();
        await _takePackage(req);
      case ('POST', ['pair']) when !busy:
        final body = await _body(req);
        final t = target(body);
        await _useInstaller();
        later(
          installer.pair(
            t.address,
            _typed<int>(body, 'port') ?? t.pairPort,
            _text(body, 'code') ?? '',
          ),
        );
      case ('POST', ['install']) when !busy:
        final body = await _body(req);
        final t = target(body);
        await _useInstaller();
        later(
          installer.install(
            t,
            code: _text(body, 'code') ?? '',
            off: _typed<bool>(body, 'off') ?? true,
          ),
        );
      case ('POST', ['pair' || 'install']):
        throw ApiError(
          409,
          'busy',
          tr(
            'An installation is already in progress: wait until it ends',
            'C\'è già un\'installazione in corso: aspetta che finisca',
          ),
        );
      default:
        throw _notFound;
    }
    return _json(req.response, installer.toJson());
  }

  static const _maxPackage = 300 * 1000 * 1000;

  /// Receives an .apk or .ipk and keeps a copy of it, if it is Palinsestra's.
  Future<void> _takePackage(HttpRequest req) async {
    final dir = await installer.folder.create(recursive: true);
    final file = File('${dir.path}/incoming-${newToken().substring(0, 8)}');
    try {
      final out = file.openWrite();
      var size = 0;
      try {
        await out.addStream(
          req.map((chunk) {
            if ((size += chunk.length) > _maxPackage) {
              throw ApiError(
                413,
                'too_large',
                tr('File too large', 'File troppo grande'),
              );
            }
            return chunk;
          }),
        );
      } finally {
        await out.close();
      }
      if (await installer.add(file) case final problem?) {
        throw ApiError(400, 'invalid', problem);
      }
    } finally {
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// The file of a recording cannot be reached or deleted: a NAS that is off, a
  /// folder that is read only.
  static ApiError _unreachable(FileSystemException e) => ApiError(
    HttpStatus.serviceUnavailable,
    'file',
    tr(
      'The recording\'s file cannot be touched: '
          '${e.osError?.message ?? e.message}',
      'Il file della registrazione non si può toccare: '
          '${e.osError?.message ?? e.message}',
    ),
  );

  /// Recordings and rules, for the administrator and for the devices that can
  /// record: [viewer] only touches those of the channels they can see.
  Future<void> _recordingApi(
    HttpRequest req,
    List<String> path,
    _Viewer viewer,
  ) async {
    final res = req.response;
    Recording recording(String id) {
      final r = recorder[id];
      if (r == null || !_seesRecording(viewer, r)) throw _notFound;
      if (_lockedRecording(viewer, r)) throw _locked;
      return r;
    }

    RecordRule rule(String id) {
      final r = auto.rules
          .where((r) => r.id == id && _seesRule(viewer, r))
          .firstOrNull;
      if (r == null) throw _notFound;
      if (_lockedRule(viewer, r)) throw _locked;
      return r;
    }

    switch ((req.method, path)) {
      case ('GET', ['alerts']):
        return _json(res, await _alerts(viewer));
      case ('POST', ['alerts', 'seen']):
        final ids = _typed<List<Object?>>(await _body(req), 'ids') ?? const [];
        recordingAlerts.dismiss(
          ids.whereType<String>(),
          reader: viewer.user?.id,
        );
        return _json(res, await _alerts(viewer));
      case ('GET', ['recordings']):
        return _json(res, _recordings(req, viewer));
      case ('POST', ['recordings']):
        await _addRecording(await _body(req), viewer);
        res.statusCode = HttpStatus.created;
        return _json(res, _recordings(req, viewer));
      case ('POST', ['recordings', final id, 'stop']):
        await recorder.stop(recording(id));
        return _json(res, _recordings(req, viewer));
      case ('POST', ['recordings', final id, 'pause' || 'resume']):
        recorder.setPaused(recording(id), path.last == 'pause');
        return _json(res, _recordings(req, viewer));
      case ('DELETE', ['recordings', final id]):
        try {
          await recorder.remove(recording(id));
        } on FileSystemException catch (e) {
          throw _unreachable(e);
        }
        return _json(res, _recordings(req, viewer));
      case ('GET', ['rules']):
        return _json(res, _rules(viewer));
      case ('POST', ['rules']):
        await auto.save(_rule(await _body(req), viewer));
        res.statusCode = HttpStatus.created;
        return _json(res, _rules(viewer));
      case ('GET', ['rules', 'export']):
        res.headers.set(
          'content-disposition',
          'attachment; filename="palinsestra-rules.json"',
        );
        return _json(
          res,
          auto.export(auto.rules.where((r) => _seesRule(viewer, r))),
        );
      case ('POST', ['rules', 'import']):
        try {
          final body = await _body(req, max: 1024 * 1024);
          final n = await auto.import(
            body,
            check: (r) {
              // An id already in use by a rule they cannot touch: theirs is another.
              final old = auto.rules.where((x) => x.id == r.id).firstOrNull;
              if (old != null &&
                  (!_seesRule(viewer, old) || _lockedRule(viewer, old))) {
                r = RecordRule.fromJson(r.toJson(), id: RecordRule.newId());
              }
              return _checked(r, viewer, imported: true);
            },
          );
          return await _json(res, {'imported': n, 'rules': _rules(viewer)});
        } on FormatException catch (e) {
          throw ApiError(400, 'invalid', e.message);
        }
      case ('POST', ['rules', 'preview']):
        return _json(
          res,
          _found([
            for (final f in await auto.preview(_rule(await _body(req), viewer)))
              if (viewer.sees(f.channel)) f,
          ]),
        );
      case ('PUT', ['rules', final id]):
        final old = rule(id);
        await auto.save(_rule(await _body(req), viewer, old: old));
        return _json(res, _rules(viewer));
      case ('DELETE', ['rules', final id]):
        await auto.remove(rule(id).id);
        return _json(res, _rules(viewer));
    }
    throw _notFound;
  }

  /// A rule on all channels is a matter for those who see them all.
  bool _seesRule(_Viewer viewer, RecordRule r) {
    if (r.channelIds.any((id) => _hiddenId(viewer, id))) return false;
    if (viewer.user == null) return true;
    if (r.channelIds.isEmpty || r.groups.isNotEmpty) return false;
    return r.channelIds.every((id) {
      final c = _index?[id];
      return c != null && viewer.sees(c);
    });
  }

  /// What calls for attention. Playlists and guides are a matter for those who
  /// manage them.
  Future<List<Object?>> _alerts(_Viewer viewer) async {
    final admin = viewer.user == null;
    final sources = admin ? await _sources() : const <Map<String, Object?>>[];
    final broken = {
      for (final s in sources)
        if (s['enabled'] == true && s['error'] != null) s['id'],
    };
    final on = {
      for (final s in sources)
        if (s['enabled'] == true) s['id'],
    };
    return [
      for (final a in await recordingAlerts.read(
        reader: viewer.user?.id,
        sees: (r) => _seesRecording(viewer, r),
      ))
        a.toJson(),
      for (final s in sources)
        if (broken.contains(s['id']))
          Alert(
            id: 'source-${s['id']}',
            kind: 'source',
            title: tr(
              'The playlist “${s['name']}” does not update',
              'La playlist «${s['name']}» non si aggiorna',
            ),
            text: '${s['error']}',
          ).toJson(),
      if (admin)
        for (final o in hub.outages)
          if (on.contains(o.id) && !broken.contains(o.id))
            Alert(
              id: 'source-${o.id}',
              kind: 'source',
              title: tr(
                'The playlist “${o.name}” seems off',
                'La playlist «${o.name}» sembra spenta',
              ),
              text: tr(
                'The last ${o.channels} channels tried did not open '
                    '(${o.reason}). The source may be down, the subscription '
                    'expired, or the channels blocked in your country.',
                'Gli ultimi ${o.channels} canali provati non si sono aperti '
                    '(${o.reason}). Forse la sorgente è ferma, l\'abbonamento è '
                    'scaduto o i canali sono bloccati nel tuo Paese.',
              ),
              at: o.since,
              urgent: true,
            ).toJson(),
      if (admin)
        for (final g in await backend.guides())
          if (g.error case final error?)
            Alert(
              id: 'guide-${g.name}',
              kind: 'guide',
              title: AppServices.isPlaylistGuide(g.name)
                  ? tr(
                      'The guide of a playlist does not update',
                      'La guida di una playlist non si aggiorna',
                    )
                  : tr(
                      'The guide “${g.name}” does not update',
                      'La guida «${g.name}» non si aggiorna',
                    ),
              text: error,
            ).toJson(),
    ];
  }

  Future<Map<String, Object?>> _status(HttpRequest req) async {
    final base = _base(req);
    return {
      'ready': _index != null,
      'startedAt': _time(_started),
      'channels': _index?.channels.length ?? 0,
      'playlistUrl': '$base/playlist.m3u?token=${tokens.player}',
      'guideUrl': '$base/epg.xml.gz?token=${tokens.player}',
      'recordingSpace': {
        'free': await _free(recorder.directory),
        'minFree': recorder.minFree,
      },
      'pluginResolver': hub.resolver != null,
      'update': updates.toJson(),
      'webUrl': '$base/#entra=${tokens.control}',
      'conversion': {
        'available': await converter.available,
        'active': converter.active,
        'video': converter.heavy,
      },
      'streams': [
        for (final s in hub.active)
          {
            'channel': s.channelId,
            'name': s.name,
            'source': s.source,
            'kind': s.kind,
            'clients': s.clients,
            'bytes': s.bytes,
            'since': _time(s.since),
          },
      ],
    };
  }

  List<Object?> _recordings(HttpRequest req, _Viewer viewer) => [
    for (final r in recorder.all)
      if (_seesRecording(viewer, r))
        {
          ...r.toJson()
            ..remove('position')
            ..remove('owner')
            ..remove('size')
            ..remove('via'),
          'error': r.notice,
          'bytes': recorder.sizeOf(r),
          'paused': r.paused,
          if (r.health.bytes > 0) ...{
            'quality': r.health.quality.name,
            'rate': r.health.rate(DateTime.now()),
            'averageRate': r.health.averageRate,
            'holeCount': r.health.holeCount,
            'lostSeconds': r.health.lost.inSeconds,
            'streamErrors': r.health.errors,
          },
          'pin': ?_pinOf(viewer, r),
          'url': r.state == RecordingState.done && !_lockedRecording(viewer, r)
              ? '${_base(req)}/recordings/${r.id}?token=${viewer.token}'
              : null,
        },
  ];

  Future<void> _addRecording(Map<String, Object?> body, _Viewer viewer) async {
    final channel = _library[_text(body, 'channel') ?? ''];
    if (channel == null || !viewer.sees(channel)) {
      throw ApiError(
        400,
        'invalid',
        tr('channel: unknown channel', 'channel: canale sconosciuto'),
      );
    }
    if (viewer.locked(channel)) throw _locked;
    // Refused now with its reason, not at the hour of the recording.
    final owner = viewer.user?.id;
    if (_index!.recordingProblem(channel, hub.resolver, sees: _seenBy(owner))
        case final problem?) {
      throw ApiError(HttpStatus.unprocessableEntity, 'not_recordable', problem);
    }
    DateTime? time(String key) {
      final raw = _text(body, key);
      if (raw == null) return null;
      return DateTime.tryParse(raw) ??
          (throw ApiError(
            400,
            'invalid',
            tr('$key: invalid date', '$key: data non valida'),
          ));
    }

    final now = DateTime.now();
    final start = time('start') ?? now;
    final stop = time('stop');
    if (stop == null || !stop.isAfter(now) || !stop.isAfter(start)) {
      throw ApiError(
        400,
        'invalid',
        tr(
          'stop: a future end time is needed',
          'stop: serve un\'ora di fine futura',
        ),
      );
    }
    if (stop.difference(start) > Recorder.maxLength) {
      throw ApiError(
        400,
        'invalid',
        tr('At most 24 hours', 'Al massimo 24 ore'),
      );
    }
    // For a future recording the space is checked again when it begins.
    if (!start.subtract(recorder.before).isAfter(now)) {
      if (await recorder.spaceProblem() case final problem?) {
        throw ApiError(HttpStatus.insufficientStorage, 'space', problem);
      }
    }
    // The stream itself may say no: better to know it now than the morning after.
    RecordingCheck? check;
    final wait = start.subtract(recorder.before).difference(now);
    if (wait >= Recorder.checkMargin && _mayCheck(channel.id)) {
      try {
        check = await recorder
            .check(channel.id, owner: owner)
            .timeout(const Duration(seconds: 12));
      } on TimeoutException {
        // It is looked at again later, without making anyone wait.
      }
    }
    if (check case (:final problem?, lasting: true)) {
      throw ApiError(HttpStatus.unprocessableEntity, 'not_recordable', problem);
    }
    await recorder.add(
      check: check,
      owner: owner,
      channelId: channel.id,
      channel: channel.node.name,
      title: _text(body, 'title'),
      start: start,
      stop: stop,
    );
  }

  List<Object?> _rules(_Viewer viewer) => [
    for (final r in auto.rules)
      if (_seesRule(viewer, r))
        {
          ...r.toJson()..remove('owner'),
          'made': auto.madeBy(r.id),
          if (auto.blockedBy(r.id).isNotEmpty)
            'blocked': [
              for (final MapEntry(:key, :value) in auto.blockedBy(r.id).entries)
                {'channel': key, 'reason': value},
            ],
          'skipped': auto.skippedBy(r.id),
          'planned': recorder.all
              .where(
                (x) => x.rule == r.id && x.state == RecordingState.scheduled,
              )
              .length,
        },
  ];

  /// [old]: the rule that is being changed.
  RecordRule _rule(
    Map<String, Object?> body,
    _Viewer viewer, {
    RecordRule? old,
  }) {
    try {
      // The names come from the library, never from who writes the rule.
      final read = RecordRule.fromJson({
        ...body,
        'channelNames': null,
        'channel': null,
      }, id: old?.id ?? RecordRule.newId());
      return _checked(read, viewer, old: old);
    } on FormatException catch (e) {
      throw ApiError(400, 'invalid', e.message);
    }
  }

  /// A user chooses among the channels they see; groups and "every channel"
  /// belong to who sees them all. Channels that were already in the [old] rule
  /// and are gone stay there: they may come back. An [imported] one goes on
  /// without them, if there is something else.
  RecordRule _checked(
    RecordRule rule,
    _Viewer viewer, {
    RecordRule? old,
    bool imported = false,
  }) {
    if (viewer.user != null &&
        (rule.channelIds.isEmpty || rule.groups.isNotEmpty)) {
      throw ApiError(
        400,
        'invalid',
        tr('channelId: choose a channel', 'channelId: scegli un canale'),
      );
    }
    final ids = <String>[], names = <String>[];
    for (final id in rule.channelIds) {
      final c = _library[id];
      final before = old?.channelIds.indexOf(id) ?? -1;
      if (c == null && before >= 0) {
        ids.add(id);
        names.add(old!.channelNames.elementAtOrNull(before) ?? '');
        continue;
      }
      if (c == null || !viewer.sees(c)) {
        if (imported) continue;
        throw ApiError(
          400,
          'invalid',
          tr('channelId: unknown channel', 'channelId: canale sconosciuto'),
        );
      }
      if (viewer.locked(c)) throw _locked;
      ids.add(id);
      names.add(c.node.name);
    }
    // For channels that are all missing it would record everywhere.
    if (ids.isEmpty && rule.channelIds.isNotEmpty && rule.groups.isEmpty) {
      throw ApiError(
        400,
        'invalid',
        tr(
          'The rule “${rule.name}” is for channels that are not here',
          'La regola «${rule.name}» è per canali che qui non ci sono',
        ),
      );
    }
    return RecordRule.fromJson({
      ...rule.toJson(),
      'channelIds': ids,
      'channelNames': names,
      'owner': viewer.user?.id,
      'withoutPin': viewer.lock != null,
    });
  }

  static List<Object?> _found(List<FoundProgramme> all) => [
    for (final f in all.take(200))
      {
        'channelId': f.channel.id,
        'channel': f.channel.node.name,
        'title': AutoRecorder.titleOf(f.programme),
        'start': _time(f.start),
        'stop': _time(f.stop),
      },
  ];

  /// Search in the guide, for the next 14 days.
  Future<List<Object?>> _search(HttpRequest req, _Viewer viewer) async {
    final text = (req.uri.queryParameters['q'] ?? '').trim();
    if (text.length < 2) {
      throw ApiError(
        400,
        'invalid',
        tr('q: type at least two letters', 'q: scrivi almeno due lettere'),
      );
    }
    final now = DateTime.now();
    return _found(
      await findProgrammes(
        backend,
        viewer.filter(_library),
        ProgrammeQuery(text, everywhere: true),
        from: now,
        to: now.add(const Duration(days: 14)),
      ),
    );
  }

  /// Programme that takes up the longest part of a recording (this way the
  /// extra minutes before and after do not change the name).
  Future<String?> _titleFor(String id, DateTime from, DateTime to) async {
    final c = _index?[id];
    final key = c == null ? null : _guideKey(c);
    if (key == null) return null;
    final found = await backend.programmes([key], from, to);
    String? best;
    var longest = Duration.zero;
    for (final p in found[key] ?? const <EpgProgramme>[]) {
      final stop = p.stop ?? p.start.add(EpgStore.fallbackDuration);
      final a = p.start.isAfter(from) ? p.start : from;
      final b = stop.isBefore(to) ? stop : to;
      if (b.difference(a) > longest) {
        longest = b.difference(a);
        best = p.title;
      }
    }
    return best;
  }

  static NowNextKey? _guideKey(ServedChannel c) {
    final v = c.node.primary;
    final id = v.epgId;
    return id == null
        ? null
        : (tvgId: id, shift: parseTvgShift(v.entry.attribute('tvg-shift')));
  }

  /// The logo of a channel and, in `logos`, the other places to try if it is
  /// gone.
  static Map<String, Object?> _logosOf(
    ChannelVariant v,
    Map<String, List<String>> others,
  ) {
    final all = [?v.entry.tvgLogo, ...?others[v.logoKey]];
    return {
      'logo': all.firstOrNull,
      if (all.length > 1) 'logos': all.sublist(1),
    };
  }

  /// Without [guide] what is on air is missing: for all the channels together it
  /// takes long.
  Future<List<Object?>> _channels({bool guide = true}) async {
    final index = _library;
    final keys = {
      if (guide)
        for (final c in index.channels) ?_guideKey(c),
    };
    final now = await backend.nowNext(keys, DateTime.now());
    final logos = await backend.channelLogos();
    final pace = Pace(), out = <Object?>[];
    for (final c in index.channels) {
      out.add({
        'id': c.id,
        'name': c.node.name,
        'group': c.group,
        ..._logosOf(c.node.primary, logos),
        'number': index.numbers.of(c.node) ?? c.node.primary.entry.tvgChno,
        'guideId': c.node.primary.epgId,
        'variants': c.node.variants.length,
        'drm': ?c.protection.code,
        'relayed': c.relayable(hub.resolver).isNotEmpty,
        'recordFrom': ?_openVersion(c, null),
        'now': _programme(now[_guideKey(c)]?.now),
        'next': _programme(now[_guideKey(c)]?.next),
      });
      await pace.rest();
    }
    return out;
  }

  /// Lists of channels being prepared, by who asked for them: several devices
  /// that come together share the work.
  final _preparing = <Object, Future<Uint8List>>{};

  Future<Uint8List> _tvChannelList(
    _Viewer viewer, {
    required bool all,
    required bool drm,
  }) {
    Future<Uint8List> prepare() async =>
        jsonInPieces(await _tvChannels(viewer, all: all, drm: drm));
    // What parental control shows depends on the moment and on who unlocked it.
    if (viewer.lock != null || viewer.grant != null) return prepare();
    final who = (_library, viewer.user, all, drm);
    return _preparing[who] ??= prepare().whenComplete(
      () => unawaited(_preparing.remove(who)),
    );
  }

  /// Channels the TV can see. The numbers follow the rule of [ChannelNumbers]:
  /// with `numbered` false the position in the list applies.
  ///
  /// With [all] there are also those that cannot be seen, with the reason:
  /// whoever watches from the browser must not wonder where they went. With
  /// [drm] also the protected ones: the page has the official DRM module.
  Future<Map<String, Object?>> _tvChannels(
    _Viewer viewer, {
    bool all = false,
    bool drm = false,
  }) async {
    final listed = _library.channels;
    final logos = await backend.channelLogos();
    final numbers = _library.numbers;
    final several = severalOrigins(listed.where(viewer.sees));
    final under =
        viewer.lock ??
        (viewer.grant == null ? null : parental.on(lists.library));
    List<ChannelVariant> playable(ServedChannel c) =>
        drm ? c.openable(hub.resolver) : c.relayable(hub.resolver);
    final channels = <Object?>[];
    final pace = Pace();
    final seen = <ChannelKey>{};
    // For each playlist's "All": positions in the list being sent.
    final sent = <String, List<_Sent>>{};
    // Open streams by `tvg-id` and name, for the same channel on YouTube.
    const names = NameNormalizer();
    final open = <String, String>{};
    final onYoutube = <(Map<String, Object?>, String)>[];
    var skipped = 0;
    for (final c in listed) {
      await pace.rest();
      if (!viewer.sees(c)) continue;
      final official = c.official;
      final closed = playable(c).isEmpty;
      if (closed && official == null) {
        skipped++;
        if (!all) continue;
      }
      final primary = c.node.primary;
      final versions = c.node.variants.length < 2
          ? const <ServedChannel>[]
          : [
              for (final v in c.versions)
                if (playable(v).firstOrNull == v.chosen) v,
            ];
      final variants = [
        for (final v in versions)
          {
            'id': v.chosen == primary ? c.id : v.id,
            'name': v.chosen!.title,
            if (several) 'from': v.chosen!.origin,
            'kind': tvKind(v, hub.resolver),
            'drm': ?v.chosen!.protection.code,
            'safe': v.chosen!.failoverClass == primary.failoverClass,
          },
      ];
      (sent[primary.source.id] ??= []).add((
        at: channels.length,
        channel: c,
        from: several ? primary.origin : null,
        variants: variants,
      ));
      final row = <String, Object?>{
        'id': c.id,
        'name': c.node.name,
        'number': numbers.of(c.node),
        'group': c.group,
        if (several) 'from': primary.origin,
        ..._logosOf(primary, logos),
        'kind': tvKind(c, hub.resolver),
        if (all) 'blocked': ?_blocked(c),
        'drm': ?c.protection.code,
        // `false`: blocked, but now unlocked for whoever is asking.
        if (under?.locks(c.node.key) ?? false) 'pin': viewer.lock != null,
        'recordFrom': ?_openVersion(c, viewer.user?.id),
        if (vpn.enabled) 'vpn': ?vpn.profileOf(primary.route)?.name,
        // It does not go through the server: the TV opens the official app or
        // page.
        if (closed && !viewer.locked(c)) 'official': ?official?.toLink(),
        // Already shown in another group.
        if (!seen.add(c.node.key)) 'again': true,
        // The first is the channel itself: the server changes it by itself if
        // it drops.
        if (versions.length > 1) 'variants': variants,
        // By hand, on the server: data saving leaves it alone.
        if (versions.length > 1 && c.node.chosen) 'chosen': true,
        if (c.replay case (_, final info))
          'replayDays': info.days ?? CatchupInfo.defaultDays,
      };
      channels.add(row);
      if (primary.tvgId case final id?) {
        final who = '${id.toLowerCase()}\n${names.identityKey(primary.title)}';
        if (closed && official != null) {
          onYoutube.add((row, who));
        } else if (!closed &&
            !primary.entry.streamUrl.startsWith('plugin:') &&
            c.protection.code == null &&
            !c.node.geoBlocked) {
          open.putIfAbsent(who, () => c.id);
        }
      }
    }
    for (final (row, who) in onYoutube) {
      if (open[who] case final id?) row['twin'] = id;
    }
    return {
      'channels': channels,
      'playlists': [for (final list in sent.values) _everything(list)],
      'numbered': listed.any((c) => numbers.of(c.node) != null),
      'skipped': skipped,
      'parental': ?_parentalState(viewer),
      // What this device can do, besides watching.
      'features': {
        'recordings': viewer.user?.recordings ?? true,
        'films': films.any && (viewer.user?.films ?? true),
        'vpn': viewer.user == null && vpn.profiles.isNotEmpty,
        'parental': viewer.user == null,
      },
    };
  }

  /// A playlist's "All", with the rule of [allInOrder]: positions in
  /// `channels`. A channel in several groups also has the versions from all of
  /// them.
  Map<String, Object?> _everything(List<_Sent> list) {
    final numbers = _library.numbers;
    final source = list.first.channel.node.primary.source;
    final lcn = lists.view.lists.containsKey(source.id);
    final all = allInOrder(
      list,
      node: (c) => c.channel.node,
      numberOf: numbers.of,
      numbered: lcn ? (c) => numbers.own.containsKey(c.key.value) : null,
    );
    return {
      'id': source.id,
      'name': source.name,
      'order': lcn
          ? AllOrder.lcn.name
          : numbers.of(all.first.first.channel.node) != null
          ? AllOrder.number.name
          : AllOrder.list.name,
      'channels': [
        for (final parts in all)
          // An occurrence the server cannot open is not a version.
          switch ([
            for (final p in parts)
              if (_opens(p.channel)) p,
          ]) {
            [] => parts.first.at,
            [final one] => one.at,
            final some => {'at': some.first.at, 'variants': _versions(some)},
          },
      ],
    };
  }

  bool _opens(ServedChannel c) =>
      c.official != null || c.relayable(hub.resolver).isNotEmpty;

  List<Object?> _versions(List<_Sent> parts) {
    final id = parts.first.channel.node.primary.tvgId;
    // The official players after the open streams, if it is the same channel.
    final free = <Object?>[], official = <Object?>[], blocked = <Object?>[];
    for (final p in parts) {
      final node = p.channel.node;
      // Without the same `tvg-id` an equal name is not enough to switch to
      // another version automatically.
      final sure =
          identical(p, parts.first) || (id != null && node.primary.tvgId == id);
      final outside = p.channel.relayable(hub.resolver).isEmpty;
      (node.geoBlocked
              ? blocked
              : sure && outside
              ? official
              : free)
          .addAll([
            if (p.variants.length > 1)
              for (final v in p.variants)
                {...v, 'safe': sure && v['safe'] == true}
            else
              {
                'id': p.channel.id,
                'name': node.primary.title,
                // Other playlists of the same "All" may be joined here.
                'from': ?p.from,
                'kind': tvKind(p.channel, hub.resolver),
                'drm': ?node.primary.protection.code,
                if (outside) 'official': ?p.channel.official?.toLink(),
                'safe': sure,
              },
          ]);
    }
    return [...free, ...official, ...blocked];
  }

  /// Why the server cannot give a channel to a browser (`null` = it can).
  String? _blocked(ServedChannel c) {
    if (c.official != null) return null;
    final v = c.relayable(hub.resolver).firstOrNull;
    final url = (v ?? c.node.primary).entry.streamUrl.trim();
    if (v != null) return null;
    if (c.node.primary.drm != null) return 'drm';
    return url.startsWith('plugin:') ? 'plugin' : 'protocol';
  }

  /// Now and next, only for the channels on screen (`ids`).
  Future<Map<String, Object?>> _tvNow(HttpRequest req, _Viewer viewer) async {
    final index = _library;
    final ids = (req.uri.queryParameters['ids'] ?? '').split(',').take(50);
    final keys = {
      for (final id in ids)
        if (index[id] case final c? when viewer.sees(c)) id: ?_guideKey(c),
    };
    final now = await backend.nowNext(keys.values.toSet(), DateTime.now());
    return {
      for (final MapEntry(key: id, value: key) in keys.entries)
        id: {
          'now': _programme(now[key]?.now),
          'next': _programme(now[key]?.next),
        },
    };
  }

  /// Programmes between `from` and `to` (one day at most) of several channels
  /// (`ids`):
  /// the grid guide asks for one screenful at a time.
  Future<Map<String, Object?>> _tvGuide(HttpRequest req, _Viewer viewer) async {
    final index = _library;
    final ids = (req.uri.queryParameters['ids'] ?? '').split(',').take(50);
    final keys = {
      for (final id in ids)
        if (index[id] case final c? when viewer.sees(c)) id: ?_guideKey(c),
    };
    final from = _queryTime(req, 'from', DateTime.now());
    final wanted = _queryTime(req, 'to', from.add(const Duration(hours: 6)));
    final last = from.add(const Duration(days: 1));
    final found = await backend.programmes(
      keys.values.toSet().toList(),
      from,
      wanted.isBefore(last) ? wanted : last,
    );
    return {
      for (final MapEntry(key: id, value: key) in keys.entries)
        id: [
          for (final p in found[key] ?? const <EpgProgramme>[]) _programme(p),
        ],
    };
  }

  static DateTime _queryTime(HttpRequest req, String name, DateTime fallback) {
    final raw = req.uri.queryParameters[name];
    if (raw == null) return fallback;
    return DateTime.tryParse(raw) ??
        (throw ApiError(
          400,
          'invalid',
          tr('$name: invalid date', '$name: data non valida'),
        ));
  }

  /// The administrator types the code shown by the TV; with `user` the TV sees
  /// only what that user sees.
  void _pairTv(Map<String, Object?> body) {
    final code = (_text(body, 'code') ?? '').replaceAll(RegExp(r'\s'), '');
    final id = _text(body, 'user');
    final token = id == null
        ? tokens.player
        : (users[id] ?? (throw _notFound)).token;
    if (!pairing.approve(code, token, control: _controlFor(token))) {
      throw ApiError(
        404,
        'code',
        tr(
          'Code not found: check the one the TV is showing now',
          'Codice non trovato: controlla quello che la TV mostra adesso',
        ),
      );
    }
  }

  Future<List<Object?>> _guide(
    HttpRequest req,
    String id,
    _Viewer viewer,
  ) async {
    final channel = _library[id];
    if (channel == null || !viewer.sees(channel)) throw _notFound;
    final key = _guideKey(channel);
    if (key == null) return const [];
    final from = _queryTime(req, 'from', DateTime.now());
    final to = _queryTime(req, 'to', from.add(const Duration(days: 1)));
    final found = await backend.programmes([key], from, to);
    return [
      for (final p in found[key] ?? const <EpgProgramme>[]) _programme(p),
    ];
  }

  static Map<String, Object?>? _programme(EpgProgramme? p) => p == null
      ? null
      : {
          'title': p.title,
          'start': _time(p.start),
          'stop': _time(p.stop),
          'description': p.descriptions.firstOrNull?.value,
        };

  static String? _time(DateTime? t) => t?.toUtc().toIso8601String();

  // ---------------------------------------------------------------- sources

  Future<List<Map<String, Object?>>> _sources() async {
    final all = await _readSources(backend);
    return [
      for (final (s, st) in all)
        {
          'id': s.id,
          'name': s.name,
          'kind': s.kind.name,
          'location': redactUrl(s.location),
          'enabled': s.enabled,
          'pending': lists.isPending(s.id),
          'priority': s.priority,
          'refreshHours': s.refreshInterval == null
              ? null
              : s.refreshInterval!.inMinutes / 60,
          'entries': st?.entries,
          'checkedAt': _time(st?.checkedAt),
          'updatedAt': _time(st?.updatedAt),
          'error': _latest?.errors[s.id] ?? st?.error,
        },
    ];
  }

  Future<Map<String, Object?>> _source(String id) async =>
      (await _sources()).where((s) => s['id'] == id).firstOrNull ??
      (throw _notFound);

  /// Version and updates of the WorldLiveTV add-on, for the administrators.
  Future<void> _addon(
    HttpResponse res,
    Future<WltvAddonStatus> Function(WltvAddon addon) action,
  ) async {
    final addon = _worldLive();
    if (addon is! WltvAddon) throw _notFound;
    try {
      await _json(res, (await action(addon as WltvAddon)).toJson());
    } on WltvException catch (e) {
      throw ApiError(502, 'worldlive', e.message);
    }
  }

  /// The WorldLiveTV component, if the server has one: it is the one that gives
  /// the list of the lists and puts together their address.
  WltvCatalog _worldLive() => switch (hub.resolver) {
    final WltvCatalog catalog => catalog,
    _ => throw ApiError(
      409,
      'no_worldlive',
      tr(
        'This server lacks the WorldLiveTV component, which opens these '
            'channels. Add it once, where you installed the server, with: '
            'install/server-linux.sh --update --worldlivetv (Docker: install/server-docker.sh '
            '--update --worldlivetv). In a Proxmox container, from the Shell '
            'of the node and with its number: pct exec NUMBER -- /root/Palinsestra/install/server-linux.sh '
            '--update --worldlivetv',
        'Su questo server manca il componente WorldLiveTV, che apre questi '
            'canali. Si aggiunge una volta sola, dove hai installato il server, '
            'con: install/server-linux.sh --update --worldlivetv (Docker: '
            'install/server-docker.sh --update --worldlivetv). In un container '
            'di Proxmox, dalla Shell del nodo e col suo numero: pct exec NUMERO '
            '-- /root/Palinsestra/install/server-linux.sh --update --worldlivetv',
      ),
    ),
  };

  /// Adds the WorldLiveTV list with the chosen lists and groups:
  /// `picks` = `{list id: [group ids]}`, no group = the whole list.
  Future<String> _addWorldLive(Map<String, Object?> body) async {
    final picks = <String, Set<String>>{};
    if (body['picks'] case final Map<String, Object?> raw) {
      for (final MapEntry(:key, :value) in raw.entries) {
        picks[key] = {
          if (value is List)
            for (final g in value) '$g',
        };
      }
    }
    if (picks.isEmpty) {
      throw ApiError(
        400,
        'invalid',
        tr('picks: choose at least one list', 'picks: scegli almeno una lista'),
      );
    }
    final String url;
    try {
      url = await _worldLive().listUrl(picks);
    } on WltvException catch (e) {
      throw ApiError(502, 'worldlive', e.message);
    }
    final all = await _worldLiveChosen();
    var id = _text(body, 'id', max: 64);
    if (id != null) {
      if (!all.containsKey(id)) throw _notFound;
      await _editSource(id, {'location': url});
      unawaited(backend.refreshNow(sourceId: id).then(_apply, onError: (_) {}));
    } else {
      id = await _addSource({'name': 'WorldLiveTV', 'location': url});
    }
    all[id] = {for (final e in picks.entries) e.key: e.value.toList()};
    writeJsonFile(_worldLiveFile, all);
    return id;
  }

  /// Choices of lists and groups of the WorldLiveTV playlists (no address).
  File get _worldLiveFile => File('${config.dataDir.root}/worldlive.json');

  Future<Map<String, Object?>> _worldLiveChosen() async {
    Map<String, Object?> saved;
    try {
      saved =
          jsonDecode(_worldLiveFile.readAsStringSync()) as Map<String, Object?>;
    } on Object {
      return {}; // no file, or unreadable
    }
    final ids = {for (final e in await _readSources(backend)) e.$1.id};
    return saved..removeWhere((id, _) => !ids.contains(id));
  }

  Future<String> _addSource(Map<String, Object?> body) async {
    // An Xtream Codes login, instead of an address.
    final XtreamLogin? xtream;
    if (_text(body, 'server', max: 4096) case final address?) {
      xtream = ListManager.xtreamLogin(
        address,
        _text(body, 'username') ?? '',
        _text(body, 'password') ?? '',
      );
      await xtream.check();
    } else {
      xtream = null;
    }
    var location = xtream?.apiUrl ?? _text(body, 'location', max: 4096);
    if (location == null) {
      throw ApiError(
        400,
        'invalid',
        tr('location: required field', 'location: campo obbligatorio'),
      );
    }
    final youtube = YoutubeChannel.isLink(location);
    String? title;
    if (youtube) {
      final found = await ListManager.youtube(
        location,
        _text(body, 'name') ?? '',
      );
      location = found.link;
      title = found.name;
    }
    final id =
        _text(body, 'id', max: 64) ??
        's${DateTime.now().microsecondsSinceEpoch}';
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ApiError(
        400,
        'invalid',
        tr(
          'id: only letters, digits, - and _',
          'id: solo lettere, cifre, - e _',
        ),
      );
    }
    final all = await _readSources(backend);
    // The id names the cache file: on Windows case does not count.
    if (all.any((e) => e.$1.id.toLowerCase() == id.toLowerCase())) {
      throw ApiError(
        409,
        'exists',
        tr(
          'There is already a playlist with that id',
          'Esiste già una playlist con quell\'id',
        ),
      );
    }
    final (kind, saved) = await _location(id, location);
    final hours = _hours(body);
    await backend.saveSource(
      PlaylistSource(
        id: id,
        name:
            _text(body, 'name') ??
            title ??
            xtream?.base.host ??
            'Playlist ${all.length + 1}',
        kind: kind,
        location: saved,
        priority: all.length,
        userAgent: _text(body, 'userAgent'),
        refreshInterval: kind == SourceKind.url
            ? hours ??
                  (youtube ? YoutubeChannel.refresh : const Duration(hours: 12))
            : null,
      ),
    );
    if (_typed<bool>(body, 'choose') ?? false) {
      // Nothing gets in until someone chooses what to import.
      _apply(await backend.setSourceFilter(id, const SourceFilter.pending()));
    }
    _apply(await backend.refreshNow(sourceId: id));
    return id;
  }

  Future<void> _editSource(String id, Map<String, Object?> body) async {
    final all = await _readSources(backend);
    final old = all.where((e) => e.$1.id == id).firstOrNull?.$1;
    if (old == null) throw _notFound;
    var next = old.copyWith(
      name: _text(body, 'name'),
      enabled: _typed<bool>(body, 'enabled'),
      priority: _typed<int>(body, 'priority'),
      refreshInterval: _hours(body),
      userAgent: _text(body, 'userAgent'),
    );
    if (_text(body, 'location', max: 4096) case final location?) {
      if (old.kind == SourceKind.derived) {
        throw ApiError(
          400,
          'invalid',
          tr(
            'A derived playlist has no address',
            'Una playlist derivata non ha un indirizzo',
          ),
        );
      }
      // The old address's login does not go to the new one.
      if (!SourceCredentials.placeholder.hasMatch(location) &&
          location != old.location) {
        await backend.credentials.delete(id);
      }
      final (kind, saved) = await _location(id, location);
      next = next.copyWith(kind: kind, location: saved);
    }
    _apply(await backend.editSource(next));
  }

  /// Checks an address and removes its credentials (saved separately with key
  /// [credentialKey]).
  Future<(SourceKind, String)> _location(
    String credentialKey,
    String raw,
  ) async {
    final text = directDownloadUrl(raw);
    if (!isRemoteUrl(text)) {
      return (SourceKind.file, _playlistFile(text));
    }
    final extracted = extractCredentials(text);
    if (extracted.credentials case final c?) {
      // Placeholders typed by hand are not credentials to save.
      if (!SourceCredentials.placeholder.hasMatch(text)) {
        await backend.credentials.write(credentialKey, c);
        return (SourceKind.url, extracted.template);
      }
    }
    return (SourceKind.url, text);
  }

  /// Files allowed only inside [ServerConfig.playlistDir], links included:
  /// whoever has the token must not be able to read anything else from the
  /// disk.
  String _playlistFile(String name) {
    final outside = ApiError(
      400,
      'invalid',
      tr(
        'An http, ftp or webdav address is needed, or a file in the playlist '
            'folder',
        'Serve un indirizzo http, ftp o webdav, o un file nella cartella delle playlist',
      ),
    );
    try {
      final root = Directory(config.playlistDir).resolveSymbolicLinksSync();
      final file = File.fromUri(Directory(root).uri.resolveUri(Uri.file(name)))
          .resolveSymbolicLinksSync();
      if (!file.startsWith('$root${Platform.pathSeparator}')) throw outside;
      return file;
    } on FileSystemException {
      throw outside;
    }
  }

  // ----------------------------------------------------------------- guides

  Future<List<Object?>> _guides() async => [
    for (final g in await backend.guides())
      {
        'name': g.name,
        'location': redactUrl(g.feed?.location ?? ''),
        'fromPlaylist': AppServices.isPlaylistGuide(g.name),
        'checkedAt': _time(g.checkedAt),
        'importedAt': _time(g.importedAt),
        'error': g.error,
      },
  ];

  Future<void> _addGuide(Map<String, Object?> body) async {
    final name = _text(body, 'name');
    final location = _text(body, 'location', max: 4096);
    if (name == null || location == null) {
      throw ApiError(
        400,
        'invalid',
        tr('name and location are needed', 'Servono name e location'),
      );
    }
    if (name.contains('/') || AppServices.isPlaylistGuide(name)) {
      throw ApiError(
        400,
        'invalid',
        tr('name: name not allowed', 'name: nome non ammesso'),
      );
    }
    if ((await backend.guides()).any((g) => g.name == name)) {
      throw ApiError(
        409,
        'exists',
        tr(
          'There is already a guide with that name',
          'Esiste già una guida con quel nome',
        ),
      );
    }
    final (kind, saved) = await _location(
      AppServices.epgCredentialKey(name),
      location,
    );
    await backend.saveGuide(
      EpgFeed(
        name: name,
        kind: kind == SourceKind.file ? EpgFeedKind.file : EpgFeedKind.url,
        location: saved,
        refreshInterval: _hours(body) ?? const Duration(hours: 12),
      ),
    );
  }

  // ---------------------------------------------------- settings and users

  /// Requests the update, if it is the right moment: never during a recording,
  /// because at the end the server restarts.
  void _runUpdate() {
    if (!updates.canRun) {
      throw ApiError(
        409,
        'update_manual',
        tr(
          'This server cannot update itself from the page: use the command '
              'written below',
          'Questo server non può aggiornarsi dalla pagina: usa il comando '
              'scritto qui sotto',
        ),
      );
    }
    if (updates.running) {
      throw ApiError(
        409,
        'update_running',
        tr('Already updating', 'Sto già aggiornando'),
      );
    }
    if (recorder.all.any((r) => r.state == RecordingState.recording)) {
      throw ApiError(
        409,
        'recording',
        tr(
          'A recording is in progress: at the end of the update the server '
              'restarts and would interrupt it. Try again when it is over',
          'C\'è una registrazione in corso: alla fine dell\'aggiornamento il '
              'server si riavvia e la interromperebbe. Riprova quando è finita',
        ),
      );
    }
    try {
      updates.ask();
    } on FileSystemException {
      throw ApiError(
        500,
        'update_request',
        tr(
          'Cannot ask for the update: use the command written below',
          'Non riesco a chiedere l\'aggiornamento: usa il comando scritto qui '
              'sotto',
        ),
      );
    }
  }

  void _changeSettings(Map<String, Object?> body) {
    try {
      settings.update(body);
    } on FormatException catch (e) {
      throw ApiError(400, 'invalid', e.message);
    }
    recorder
      ..directory = settings.recordingsDir
      ..minFree = settings.minFreeGb * 1000000000
      ..before = Duration(minutes: settings.marginBefore)
      ..after = Duration(minutes: settings.marginAfter);
    backup
      ..every = Duration(hours: settings.backupHours)
      ..keep = settings.backupKeep;
  }

  /// Channel groups in tree order, containers included.
  List<String> _groups() => {
    for (final c in _library.channels)
      for (var n = 1; n <= c.group.length; n++)
        ServerUser.groupName(c.group.take(n)),
  }.toList();

  static ApiError get _noName => ApiError(
    400,
    'invalid',
    tr('name: a name is needed', 'name: serve un nome'),
  );

  String? _userName(Map<String, Object?> body, {String? except}) {
    final name = _text(body, 'name', max: 60);
    if (name != null && users.nameTaken(name, except: except)) {
      throw ApiError(
        409,
        'exists',
        tr(
          'There is already a user with that name',
          'Esiste già un utente con quel nome',
        ),
      );
    }
    return name;
  }

  void _editUser(String id, Map<String, Object?> body) {
    final user = users[id] ?? (throw _notFound);
    final hidden = _typed<List<Object?>>(body, 'hiddenGroups');
    if (hidden != null &&
        (hidden.length > 5000 || hidden.any((g) => g is! String))) {
      throw ApiError(
        400,
        'invalid',
        tr('hiddenGroups: invalid list', 'hiddenGroups: elenco non valido'),
      );
    }
    users.save(
      user.copyWith(
        name: _userName(body, except: id),
        hiddenGroups: hidden?.cast<String>().toSet(),
        recordings: _typed<bool>(body, 'recordings'),
        films: _typed<bool>(body, 'films'),
        record: _typed<bool>(body, 'record'),
        providerLinks: _typed<bool>(body, 'providerLinks'),
      ),
    );
    _cutUsers();
  }

  List<Object?> _users(HttpRequest req) {
    final base = _base(req);
    return [
      for (final u in users.all)
        {
          'id': u.id,
          'name': u.name,
          'hiddenGroups': u.hiddenGroups.toList(),
          'recordings': u.recordings,
          'films': u.films,
          'record': u.record,
          'providerLinks': u.providerLinks,
          'playlistUrl': '$base/playlist.m3u?token=${u.token}',
          'guideUrl': '$base/epg.xml.gz?token=${u.token}',
          // After "#" the address never reaches a server or a log.
          'webUrl': '$base/#entra=${_controlFor(u.token) ?? u.token}',
        },
    ];
  }

  List<Object?> _backups() => [
    for (final f in backup.existing().reversed)
      {
        'name': f.uri.pathSegments.last,
        'bytes': f.lengthSync(),
        'at': _time(f.lastModifiedSync()),
      },
  ];

  // ------------------------------------------------------------------- body

  static Future<Map<String, Object?>> _body(
    HttpRequest req, {
    int max = 64 * 1024,
  }) async {
    final bytes = <int>[];
    await for (final chunk in req) {
      bytes.addAll(chunk);
      if (bytes.length > max) {
        throw ApiError(
          413,
          'too_large',
          tr('Request too large', 'Richiesta troppo grande'),
        );
      }
    }
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is Map<String, Object?>) return data;
    } on FormatException {
      // Below.
    }
    throw ApiError(
      400,
      'invalid',
      tr('A JSON object is needed', 'Serve un oggetto JSON'),
    );
  }

  static T? _typed<T extends Object>(Map<String, Object?> body, String key) {
    final v = body[key];
    if (v == null) return null;
    return v is T
        ? v
        : throw ApiError(
            400,
            'invalid',
            tr('$key: invalid type', '$key: tipo non valido'),
          );
  }

  static String? _text(Map<String, Object?> body, String key, {int max = 200}) {
    final v = _typed<String>(body, key)?.trim();
    if (v == null || v.isEmpty) return null;
    if (v.length > max || v.contains(RegExp(r'[\x00-\x1f]'))) {
      throw ApiError(
        400,
        'invalid',
        tr('$key: invalid value', '$key: valore non valido'),
      );
    }
    return v;
  }

  static Duration? _hours(Map<String, Object?> body) {
    final h = _typed<num>(body, 'refreshHours');
    if (h == null) return null;
    if (h < 0.5 || h > 24 * 30) {
      throw ApiError(
        400,
        'invalid',
        tr('refreshHours: between 0.5 and 720', 'refreshHours: tra 0,5 e 720'),
      );
    }
    return Duration(minutes: (h * 60).round());
  }
}

/// Who is watching: the token to write in their addresses and, if it is not the
/// common one, the user.
final class _Viewer {
  const _Viewer(
    this.token,
    this.user, {
    this.control = false,
    String? own,
    this.lock,
    this.grant,
  }) : own = own ?? token;

  /// With the PIN typed: the temporary token goes in the addresses.
  _Viewer unlocked(ParentalGrant g) =>
      _Viewer(g.token, user, control: control, own: own, grant: g);

  _Viewer get onlyWatching => _Viewer(token, user);

  _Viewer lockedBy(ParentalView lock) =>
      _Viewer(own, user, control: control, lock: lock);

  final String token;

  /// Like [token], but never the temporary one.
  final String own;

  /// What parental control blocks (`null` = off, unlocked or not for them).
  final ParentalView? lock;
  final ParentalGrant? grant;

  bool locked(ServedChannel c) => lock?.locks(c.node.key) ?? false;
  final ServerUser? user;

  /// Can record.
  final bool control;

  bool sees(ServedChannel c) =>
      (user?.sees(c) ?? true) && !(lock?.hides(c.node.key) ?? false);

  ChannelIndex filter(ChannelIndex index) =>
      user == null && lock == null ? index : index.where(sees);
}

/// Something under way that may have to be interrupted: parental control, a user
/// who is no longer there.
final class _Watching {
  _Watching(this.viewer, this.locked, this.cut, [this.channel]);

  final _Viewer viewer;
  final bool Function(ParentalView lock) locked;
  final void Function() cut;

  /// The channel, unless it is a film or a recording.
  final ServedChannel? channel;
}

// Standalone functions: closures sent to the databases' isolate must not carry
// the server along (sockets and timers cannot be transferred).

Future<List<(PlaylistSource, SourceStatus?)>> _readSources(Backend b) => b.run(
  (s) => [
    for (final p in s.library.sources()) (p, s.library.sourceStatus(p.id)),
  ],
);

/// A channel sent to the TV: position in the list and versions.
typedef _Sent = ({
  int at,
  ServedChannel channel,
  String? from,
  List<Map<String, Object?>> variants,
});
