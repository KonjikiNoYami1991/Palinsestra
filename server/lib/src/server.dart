// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';

import 'access.dart';
import 'backup.dart';
import 'config.dart';
import 'convert.dart';
import 'devices.dart';
import 'films.dart';
import 'hls_js.dart';
import 'lists.dart';
import 'mpegts_js.dart';
import 'settings.dart';
import 'shared_state.dart';
import 'tv.dart';
import 'tv_page.dart';
import 'updates.dart';
import 'users.dart';
import 'vault.dart';
import 'viewing.dart';
import 'vpn_keys.dart';
import 'web_page.dart';

/// Errore da mandare al client come JSON.
final class ApiError implements Exception {
  const ApiError(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;
}

/// Il server: API, playlist, guida, stream e pagina di amministrazione.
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

  /// Avvia il server. Risponde subito; le playlist si caricano intanto.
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
      // Un disco scollegato o in sola lettura non deve impedire l'avvio.
      log('La cartella delle playlist non è raggiungibile');
    }
    final root = config.dataDir.root;
    final settings = ServerSettings.load(
      config,
      File('$root/settings.json'),
      log,
    );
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
        // `no_proxy` inganna solo mpv, che qui non c'è.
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
      (r) => unawaited(server._handle(r)),
      onError: (Object e) => log('Errore di rete: $e'),
    );
    server.ready = server._load();
    unawaited(server.ready.then((_) => server.devices.start()));
    server.backup.start();
    server.updates.start();
    server.films.start();
    unawaited(server.ready.then((_) => server._checkFilms()));
    server.recorder.start();
    // Le regole aspettano la libreria: gli identificativi dei canali.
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

  /// Le VPN del server, le stesse dell'app: valgono per ciò che il server
  /// scarica e inoltra, quindi per ogni dispositivo che ci si collega.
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
    streamUrl: (id) =>
        _self.replace(path: '/stream/$id', query: 'token=${tokens.player}'),
  );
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

  /// Versione installata, versioni nuove e richiesta di aggiornare.
  late final ServerUpdates updates = ServerUpdates(
    install: config.installFile == null
        ? null
        : ServerInstall.read(File(config.installFile!)),
    request: File('${config.dataDir.root}/update-request'),
    jobDir: Directory(config.updateDir),
    hours: () => settings.updateHours,
    log: _log,
  );

  /// Mette Palinsestra sulle TV e la dà da scaricare ai telefoni.
  late final TvInstaller installer = TvInstaller(
    folder: Directory('${config.dataDir.root}/installers'),
    helper: _vpnHelper,
    log: _log,
  );
  Timer? _installerIdle;

  /// Prepara per i browser i flussi che da soli non leggono.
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

  /// Chiave di ffmpeg, che legge dal server stesso: vive solo in memoria, così
  /// nell'elenco dei processi non compare mai un token vero.
  final _inside = newToken();
  final _listsPage = ListsPageTokens();
  final pairing = TvPairing();
  final HttpServer _http;
  final void Function(String message) _log;
  final Future<int?> Function(String directory) _free;
  final SecretStore _deviceKeys;
  final Duration _syncEvery;
  final String? _vpnHelper;
  final _started = DateTime.now();
  late final StreamSubscription<LibraryUpdate> _updates;

  /// Finito il primo caricamento delle playlist.
  late final Future<void> ready;

  /// `null` finché la libreria non è pronta: meglio dire "riprova" che dare
  /// a un player una playlist vuota.
  ChannelIndex? _index;
  LibraryUpdate? _latest;
  GroupNode? _tree;

  int get port => _http.port;

  /// Il server visto da questa macchina.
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
      // Prima di qualunque download: ognuno deve sapere da dove passare.
      await vpn.start();
      _apply(await backend.start());
      _log('Libreria pronta: ${_index?.channels.length ?? 0} canali');
    } on Object catch (e) {
      _log('Caricamento della libreria non riuscito: $e');
    }
  }

  void _apply(LibraryUpdate u) {
    if (_latest case final old? when u.seq <= old.seq) return;
    _latest = u;
    lists.take(u);
    _reindex(fresh: u.library != null);
  }

  /// La libreria, l'ordine dei gruppi o i numeri sono cambiati.
  void _reindex({bool fresh = true}) {
    if (lists.library case final library? when fresh) {
      _index = ChannelIndex.of(
        library,
        groupOrder: lists.groupOrder,
        numbers: ChannelNumbers(lists.numbers),
      );
      _tree = library.root;
    }
    devices.sync.libraryChanged();
  }

  /// Sorgenti cambiate: film e serie seguono, senza far aspettare nessuno.
  void _checkFilms({String? force}) => unawaited(
    films
        .check(force: force)
        .onError<Object>((e, _) => _log('Film e serie: ${e.runtimeType}')),
  );

  Future<void> close() async {
    backup.stop();
    updates.close();
    await devices.close();
    _installerIdle?.cancel();
    await installer.close();
    films.close();
    await converter.close();
    await auto.close();
    await recorder.close();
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
    } on VaultReadOnlyException catch (e) {
      await _error(res, HttpStatus.conflict, 'credentials', '$e');
    } on Object catch (e) {
      // Solo il tipo: il testo potrebbe contenere indirizzi.
      _log('Errore interno su ${req.method}: ${e.runtimeType}');
      await _error(res, 500, 'internal', 'Errore interno del server');
    }
  }

  Future<void> _error(
    HttpResponse res,
    int status,
    String code,
    String message, {
    OfficialVideo? official,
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
      });
    } on Object {
      // Risposta già iniziata: si può solo chiudere.
      await res.close().then<void>((_) {}, onError: (_) {});
    }
  }

  Future<void> _json(HttpResponse res, Object? data) {
    final bytes = utf8.encode(jsonEncode(data));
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
      throw const ApiError(
        HttpStatus.forbidden,
        'not_local',
        'Il server accetta solo la rete locale',
      );
    }
    final List<String> path;
    try {
      path = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
    } on FormatException {
      throw const ApiError(400, 'invalid', 'Indirizzo non valido');
    }
    switch (path) {
      case []:
        return _asset(req, 'text/html', webHtml, policy: _tvPolicy);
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
      // La scaricano telefoni e TV, che non hanno chiavi d'accesso.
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
      case ['lists', ...final rest]:
        return _lists(req, rest);
      case ['tv']:
        if (req.uri.path.endsWith('/')) {
          // Gli indirizzi della pagina sono relativi a "/tv".
          return req.response.redirect(Uri(path: '../tv'));
        }
        return _asset(req, 'text/html', tvHtml, policy: _tvPolicy);
      case ['tv', 'tv.css']:
        return _asset(req, 'text/css', tvCss);
      case ['tv', 'tv.js']:
        return _asset(req, 'text/javascript', tvJs);
      case ['tv', 'extra.js']:
        return _asset(req, 'text/javascript', tvExtraJs);
      case ['tv', 'probe.js']:
        return _asset(req, 'text/javascript', tvProbeJs);
      case ['tv', 'qr.js']:
        return _asset(req, 'text/javascript', tvQrJs);
      case ['tv', 'info.js']:
        return _asset(req, 'text/javascript', tvInfoJs);
      case ['tv', 'guide.js']:
        return _asset(req, 'text/javascript', tvGuideJs);
      case ['tv', 'mpegts.js']:
        return _library64(req, mpegtsJsGz);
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
        return _json(
          req.response,
          _tvChannels(viewer, all: req.uri.queryParameters['all'] == '1'),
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
              guides.isNotEmpty && guides.every((g) => g.importedAt == null),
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
        // L'app per la TV controlla l'indirizzo da un'altra origine.
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        return _json(req.response, {'status': 'ok', 'ready': _index != null});
      case ['playlist.m3u' || 'playlist.m3u8']:
        return _playlist(req, _viewer(req));
      case ['epg.xml']:
        return _xmltv(req, _viewer(req), zipped: false);
      case ['epg.xml.gz']:
        return _xmltv(req, _viewer(req), zipped: true);
      case ['stream', final id]:
        return _stream(req, _viewer(req), id);
      case ['stream', final id, final part]:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        if (_index?[id] case final c? when !viewer.sees(c)) throw _notFound;
        return hub.servePart(req, id, part, query: 'token=${viewer.token}');
      case ['recordings', final id]:
        return _recordingFile(req, _viewer(req), id);
      case ['tv', 'recordings']:
        // Chi può solo guardare vede solo quelle finite.
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(req.response, [
          for (final r in _recordings(req, viewer))
            if (viewer.control || (r! as Map)['state'] == 'done') r,
        ]);
      case ['tv', 'films', ...final rest]:
        _allow(req, const {'GET'});
        return _films(req, _viewer(req), rest);
      case ['replay', final id]:
        return _replay(req, _viewer(req), id);
      case ['replay', final key, final part]:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        final c = _index?[key.split('-').first];
        if (c == null || !viewer.sees(c)) throw _notFound;
        return hub.servePart(req, key, part, query: 'token=${viewer.token}');
      case ['player_api.php']:
        return _xtream(req);
      case [('movie' || 'series') && final kind, _, final token, final file]:
        return _film(req, _viewer(req, token: token), kind, file);
      case ['movie' || 'series', _, final token, final key, final part]:
        final viewer = _viewer(req, token: token);
        _allow(req, const {'GET'});
        return hub.servePart(req, key, part, query: 'token=${viewer.token}');
      case ['viewing']:
        return _viewing(req, _viewer(req));
      case ['sync']:
        return _sync(req, _viewer(req));
      // Dalla TV e dall'app: ognuno solo per ciò che vede.
      case ['v1', 'recordings' || 'rules', ...]:
        final viewer = _viewer(req);
        if (!viewer.control) throw _denied;
        return _recordingApi(req, path.sublist(1), viewer);
      case ['v1', 'search']:
        _allow(req, const {'GET'});
        return _json(req.response, await _search(req, _viewer(req)));
      case ['v1', 'channels', final id, 'guide']:
        _allow(req, const {'GET'});
        return _json(req.response, await _guide(req, id, _viewer(req)));
      case ['v1', ...final rest]:
        _needAdmin(req);
        return _api(req, rest);
    }
    throw _notFound;
  }

  /// La pagina `tv/remote/` sulle playlist del server: gruppi, ordine, LCN.
  Future<void> _lists(HttpRequest req, List<String> path) async {
    switch (path) {
      case []:
        if (!req.uri.path.endsWith('/')) {
          // Gli indirizzi della pagina sono relativi a "/lists/".
          return req.response.redirect(Uri(path: 'lists/'));
        }
        return _asset(req, 'text/html', remoteHtml);
      case ['remote.css']:
        return _asset(req, 'text/css', remoteCss);
      case ['remote.js']:
        return _asset(req, 'text/javascript', remoteJs);
      case ['login']:
        throw const ApiError(
          400,
          'login',
          'Qui non serve un codice: torna alla pagina del server e apri di '
              'nuovo «Gruppi e ordine»',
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

  /// Preferiti e promemoria in comune tra i dispositivi di chi guarda: ognuno
  /// i suoi, tutti insieme quelli del token comune.
  Future<void> _sync(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'PUT'});
    final owner = viewer.user?.id;
    if (req.method == 'PUT') {
      final body = await _body(req, max: 1024 * 1024);
      final rev = _typed<int>(body, 'rev') ?? 0;
      final state = _typed<Map<String, Object?>>(body, 'state');
      if (state == null) throw const ApiError(400, 'invalid', 'state: manca');
      if (!shared.save(owner, rev, SyncState.fromJson(state))) {
        // Un altro dispositivo è arrivato prima: riceve lo stato di adesso.
        req.response.statusCode = HttpStatus.conflict;
      }
    }
    return _json(req.response, shared.read(owner));
  }

  static const _notFound = ApiError(404, 'not_found', 'Non trovato');

  void _allow(HttpRequest req, Set<String> methods) {
    if (methods.contains(req.method)) return;
    req.response.headers.set(HttpHeaders.allowHeader, methods.join(', '));
    throw const ApiError(405, 'method', 'Metodo non ammesso');
  }

  /// Token dall'intestazione; nell'indirizzo solo per ciò che aprono i
  /// player, così quello di amministrazione non finisce in cronologie e log.
  void _needAdmin(HttpRequest req) {
    if (tokens.levelOf(_headerToken(req)) != AccessLevel.admin) throw _denied;
  }

  static const _denied = ApiError(
    HttpStatus.unauthorized,
    'unauthorized',
    'Token mancante o non valido',
  );

  /// Chi guarda: un utente, o "tutti" con il token comune dei player.
  ///
  /// Registrare si può solo con il token nell'intestazione: quello che sta
  /// negli indirizzi serve a guardare e basta.
  _Viewer _viewer(HttpRequest req, {String? token}) {
    final header = _headerToken(req);
    final given = header ?? token ?? req.uri.queryParameters['token'];
    final level = tokens.levelOf(given);
    if (level != AccessLevel.none &&
        !(level == AccessLevel.control && header == null)) {
      // Negli indirizzi riscritti mai il token di amministrazione.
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

  /// Token per registrare di chi guarda con [token] (`null` se non può).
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

  /// Come sopra, più i loghi (ovunque siano) e i video.
  static const _tvPolicy =
      "$_adminPolicy; img-src 'self' http: https: data:; "
      "media-src 'self' blob:";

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

  Future<void> _library64(HttpRequest req, String zipped) {
    _allow(req, const {'GET', 'HEAD'});
    final bytes = base64.decode(zipped);
    req.response.headers
      ..set(HttpHeaders.contentTypeHeader, 'text/javascript; charset=utf-8')
      ..set(HttpHeaders.contentEncodingHeader, 'gzip')
      ..set(HttpHeaders.cacheControlHeader, 'max-age=86400');
    req.response
      ..contentLength = bytes.length
      ..add(req.method == 'HEAD' ? const [] : bytes);
    return req.response.close();
  }

  // ----------------------------------------------------- uscite per i player

  ChannelIndex get _library =>
      _index ??
      (throw const ApiError(
        HttpStatus.serviceUnavailable,
        'loading',
        'La libreria si sta ancora caricando',
      ));

  String _base(HttpRequest req) =>
      config.publicUrl ?? 'http://${req.requestedUri.authority}';

  Future<void> _playlist(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'HEAD'});
    final base = _base(req);
    final text = StringBuffer(
      buildPlaylist(
        viewer.filter(_library),
        base: base,
        token: viewer.token,
        resolver: hub.resolver,
      ),
    );
    // Le registrazioni finite si vedono da ogni player, come un gruppo.
    for (final r in recorder.all) {
      if (r.state != RecordingState.done || !_seesRecording(viewer, r)) {
        continue;
      }
      final length = r.to.difference(r.from).inSeconds;
      final day = r.start.toLocal().toIso8601String().substring(0, 16);
      text.write(
        '#EXTINF:${length < 1 ? 1 : length} group-title="Registrazioni",'
        '${r.title} (${r.channel}, ${day.replaceFirst('T', ' ')})\n'
        '$base/recordings/${r.id}?token=${viewer.token}\n',
      );
    }
    final bytes = utf8.encode('$text');
    req.response.headers
      ..set(HttpHeaders.contentTypeHeader, 'audio/x-mpegurl; charset=utf-8')
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    req.response.contentLength = bytes.length;
    if (req.method == 'GET') req.response.add(bytes);
    await req.response.close();
  }

  /// Una registrazione si vede se si vede il suo canale. Se il canale non c'è
  /// più, chi ha gruppi nascosti non la vede: potrebbe venire da uno di quelli.
  bool _seesRecording(_Viewer viewer, Recording r) {
    final user = viewer.user;
    if (user == null) return true;
    if (!user.recordings) return false;
    final c = _index?[r.channelId];
    return c == null ? user.hiddenGroups.isEmpty : user.sees(c);
  }

  Future<void> _xmltv(
    HttpRequest req,
    _Viewer viewer, {
    required bool zipped,
  }) async {
    _allow(req, const {'GET', 'HEAD'});
    final index = viewer.filter(_library);
    // Una guida vuota sembrerebbe buona: i player la terrebbero per ore.
    final guides = await backend.guides();
    if (guides.isNotEmpty && guides.every((g) => g.importedAt == null)) {
      throw const ApiError(
        HttpStatus.serviceUnavailable,
        'loading',
        'La guida si sta ancora scaricando',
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
      }).transform(utf8.encoder);
      await res.addStream(zipped ? text.transform(gzip.encoder) : text);
    }
    await res.close();
  }

  Future<void> _stream(HttpRequest req, _Viewer viewer, String id) async {
    _allow(req, const {'GET', 'HEAD'});
    final channel = _library[id];
    if (channel == null || !viewer.sees(channel)) throw _notFound;
    // Alcuni player provano prima con HEAD: non si apre la sorgente.
    if (req.method == 'HEAD') return req.response.close();
    final query = 'token=${viewer.token}';
    try {
      await hub.serve(req, channel, query: query);
    } on StreamUnavailable catch (e) {
      if (e.official != null) rethrow;
      // Forse è bloccato per Paese: come nell'app, si provano le sue VPN.
      final route = channel.node.primary.route;
      if (vpn.profiles.isEmpty || vpn.decided(route)) rethrow;
      final why = await _rescue(channel.node);
      if (vpn.decided(route)) return hub.serve(req, channel, query: query);
      if (why != null) throw StreamUnavailable(why);
      rethrow;
    }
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
        },
    ],
    'rules': [for (final r in vpn.rules) r.toJson()],
  };

  /// Gruppi e playlist che possono avere una VPN.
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
    // Con una playlist sola l'albero non la nomina.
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

  /// `null` = rete normale.
  String? _vpnChoice(Map<String, Object?> body, String key) {
    final id = _text(body, key);
    if (id != null) _vpnProfile(id);
    return id;
  }

  Future<void> _addVpn(Map<String, Object?> body) async {
    final config = _typed<String>(body, 'config');
    if (config == null || config.trim().isEmpty) {
      throw const ApiError(400, 'invalid', 'config: manca il file della VPN');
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
      throw const ApiError(400, 'invalid', 'country: due lettere, come ch');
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

  /// Da dove passa un canale, per chi guarda da un'app o da una TV collegata:
  /// si legge e si sceglie. Con `of=group` o `of=playlist` vale per il suo
  /// gruppo o la sua playlist. È una scelta per tutti, quindi chi è un utente
  /// con i suoi limiti può solo leggere.
  Future<void> _channelLink(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET'});
    final id = req.uri.queryParameters['channel'] ?? '';
    // Con l'id di una variante si risponde comunque per il canale.
    final channel = _library[id.split('~').first];
    if (channel == null || !viewer.sees(channel)) throw _notFound;
    // Il link del fornitore può contenere le credenziali dell'abbonamento:
    // solo a chi amministra, o a chi ne ha avuto il permesso.
    final provider =
        tokens.levelOf(_headerToken(req)) == AccessLevel.admin ||
        (viewer.user?.providerLinks ?? false);
    final base = _base(req);
    final versions = <Object?>[];
    for (final v in channel.versions) {
      final chosen = v.chosen!;
      final vid = identical(chosen, channel.node.primary) ? channel.id : v.id;
      final server = v.relayable(hub.resolver).firstOrNull == chosen
          ? '$base/stream/$vid?token=${viewer.token}'
          : null;
      // Dei canali protetti si dà solo l'indirizzo, mai chiavi o licenze.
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
    final id = req.uri.queryParameters['channel'] ?? '';
    final channel = _library[id];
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
        throw const ApiError(
          HttpStatus.forbidden,
          'user',
          'La VPN la sceglie chi amministra il server',
        );
      }
      final body = await _body(req);
      if (_typed<bool>(body, 'inherit') ?? false) {
        await vpn.clearRule(target);
      } else {
        await vpn.setRule(
          VpnRule(target: target, label: label, vpn: _vpnChoice(body, 'vpn')),
        );
      }
    }
    final chosen = route.sublist(index);
    return _json(req.response, {
      'enabled': vpn.enabled,
      'editable': viewer.user == null,
      'levels': [...levels.keys],
      'label': label,
      // Una scelta fatta proprio qui; se non c'è vale quella più larga.
      'own': vpn.rule(target) != null,
      'vpn': vpn.profileOf(chosen)?.id,
      'inherited': vpn.profileOf(chosen.sublist(1))?.id,
      'profiles': [
        for (final p in vpn.profiles)
          {'id': p.id, 'name': p.name, 'state': vpn.stateOf(p.id).name},
      ],
    });
  }

  /// File di una registrazione finita, con `Range` per saltare.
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
        file == null ||
        !file.existsSync()) {
      throw _notFound;
    }
    final size = file.lengthSync();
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
        throw const ApiError(416, 'range', 'Intervallo non valido');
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
      if (req.method == 'GET') await res.addStream(file.openRead(start, end));
      await res.close();
    } on Object {
      // Client andato via.
    }
  }

  // ------------------------------------------------------------ dal browser

  /// La pagina per guardare e ciò che le serve.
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
      case ['hls.js']:
        return _library64(req, hlsJsGz);
      case ['me']:
        final viewer = _viewer(req);
        _allow(req, const {'GET'});
        return _json(req.response, {
          'token': viewer.token,
          'control': ?(viewer.control ? _controlFor(viewer.token) : null),
          'name': viewer.user?.name,
          'admin': tokens.levelOf(_headerToken(req)) == AccessLevel.admin,
        });
      case ['play']:
        _allow(req, const {'POST'});
        final viewer = _viewer(req);
        return _json(req.response, await _prepare(await _body(req), viewer));
      case ['play', final key]:
        _allow(req, const {'DELETE'});
        converter.leave(key);
        return _json(req.response, const <String, Object?>{});
      case ['play', final key, final name]:
        _allow(req, const {'GET', 'HEAD'});
        final part = await converter.read(key, name) ?? (throw _notFound);
        req.response.headers
          ..set(HttpHeaders.contentTypeHeader, part.type)
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        req.response.contentLength = part.bytes.length;
        if (req.method == 'GET') req.response.add(part.bytes);
        return req.response.close();
    }
    throw _notFound;
  }

  /// Prepara un canale, un replay, un film o una registrazione per un browser
  /// che da solo non lo legge. Solo ciò che [viewer] può già vedere.
  Future<Map<String, Object?>> _prepare(
    Map<String, Object?> body,
    _Viewer viewer,
  ) async {
    final id = _text(body, 'id') ?? (throw _notFound);
    final at = (_typed<num>(body, 'at') ?? 0).toDouble();
    final caps = _typed<List<Object?>>(body, 'caps') ?? const [];
    if (!at.isFinite || at < 0 || at > 1e6 || caps.length > 20) {
      throw const ApiError(400, 'invalid', 'at, caps: valori non validi');
    }
    final kind = _text(body, 'kind');
    final String path;
    switch (kind) {
      case 'channel' || 'replay':
        final c = _library[id];
        if (c == null || !viewer.sees(c)) throw _notFound;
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
        path = '$kind/web/{token}/$n.$format';
      case 'recording':
        final r = recorder[id];
        if (r == null || !_seesRecording(viewer, r)) throw _notFound;
        path = 'recordings/${r.id}';
      default:
        throw const ApiError(400, 'invalid', 'kind: valore sconosciuto');
    }
    return converter.open(
      path,
      live: kind == 'channel' && tvKind(_library[id]!, hub.resolver) != 'file',
      at: at,
      caps: caps.whereType<String>().toSet(),
      audio: _typed<int>(body, 'audio'),
    );
  }

  // --------------------------------------------------- replay, film e serie

  /// Rivede un programma dall'archivio della sorgente: `start` ed `end` in
  /// secondi Unix, come li scrive la playlist.
  Future<void> _replay(HttpRequest req, _Viewer viewer, String id) async {
    _allow(req, const {'GET', 'HEAD'});
    final channel = _library[id];
    if (channel == null || !viewer.sees(channel)) throw _notFound;
    final found = channel.replay ?? (throw _notFound);
    final (variant, info) = found;
    final a = int.tryParse(req.uri.queryParameters['start'] ?? '');
    final b = int.tryParse(req.uri.queryParameters['end'] ?? '');
    if (a == null || b == null || a < 0 || b <= a || b - a > 86400) {
      throw const ApiError(400, 'invalid', 'start, end: orari non validi');
    }
    DateTime time(int s) =>
        DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
    final now = DateTime.now();
    if (!canReplay(info, time(a), now: now)) {
      throw const ApiError(
        404,
        'archive',
        'Non è più (o non ancora) in archivio',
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
    await hub.serve(
      req,
      fileChannel(
        '$id-$a-$b',
        name: channel.node.name,
        url: url,
        source: variant.source,
        seconds: b - a,
        headers: variant.streamHeaders,
        from: variant,
      ),
      query: 'token=${viewer.token}',
    );
  }

  static MediaKind _kind(String? name) => switch (name) {
    'movie' => MediaKind.movie,
    'series' => MediaKind.series,
    _ => throw _notFound,
  };

  /// Catalogo per la TV: `films/<movie|series>` (una pagina di titoli),
  /// `…/categories`, `…/<id>` (scheda).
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
        );
      case [final kind, 'categories']:
        data = await films.categories(viewer.user, _kind(kind));
      case [final kind, final id]:
        data = await films.details(
          viewer.user,
          _kind(kind),
          int.tryParse(id) ?? (throw _notFound),
        );
      default:
        throw _notFound;
    }
    return _json(req.response, data ?? (throw _notFound));
  }

  /// Film ed episodi, con gli stessi indirizzi di un server Xtream Codes.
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
    if (req.method == 'HEAD') return req.response.close();
    await hub.serve(req, channel, query: 'token=${viewer.token}');
  }

  /// `player_api.php`: film e serie per l'app e per i player che conoscono
  /// Xtream Codes (utente qualsiasi, password = token dei player). I canali
  /// restano nella playlist M3U.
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
          films.xtreamList(viewer.user, action).map((v) {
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

  /// Film cominciati, visti e "La mia lista", in comune tra i dispositivi.
  Future<void> _viewing(HttpRequest req, _Viewer viewer) async {
    _allow(req, const {'GET', 'POST'});
    final owner = viewer.user?.id;
    if (req.method == 'POST') {
      viewing.add(owner, await _body(req, max: 4 * 1024 * 1024));
    }
    return _json(req.response, viewing.read(owner));
  }

  // -------------------------------------------------------------------- API

  Future<void> _api(HttpRequest req, List<String> path) async {
    final res = req.response;
    switch ((req.method, path)) {
      case ('GET', ['status']):
        return _json(res, await _status(req));
      case ('GET', ['channels']):
        return _json(res, await _channels());
      case ('GET', ['sources']):
        return _json(res, await _sources());
      case ('POST', ['sources']):
        final id = await _addSource(await _body(req));
        _checkFilms();
        res.statusCode = HttpStatus.created;
        return _json(res, await _source(id));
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
          // Le scelte già fatte, per riaprirle: {id della playlist: {lista: [gruppi]}}.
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
      case ('POST', ['guides']):
        await _addGuide(await _body(req));
        res.statusCode = HttpStatus.created;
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
      // Un dispositivo che guarda con questo token potrà anche registrare.
      case ('POST', ['control']):
        final token = _text(await _body(req), 'token');
        final control = _controlFor(token);
        if (control == null) {
          throw const ApiError(
            403,
            'control',
            'Chi usa questo indirizzo non può registrare',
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
        return _json(res, _users(req));
      case ('DELETE', ['users', final id]):
        if (users[id] == null) throw _notFound;
        users.remove(id);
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
      case ('GET', ['backups']):
        return _json(res, _backups());
      case ('POST', ['backups']):
        await backup.run();
        res.statusCode = HttpStatus.created;
        return _json(res, _backups());
    }
    throw _notFound;
  }

  /// Dispositivi associati al server e sincronia delle loro playlist. I
  /// confronti vanno avanti da soli: la pagina ne segue lo stato.
  Future<void> _devices(HttpRequest req, List<String> path) async {
    final service = devices.service, sync = devices.sync;
    ManagedDevice device(String id) => devices[id] ?? (throw _notFound);
    void later(Future<void> work) => unawaited(
      work.onError<Object>((e, _) => _log('Dispositivi: ${e.runtimeType}')),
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
          throw const ApiError(
            400,
            'invalid',
            'Indirizzo non valido: scrivilo come 192.168.1.50',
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
        // Di solito basta un attimo; con una TV lenta la pagina non aspetta.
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

  /// Il componente resta aperto, con la chiave data alle TV, solo finché
  /// qualcuno lo usa.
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

  /// «Installa su una TV»: la pagina segue lo stato finché [TvInstaller]
  /// lavora.
  Future<void> _installer(HttpRequest req, List<String> path) async {
    void later(Future<void> work) => unawaited(
      work.onError<Object>((e, _) => _log('Installatore: ${e.runtimeType}')),
    );
    InstallTarget target(Map<String, Object?> body) {
      final address = InternetAddress.tryParse(_text(body, 'address') ?? '');
      final kind = _text(body, 'kind');
      if (address == null ||
          !isHomeAddress(address) ||
          (kind != 'android' && kind != 'lg')) {
        throw const ApiError(
          400,
          'invalid',
          'Serve l\'indirizzo della TV nella rete di casa',
        );
      }
      return installer.targets
              .where((t) => t.address == address.address && t.kind == kind)
              .firstOrNull ??
          InstallTarget(kind: kind!, address: address.address);
    }

    final busy = installer.stage.busy;
    if (!installer.available && req.method != 'GET') {
      throw const ApiError(
        409,
        'missing',
        'A questo server manca il componente per installare: aggiornalo',
      );
    }
    switch ((req.method, path)) {
      case ('GET', []):
        // Dopo un riavvio i file ci sono, ma vanno riletti.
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
        throw const ApiError(
          409,
          'busy',
          'C\'è già un\'installazione in corso: aspetta che finisca',
        );
      default:
        throw _notFound;
    }
    return _json(req.response, installer.toJson());
  }

  static const _maxPackage = 300 * 1000 * 1000;

  /// Riceve un .apk o .ipk e ne tiene una copia, se è di Palinsestra.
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
              throw const ApiError(413, 'too_large', 'File troppo grande');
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

  /// Registrazioni e regole, per chi amministra e per i dispositivi che
  /// possono registrare: [viewer] tocca solo quelle dei canali che vede.
  Future<void> _recordingApi(
    HttpRequest req,
    List<String> path,
    _Viewer viewer,
  ) async {
    final res = req.response;
    Recording recording(String id) {
      final r = recorder[id];
      if (r == null || !_seesRecording(viewer, r)) throw _notFound;
      return r;
    }

    RecordRule rule(String id) =>
        auto.rules
            .where((r) => r.id == id && _seesRule(viewer, r))
            .firstOrNull ??
        (throw _notFound);

    switch ((req.method, path)) {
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
        await recorder.remove(recording(id));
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
            check: (r) => _checked(r, viewer),
          );
          return await _json(res, {'imported': n, 'rules': _rules(viewer)});
        } on FormatException catch (e) {
          throw ApiError(400, 'invalid', e.message);
        }
      case ('POST', ['rules', 'preview']):
        return _json(
          res,
          _found(await auto.preview(_rule(await _body(req), viewer))),
        );
      case ('PUT', ['rules', final id]):
        rule(id);
        await auto.save(_rule(await _body(req), viewer, id: id));
        return _json(res, _rules(viewer));
      case ('DELETE', ['rules', final id]):
        await auto.remove(rule(id).id);
        return _json(res, _rules(viewer));
    }
    throw _notFound;
  }

  /// Una regola su tutti i canali è affare di chi li vede tutti.
  bool _seesRule(_Viewer viewer, RecordRule r) {
    if (viewer.user == null) return true;
    if (r.channelIds.isEmpty || r.groups.isNotEmpty) return false;
    return r.channelIds.every((id) {
      final c = _index?[id];
      return c != null && viewer.sees(c);
    });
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
          ...r.toJson(),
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
          'url': r.state == RecordingState.done
              ? '${_base(req)}/recordings/${r.id}?token=${viewer.token}'
              : null,
        },
  ];

  Future<void> _addRecording(Map<String, Object?> body, _Viewer viewer) async {
    final channel = _library[_text(body, 'channel') ?? ''];
    if (channel == null || !viewer.sees(channel)) {
      throw const ApiError(400, 'invalid', 'channel: canale sconosciuto');
    }
    DateTime? time(String key) {
      final raw = _text(body, key);
      if (raw == null) return null;
      return DateTime.tryParse(raw) ??
          (throw ApiError(400, 'invalid', '$key: data non valida'));
    }

    final now = DateTime.now();
    final start = time('start') ?? now;
    final stop = time('stop');
    if (stop == null || !stop.isAfter(now) || !stop.isAfter(start)) {
      throw const ApiError(
        400,
        'invalid',
        'stop: serve un\'ora di fine futura',
      );
    }
    if (stop.difference(start) > Recorder.maxLength) {
      throw const ApiError(400, 'invalid', 'Al massimo 24 ore');
    }
    // Per una registrazione futura lo spazio si ricontrolla quando comincia.
    if (!start.subtract(recorder.before).isAfter(now)) {
      if (await recorder.spaceProblem() case final problem?) {
        throw ApiError(HttpStatus.insufficientStorage, 'space', problem);
      }
    }
    await recorder.add(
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
          ...r.toJson(),
          'made': auto.madeBy(r.id),
          'skipped': auto.skippedBy(r.id),
          'planned': recorder.all
              .where(
                (x) => x.rule == r.id && x.state == RecordingState.scheduled,
              )
              .length,
        },
  ];

  RecordRule _rule(Map<String, Object?> body, _Viewer viewer, {String? id}) {
    try {
      // The names come from the library, never from who writes the rule.
      final read = RecordRule.fromJson({
        ...body,
        'channelNames': null,
        'channel': null,
      }, id: id ?? RecordRule.newId());
      return _checked(read, viewer);
    } on FormatException catch (e) {
      throw ApiError(400, 'invalid', e.message);
    }
  }

  /// A user chooses among the channels they see; groups and "every channel"
  /// belong to who sees them all.
  RecordRule _checked(RecordRule rule, _Viewer viewer) {
    if (viewer.user != null &&
        (rule.channelIds.isEmpty || rule.groups.isNotEmpty)) {
      throw const ApiError(400, 'invalid', 'channelId: scegli un canale');
    }
    final names = <String>[];
    for (final id in rule.channelIds) {
      final c = _library[id];
      if (c == null || !viewer.sees(c)) {
        throw const ApiError(400, 'invalid', 'channelId: canale sconosciuto');
      }
      names.add(c.node.name);
    }
    return RecordRule.fromJson({...rule.toJson(), 'channelNames': names});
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

  /// Ricerca nella guida, per i prossimi 14 giorni.
  Future<List<Object?>> _search(HttpRequest req, _Viewer viewer) async {
    final text = (req.uri.queryParameters['q'] ?? '').trim();
    if (text.length < 2) {
      throw const ApiError(400, 'invalid', 'q: scrivi almeno due lettere');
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

  /// Trasmissione che occupa la parte più lunga di una registrazione (così i
  /// minuti in più prima e dopo non cambiano il nome).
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

  Future<List<Object?>> _channels() async {
    final index = _library;
    final keys = {for (final c in index.channels) ?_guideKey(c)};
    final now = await backend.nowNext(keys, DateTime.now());
    return [
      for (final c in index.channels)
        {
          'id': c.id,
          'name': c.node.name,
          'group': c.group,
          'logo': c.node.primary.entry.tvgLogo,
          'number': index.numbers.of(c.node) ?? c.node.primary.entry.tvgChno,
          'guideId': c.node.primary.epgId,
          'variants': c.node.variants.length,
          'relayed': c.relayable(hub.resolver).isNotEmpty,
          'now': _programme(now[_guideKey(c)]?.now),
          'next': _programme(now[_guideKey(c)]?.next),
        },
    ];
  }

  /// Canali che la TV può vedere. I numeri seguono la regola di
  /// [ChannelNumbers]: con `numbered` falso vale la posizione nell'elenco.
  ///
  /// Con [all] ci sono anche quelli che non si possono vedere, col perché:
  /// chi guarda dal browser non deve chiedersi dove siano finiti.
  Map<String, Object?> _tvChannels(_Viewer viewer, {bool all = false}) {
    final listed = _library.channels;
    final numbers = _library.numbers;
    final channels = <Object?>[];
    final seen = <ChannelKey>{};
    // Per «Tutti» di ogni playlist: posizioni nell'elenco che si manda.
    final sent = <String, List<_Sent>>{};
    var skipped = 0;
    for (final c in listed) {
      if (!viewer.sees(c)) continue;
      final official = c.official;
      if (c.relayable(hub.resolver).isEmpty && official == null) {
        skipped++;
        if (!all) continue;
      }
      final primary = c.node.primary;
      final versions = c.node.variants.length < 2
          ? const <ServedChannel>[]
          : [
              for (final v in c.versions)
                if (v.relayable(hub.resolver).firstOrNull == v.chosen) v,
            ];
      final variants = [
        for (final v in versions)
          {
            'id': v.chosen == primary ? c.id : v.id,
            'name': v.chosen!.title,
            'kind': tvKind(v, hub.resolver),
            'safe': v.chosen!.failoverClass == primary.failoverClass,
          },
      ];
      (sent[primary.source.id] ??= []).add((
        at: channels.length,
        channel: c,
        variants: variants,
      ));
      channels.add({
        'id': c.id,
        'name': c.node.name,
        'number': numbers.of(c.node),
        'group': c.group,
        'logo': c.node.primary.entry.tvgLogo,
        'kind': tvKind(c, hub.resolver),
        if (all) 'blocked': ?_blocked(c),
        // Non passa dal server: la TV apre l'app o la pagina ufficiale.
        if (c.relayable(hub.resolver).isEmpty) 'official': ?official?.toLink(),
        // Già mostrato in un altro gruppo.
        if (!seen.add(c.node.key)) 'again': true,
        // La prima è il canale stesso: il server la cambia da solo se cade.
        if (versions.length > 1) 'variants': variants,
        if (c.replay case (_, final info))
          'replayDays': info.days ?? CatchupInfo.defaultDays,
      });
    }
    return {
      'channels': channels,
      'playlists': [for (final list in sent.values) _everything(list)],
      'numbered': listed.any((c) => numbers.of(c.node) != null),
      'skipped': skipped,
      // Che cosa può fare questo dispositivo, oltre a guardare.
      'features': {
        'recordings': viewer.user?.recordings ?? true,
        'films': films.any && (viewer.user?.films ?? true),
        'vpn': viewer.user == null && vpn.profiles.isNotEmpty,
      },
    };
  }

  /// «Tutti» di una playlist, con la regola di [allInOrder]: posizioni in
  /// `channels`. Chi sta in più gruppi ha anche le versioni di tutti.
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
          // Una presenza che il server non sa aprire non è una versione.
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
    final free = <Object?>[], blocked = <Object?>[];
    for (final p in parts) {
      final node = p.channel.node;
      // Senza lo stesso `tvg-id` il nome uguale non basta per passare da soli
      // a un'altra versione.
      final sure =
          identical(p, parts.first) || (id != null && node.primary.tvgId == id);
      (node.geoBlocked ? blocked : free).addAll([
        if (p.variants.length > 1)
          for (final v in p.variants) {...v, 'safe': sure && v['safe'] == true}
        else
          {
            'id': p.channel.id,
            'name': node.primary.title,
            'kind': tvKind(p.channel, hub.resolver),
            if (p.channel.relayable(hub.resolver).isEmpty)
              'official': ?p.channel.official?.toLink(),
            'safe': sure,
          },
      ]);
    }
    return [...free, ...blocked];
  }

  /// Perché il server non può dare un canale a un browser (`null` = può).
  String? _blocked(ServedChannel c) {
    if (c.official != null) return null;
    final v = c.relayable(hub.resolver).firstOrNull;
    final url = (v ?? c.node.primary).entry.streamUrl.trim();
    if (v != null) {
      final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
      return path.endsWith('.mpd') ? 'dash' : null;
    }
    if (c.node.primary.drm != null) return 'drm';
    return url.startsWith('plugin:') ? 'plugin' : 'protocol';
  }

  /// In onda e a seguire, solo per i canali sullo schermo (`ids`).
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

  /// Programmi tra `from` e `to` (al massimo un giorno) di più canali (`ids`):
  /// la guida a griglia ne chiede una schermata per volta.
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
        (throw ApiError(400, 'invalid', '$name: data non valida'));
  }

  /// Chi amministra scrive il codice mostrato dalla TV; con `user` la TV vede
  /// solo ciò che vede quell'utente.
  void _pairTv(Map<String, Object?> body) {
    final code = (_text(body, 'code') ?? '').replaceAll(RegExp(r'\s'), '');
    final id = _text(body, 'user');
    final token = id == null
        ? tokens.player
        : (users[id] ?? (throw _notFound)).token;
    if (!pairing.approve(code, token, control: _controlFor(token))) {
      throw const ApiError(
        404,
        'code',
        'Codice non trovato: controlla quello che la TV mostra adesso',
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

  // --------------------------------------------------------------- sorgenti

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

  /// Il componente di WorldLiveTV, se il server ne ha uno: è lui a dare
  /// l'elenco delle liste e a comporne l'indirizzo.
  WltvCatalog _worldLive() => switch (hub.resolver) {
    final WltvCatalog catalog => catalog,
    _ => throw const ApiError(
      409,
      'no_worldlive',
      'Su questo server manca il componente WorldLiveTV, che apre questi '
          'canali. Si aggiunge una volta sola, dove hai installato il server, '
          'con: install/server-linux.sh --update --worldlivetv (Docker: '
          'install/server-docker.sh --update --worldlivetv). In un container '
          'di Proxmox, dalla Shell del nodo e col suo numero: pct exec NUMERO '
          '-- /root/Palinsestra/install/server-linux.sh --update --worldlivetv',
    ),
  };

  /// Aggiunge la lista di WorldLiveTV con le liste e i gruppi scelti:
  /// `picks` = `{id lista: [id gruppi]}`, nessun gruppo = tutta la lista.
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
      throw const ApiError(400, 'invalid', 'picks: scegli almeno una lista');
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
    _worldLiveFile.writeAsStringSync(jsonEncode(all));
    return id;
  }

  /// Scelte di liste e gruppi delle playlist WorldLiveTV (nessun indirizzo).
  File get _worldLiveFile => File('${config.dataDir.root}/worldlive.json');

  Future<Map<String, Object?>> _worldLiveChosen() async {
    Map<String, Object?> saved;
    try {
      saved =
          jsonDecode(_worldLiveFile.readAsStringSync()) as Map<String, Object?>;
    } on Object {
      return {}; // nessun file, o illeggibile
    }
    final ids = {for (final e in await _readSources(backend)) e.$1.id};
    return saved..removeWhere((id, _) => !ids.contains(id));
  }

  Future<String> _addSource(Map<String, Object?> body) async {
    final location = _text(body, 'location', max: 4096);
    if (location == null) {
      throw const ApiError(400, 'invalid', 'location: campo obbligatorio');
    }
    final id =
        _text(body, 'id', max: 64) ??
        's${DateTime.now().microsecondsSinceEpoch}';
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw const ApiError(400, 'invalid', 'id: solo lettere, cifre, - e _');
    }
    final all = await _readSources(backend);
    // L'id dà il nome al file di cache: su Windows le maiuscole non contano.
    if (all.any((e) => e.$1.id.toLowerCase() == id.toLowerCase())) {
      throw const ApiError(
        409,
        'exists',
        'Esiste già una playlist con quell\'id',
      );
    }
    final (kind, saved) = await _location(id, location);
    final hours = _hours(body);
    await backend.saveSource(
      PlaylistSource(
        id: id,
        name: _text(body, 'name') ?? 'Playlist ${all.length + 1}',
        kind: kind,
        location: saved,
        priority: all.length,
        userAgent: _text(body, 'userAgent'),
        refreshInterval: kind == SourceKind.url
            ? hours ?? const Duration(hours: 12)
            : null,
      ),
    );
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
        throw const ApiError(
          400,
          'invalid',
          'Una playlist derivata non ha un indirizzo',
        );
      }
      final (kind, saved) = await _location(id, location);
      next = next.copyWith(kind: kind, location: saved);
    }
    _apply(await backend.editSource(next));
  }

  /// Controlla un indirizzo e ne toglie le credenziali (salvate a parte con
  /// la chiave [credentialKey]).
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
      // I segnaposto scritti a mano non sono credenziali da salvare.
      if (!SourceCredentials.placeholder.hasMatch(text)) {
        await backend.credentials.write(credentialKey, c);
        return (SourceKind.url, extracted.template);
      }
    }
    return (SourceKind.url, text);
  }

  /// File ammessi solo dentro [ServerConfig.playlistDir], collegamenti
  /// compresi: chi ha il token non deve poter leggere altro dal disco.
  String _playlistFile(String name) {
    const outside = ApiError(
      400,
      'invalid',
      'Serve un indirizzo http, ftp o webdav, o un file nella cartella delle playlist',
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

  // ------------------------------------------------------------------ guide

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
      throw const ApiError(400, 'invalid', 'Servono name e location');
    }
    if (name.contains('/') || AppServices.isPlaylistGuide(name)) {
      throw const ApiError(400, 'invalid', 'name: nome non ammesso');
    }
    if ((await backend.guides()).any((g) => g.name == name)) {
      throw const ApiError(409, 'exists', 'Esiste già una guida con quel nome');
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

  // ------------------------------------------------- impostazioni e utenti

  /// Chiede l'aggiornamento, se è il momento: mai durante una registrazione,
  /// perché alla fine il server si riavvia.
  void _runUpdate() {
    if (!updates.canRun) {
      throw const ApiError(
        409,
        'update_manual',
        'Questo server non può aggiornarsi dalla pagina: usa il comando '
            'scritto qui sotto',
      );
    }
    if (updates.running) {
      throw const ApiError(409, 'update_running', 'Sto già aggiornando');
    }
    if (recorder.all.any((r) => r.state == RecordingState.recording)) {
      throw const ApiError(
        409,
        'recording',
        'C\'è una registrazione in corso: alla fine dell\'aggiornamento il '
            'server si riavvia e la interromperebbe. Riprova quando è finita',
      );
    }
    try {
      updates.ask();
    } on FileSystemException {
      throw const ApiError(
        500,
        'update_request',
        'Non riesco a chiedere l\'aggiornamento: usa il comando scritto qui '
            'sotto',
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

  /// Gruppi dei canali nell'ordine dell'albero, contenitori compresi.
  List<String> _groups() => {
    for (final c in _library.channels)
      for (var n = 1; n <= c.group.length; n++)
        ServerUser.groupName(c.group.take(n)),
  }.toList();

  static const _noName = ApiError(400, 'invalid', 'name: serve un nome');

  String? _userName(Map<String, Object?> body, {String? except}) {
    final name = _text(body, 'name', max: 60);
    if (name != null && users.nameTaken(name, except: except)) {
      throw const ApiError(409, 'exists', 'Esiste già un utente con quel nome');
    }
    return name;
  }

  void _editUser(String id, Map<String, Object?> body) {
    final user = users[id] ?? (throw _notFound);
    final hidden = _typed<List<Object?>>(body, 'hiddenGroups');
    if (hidden != null &&
        (hidden.length > 5000 || hidden.any((g) => g is! String))) {
      throw const ApiError(400, 'invalid', 'hiddenGroups: elenco non valido');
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
          // Dopo «#» l'indirizzo non arriva mai a un server né a un registro.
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

  // ------------------------------------------------------------------ corpo

  static Future<Map<String, Object?>> _body(
    HttpRequest req, {
    int max = 64 * 1024,
  }) async {
    final bytes = <int>[];
    await for (final chunk in req) {
      bytes.addAll(chunk);
      if (bytes.length > max) {
        throw const ApiError(413, 'too_large', 'Richiesta troppo grande');
      }
    }
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is Map<String, Object?>) return data;
    } on FormatException {
      // Below.
    }
    throw const ApiError(400, 'invalid', 'Serve un oggetto JSON');
  }

  static T? _typed<T extends Object>(Map<String, Object?> body, String key) {
    final v = body[key];
    if (v == null) return null;
    return v is T ? v : throw ApiError(400, 'invalid', '$key: tipo non valido');
  }

  static String? _text(Map<String, Object?> body, String key, {int max = 200}) {
    final v = _typed<String>(body, key)?.trim();
    if (v == null || v.isEmpty) return null;
    if (v.length > max || v.contains(RegExp(r'[\x00-\x1f]'))) {
      throw ApiError(400, 'invalid', '$key: valore non valido');
    }
    return v;
  }

  static Duration? _hours(Map<String, Object?> body) {
    final h = _typed<num>(body, 'refreshHours');
    if (h == null) return null;
    if (h < 0.5 || h > 24 * 30) {
      throw const ApiError(400, 'invalid', 'refreshHours: tra 0,5 e 720');
    }
    return Duration(minutes: (h * 60).round());
  }
}

/// Chi sta guardando: il token da scrivere nei suoi indirizzi e, se non è
/// quello comune, l'utente.
final class _Viewer {
  const _Viewer(this.token, this.user, {this.control = false});

  final String token;
  final ServerUser? user;

  /// Può registrare.
  final bool control;

  bool sees(ServedChannel c) => user?.sees(c) ?? true;

  ChannelIndex filter(ChannelIndex index) =>
      user == null ? index : index.where(sees);
}

// Funzioni a sé: le closure mandate all'isolate degli archivi non devono
// portarsi dietro il server (socket e timer non si possono trasferire).

Future<List<(PlaylistSource, SourceStatus?)>> _readSources(Backend b) => b.run(
  (s) => [
    for (final p in s.library.sources()) (p, s.library.sourceStatus(p.id)),
  ],
);

/// Un canale mandato alla TV: posizione nell'elenco e versioni.
typedef _Sent = ({
  int at,
  ServedChannel channel,
  List<Map<String, Object?>> variants,
});
