// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:palinsestra_server/palinsestra_server.dart';
import 'package:storage_core/storage_core.dart';
import 'package:test/test.dart';

/// Fake source: playlist, guide and streams of various kinds.
class Upstream {
  late final HttpServer http;

  /// Connections open now and requests received, by path.
  final open = <String, int>{};
  final hits = <String, int>{};
  final agents = <String, String?>{};

  /// Paths that now answer 503.
  final down = <String>{};

  /// Streams under way to be interrupted on command.
  final _live = <String, List<HttpResponse>>{};
  String playlist = '';

  String get base => 'http://127.0.0.1:${http.port}';

  /// Catch-ups requested.
  final replays = <String>[];

  /// An Xtream Codes login with two films and a series.
  static Object _xtream(Map<String, String> q) => switch (q['action']) {
    'get_vod_categories' => [
      {'category_id': '1', 'category_name': 'Azione'},
      {'category_id': '2', 'category_name': 'Adulti'},
    ],
    'get_vod_streams' => [
      {
        'stream_id': 7,
        'name': 'Il viaggio',
        'category_id': '1',
        'container_extension': 'mkv',
        'added': '1700000000',
      },
      {
        'stream_id': 8,
        'name': 'Vietato',
        'category_id': '2',
        'container_extension': 'mp4',
      },
    ],
    'get_series_categories' => [
      {'category_id': '1', 'category_name': 'Drammi'},
    ],
    'get_series' => [
      {'series_id': 3, 'name': 'La serie', 'category_id': '1'},
    ],
    'get_vod_info' => {
      'info': {'plot': 'Si parte.', 'duration_secs': 5400},
      'movie_data': {'container_extension': 'mkv'},
    },
    'get_series_info' => {
      'info': {'plot': 'Si ride.'},
      'episodes': {
        '1': [
          {
            'id': '31',
            'episode_num': 1,
            'title': 'Pilota',
            'container_extension': 'mp4',
          },
        ],
      },
    },
    null => {
      'user_info': {'auth': 1, 'status': 'Active'},
    },
    _ => <Object?>[],
  };

  /// Other programmes in the guide.
  String hlsExtra = '';

  /// Last licence request: one of its headers and the body.
  (String?, String)? licence;

  /// Another playlist, with the same channels without protection.
  String openList = '';
  String moreGuide = '';

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen(_handle);
  }

  /// Interrupts the streams under way on [path].
  void cut(String path) => _live.remove(path);

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    final res = req.response;
    hits[path] = (hits[path] ?? 0) + 1;
    agents[path] = req.headers.value('user-agent');
    if (down.contains(path)) {
      res.statusCode = 503;
      return res.close();
    }
    switch (path) {
      case '/player_api.php' || '/xmltv.php':
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(_xtream(req.uri.queryParameters)));
      case '/movie/u/segreta/7.mkv' || '/series/u/segreta/31.mp4':
        res.headers.set('content-type', 'video/x-matroska');
        res.contentLength = 4;
        res.write('FILM');
      case '/archivio/a':
        replays.add(req.uri.query);
        res.headers.set('content-type', 'video/mp2t');
        res.write('ARCHIVIO');
      case '/list.m3u':
        res.write(playlist);
      case '/libera.m3u':
        res.write(openList);
      case '/epg.xml':
        String t(int h) => xmltvTime(DateTime.now().add(Duration(hours: h)));
        res.write(
          '<tv><channel id="Uno.it"><display-name>Uno</display-name></channel>'
          '<programme start="${t(-1)}" stop="${t(1)}" channel="Uno.it">'
          '<title>Tizio &amp; Caio</title></programme>$moreGuide</tv>',
        );
      case '/bloccato.mp4':
        res.statusCode = 451;
      case '/page':
        res.headers.contentType = ContentType.html;
        res.write('<html>scaduto</html>');
      case '/film.mp4':
        const body = '0123456789';
        final range = req.headers.value('range');
        res.headers.set('content-type', 'video/mp4');
        final m = RegExp(r'bytes=(\d+)-').firstMatch(range ?? '');
        final part = m == null ? body : body.substring(int.parse(m[1]!));
        if (m != null) {
          res.statusCode = 206;
          res.headers.set('content-range', 'bytes ${m[1]}-9/10');
        }
        res.contentLength = part.length;
        res.write(part);
      case '/dash/a.mpd' || '/dash/b.mpd' || '/dash/drm.mpd':
        res.headers.set('content-type', 'application/dash+xml');
        res.write(
          '<MPD type="dynamic"><Location>b.mpd?k=segreto</Location><Period>'
          '<AdaptationSet>${path.contains('drm') ? '<ContentProtection/>' : ''}'
          '<SegmentTemplate media="\$Number\$.m4s?k=segreto" duration="1"/>'
          '<Representation id="1" bandwidth="1"/></AdaptationSet></Period>'
          '</MPD>',
        );
      case '/dash/wv.mpd':
        res.write('<MPD>urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed</MPD>');
      case '/lic':
        licence = (
          req.headers.value('x-t'),
          await utf8.decoder.bind(req).join(),
        );
        res.write('{"license":"T0s="}');
      case '/dash/7.m4s' || '/dash/8.m4s':
        res.contentLength = 1;
        res.write(path[6]);
      case '/hls/master.m3u8':
        res.write(
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360\n'
          'media.m3u8?k=segreto\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=9,RESOLUTION=1920x1080\n'
          'big.m3u8\n',
        );
      case '/hls/media.m3u8' || '/hls/big.m3u8':
        res.write('#EXTM3U\n$hlsExtra#EXTINF:4,\nseg.ts?k=segreto\n');
      case '/hls/seg.ts':
        res.contentLength = 4;
        res.write('SEGM');
      case _ when path.startsWith('/live/'):
        res
          ..bufferOutput = false
          ..headers.set('content-type', 'video/mp2t');
        open[path] = (open[path] ?? 0) + 1;
        (_live[path] ??= []).add(res);
        var running = true;
        unawaited(
          res.done.then((_) {}, onError: (_) {}).whenComplete(() {
            running = false;
          }),
        );
        // A recognisable "TS" packet every 20 ms.
        while (running && (_live[path]?.contains(res) ?? false)) {
          res.add(List.filled(188, path.codeUnitAt(path.length - 1)));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        open[path] = open[path]! - 1;
      default:
        res.statusCode = 404;
    }
    await res.close();
  }
}

class FakeResolver implements PluginResolver, WltvCatalog, WltvAddon {
  FakeResolver(this.url);
  String url;

  /// Protection found by opening a channel.
  DrmInfo? drm;
  int opened = 0;

  /// Where the composed list leads (in the tests, a file served by the fake
  /// provider).
  String listBase = '';
  Map<String, Set<String>>? asked;

  WltvAddonStatus addon = const WltvAddonStatus(
    installed: '1.0, hotfix 8',
    previous: '1.0, hotfix 7',
  );

  @override
  Future<WltvAddonStatus> addonStatus() async => addon;

  @override
  Future<WltvAddonStatus> updateAddon() async =>
      throw const WltvException('update_failed', 'Non si è scaricato');

  @override
  Future<WltvAddonStatus> rollbackAddon() async => addon = WltvAddonStatus(
    installed: addon.previous,
    skipped: addon.installed,
  );

  @override
  Future<String?> check() async => null;

  @override
  Future<List<WltvList>> lists() async => away
      ? throw const WltvException('unreachable', 'component away')
      : const [
          WltvList('tv', 'Canali di prova', [(id: 'g1', name: 'Piazza')]),
        ];

  /// The component does not answer.
  bool away = false;

  @override
  Future<String> listUrl(Map<String, Set<String>> picks) async {
    asked = picks;
    return '$listBase/list.m3u';
  }

  @override
  bool handles(String url) => isWltvUrl(url);

  @override
  Future<ResolvedStream> resolve(String _) async {
    opened++;
    return ResolvedStream(
      url: url,
      headers: {'User-Agent': 'da-sidecar'},
      drm: drm,
    );
  }
}

/// A device with Palinsestra: the sync requests and nothing else.
class FakeDevice {
  static final token = 'c' * 64;

  final lists = <Map<String, Object?>>[];
  HttpServer? _http;
  bool app = false, left = false;

  /// Playlists it does not want, by the end of their address.
  String? refuses;

  int get port => _http!.port;
  String get address => '127.0.0.1:$port';

  Future<void> start([int port = 0]) async =>
      _http = (await HttpServer.bind('127.0.0.1', port))..listen(_handle);

  Future<void> stop() async => _http?.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final body = await utf8.decodeStream(req);
    final data = body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(body) as Map<String, Object?>;
    final res = req.response..headers.contentType = ContentType.json;
    Object answer = const <String, Object?>{};
    final path = req.uri.path;
    if (path != '/login' &&
        req.headers.value('authorization') != 'Bearer $token') {
      res.statusCode = 401;
      answer = {'message': 'no'};
    } else {
      switch (path) {
        case '/login':
          if (data['code'] == '123456') {
            app = data['app'] == true;
            answer = {'token': token};
          } else {
            res.statusCode = 400;
            answer = {'message': 'Codice sbagliato'};
          }
        case '/api/state':
          answer = {'device': 'TV LG'};
        case '/api/pull':
          final stamp = jsonEncode(lists);
          answer = data['known'] == stamp
              ? {'same': true}
              : {'stamp': stamp, 'lists': lists};
        case '/api/put':
          final given = data['list']! as Map<String, Object?>;
          if (refuses case final end?
              when '${(given['link'] as Map?)?['url']}'.endsWith(end)) {
            res.statusCode = 400;
            answer = {'message': 'Memoria piena'};
            break;
          }
          final old = lists.where((l) => l['id'] == given['id']).firstOrNull;
          old == null ? lists.add({...given}) : old.addAll(given);
        case '/api/leave':
          left = true;
      }
    }
    res.write(jsonEncode(answer));
    await res.close();
  }
}

/// On its own: the closure goes to the databases' isolate.
ServicesFactory servicesIn(String dir) => (vault) {
  final data = DataDir.resolve(root: dir, environment: const {})..ensure();
  return AppServices.create(
    library: LibraryStore.openIn(data),
    epg: EpgStore.openIn(data),
    cacheDir: '${data.cache}/playlists',
    credentials: vault,
    dataDir: data,
  );
};

Future<List<EpgFeed>> _feeds(Backend b) => b.run((s) => s.epg.feeds());

/// Fake VPN component: it answers like the real one and declares as its port
/// the one written in the configuration.
const _vpnHelper = r'''#!/bin/sh
read -r line
case "$line" in *'"install":true'*)
  while read -r line; do
    case "$line" in
      *'"do":"inspect"'*)
        for f in $(echo "$line" | grep -o '/[^"]*'); do
          grep -q '^ok-android' "$f" && echo '{"event":"package","file":"'$f'","kind":"android","version":"0.1.0","code":4,"minSdk":26}'
        done
        echo '{"event":"inspected"}';;
      *'"do":"scan"'*)
        echo '{"event":"found","kind":"android","address":"192.168.1.50","port":5555}'
        echo '{"event":"scanned"}';;
      *'"do":"install"'*) echo '{"event":"done","name":"Finta","version":"0.1.0","off":true}';;
    esac
  done
  exit 0;;
esac
port=$(echo "$line" | sed 's/.*PORTA\([0-9]*\).*/\1/')
case "$line" in
  *PASSWORD*'"username"'*'"check":true'*|*BUONA*'"check":true'*) echo '{"event":"checked","kind":"openvpn","login":false,"endpoint":"ch.example:1194","full":true,"private":[]}'; exit 0 ;;
  *PASSWORD*'"check":true'*) echo '{"event":"checked","kind":"openvpn","login":true,"endpoint":"ch.example:1194","full":true,"private":[]}'; exit 0 ;;
  *'"check":true'*) echo '{"event":"error","message":"manca PrivateKey"}'; exit 1 ;;
esac
echo '{"event":"ready","port":'$port',"private":["127.0.0.0/8"]}'
echo '{"event":"status","state":"idle"}'
while read -r line; do
  case "$line" in *'"connect":true'*) echo '{"event":"status","state":"up"}' ;; esac
done
''';

void main() {
  const admin = 'token-di-prova-abbastanza-lungo';
  late Directory tmp;
  late Upstream up;
  late PalinsestraServer server;
  late HttpClient client;
  late int? free;
  late FakeResolver resolver;

  setUp(() async {
    free = 100 * 1000 * 1000 * 1000;
    tmp = Directory.systemTemp.createTempSync('palinsestra-srv');
    up = Upstream();
    await up.start();
    final b = up.base;
    up.playlist =
        '''
#EXTM3U url-tvg="$b/epg.xml"
#EXTINF:-1 tvg-id="Uno.it" tvg-logo="http://l/1.png" group-title="Italia | News",Uno
#EXTVLCOPT:http-user-agent=Speciale
$b/live/a
#EXTINF:-1 tvg-id="Uno.it" group-title="Italia | News",Uno HD
$b/live/b
#EXTINF:-1 group-title="Altro",Due
$b/hls/master.m3u8
#EXTINF:3600 group-title="Film",Tre
$b/film.mp4
#EXTINF:-1 group-title="Altro",Quattro
udp://@239.0.0.1:1234
#EXTINF:-1 group-title="Altro",Cinque
plugin://plugin.video.wltvhelper/?play/rai/Rai 1
#EXTINF:-1 group-title="Altro",Sei
$b/page
''';
    // Short tests: no margins, except where they are needed.
    File('${tmp.path}/settings.json')
        .writeAsStringSync('{"marginBefore": 0, "marginAfter": 0}');
    final helper = File('${tmp.path}/vpn-helper')
      ..writeAsStringSync(_vpnHelper);
    Process.runSync('chmod', ['+x', helper.path]);
    server = await PalinsestraServer.start(
      ServerConfig(
        dataDir: DataDir.resolve(root: tmp.path, environment: const {}),
        playlistDir: '${tmp.path}/playlists',
        backupDir: '${tmp.path}/backups',
        recordingsDir: '${tmp.path}/rec',
        host: '127.0.0.1',
        port: 0,
        backupEvery: Duration.zero,
        backupKeep: 2,
      ),
      backend: await Backend.spawn(
        servicesIn(tmp.path),
        credentials: ServerVault('${tmp.path}/secrets.json'),
      ),
      tokens: AccessTokens(admin),
      hub: StreamHub(
        resolver: resolver = FakeResolver('$b/live/p')..listBase = b,
        stallTimeout: const Duration(milliseconds: 600),
        retry: const RetryBackoff(base: Duration(milliseconds: 50)),
        giveUpAfter: const Duration(seconds: 2),
        playlistTtl: const Duration(milliseconds: 300),
      ),
      vpnKeys: FileSecretStore(File('${tmp.path}/vpn-keys.json')),
      vpnHelper: helper.path,
      syncEvery: const Duration(milliseconds: 200),
      log: (_) {},
      free: (_) async => free,
    );
    await server.ready;
    client = HttpClient();
  });

  test('it starts even if the linked disks are missing', () async {
    final root = Directory('${tmp.path}/b')..createSync();
    // A folder cannot be created under a file: as on a disconnected disk.
    final gone = File('${root.path}/gone')..createSync();
    final b = await PalinsestraServer.start(
      ServerConfig(
        dataDir: DataDir.resolve(root: root.path, environment: const {}),
        playlistDir: '${gone.path}/playlists',
        backupDir: '${gone.path}/backups',
        recordingsDir: '${gone.path}/recordings',
        host: '127.0.0.1',
        port: 0,
        backupEvery: Duration.zero,
        backupKeep: 2,
      ),
      backend: await Backend.spawn(
        servicesIn(root.path),
        credentials: ServerVault('${root.path}/secrets.json'),
      ),
      tokens: AccessTokens(admin),
      log: (_) {},
    );
    addTearDown(b.close);
    await b.ready;
    final r = await (await client.get('127.0.0.1', b.port, '/health')).close();
    expect(r.statusCode, 200);
  });

  tearDown(() async {
    client.close(force: true);
    await server.close();
    await up.http.close(force: true);
    tmp.deleteSync(recursive: true);
  });

  Future<HttpClientResponse> send(
    String method,
    String path, {
    String? token,
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}').resolve(path),
    );
    if (token != null) req.headers.set('authorization', 'Bearer $token');
    headers.forEach(req.headers.set);
    if (body != null) req.write(jsonEncode(body));
    return req.close();
  }

  Future<String> text(HttpClientResponse r) => utf8.decodeStream(r);

  Future<Object?> api(
    String method,
    String path, {
    Object? body,
    int status = 200,
  }) async {
    final r = await send(method, '/v1/$path', token: admin, body: body);
    final t = await text(r);
    expect(r.statusCode, status, reason: t);
    return jsonDecode(t);
  }

  Future<void> addList() => api(
    'POST',
    'sources',
    status: 201,
    body: {'name': 'Prova', 'location': '${up.base}/list.m3u', 'id': 'p'},
  );

  /// Path (with token) of the stream of channel [name].
  Future<String> streamOf(String name) async {
    final all = await api('GET', 'channels') as List;
    final c = all.cast<Map<String, Object?>>().firstWhere(
      (c) => c['name'] == name,
    );
    return '/stream/${c['id']}?token=${server.tokens.player}';
  }

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 700 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue);
  }

  test('token: each opens only what it is entitled to', () async {
    final player = server.tokens.player;
    Future<int> code(String path, [String? token]) async {
      final r = await send('GET', path, token: token);
      await r.drain<void>();
      return r.statusCode;
    }

    expect(await code('/health'), 200);
    expect(await code('/'), 200);
    expect(await code('/playlist.m3u'), 401);
    expect(await code('/playlist.m3u?token=$player'), 200);
    expect(await code('/v1/status'), 401);
    expect(await code('/v1/status', player), 401);
    expect(await code('/v1/status?token=$admin'), 401);
    expect(await code('/v1/status', admin), 200);
    expect(await code('/v1/niente', admin), 404);
  });

  test('errors in the language of whoever asks', () async {
    Future<String> message(String accept) async {
      final r = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}/v1/niente'),
      );
      r.headers
        ..set('Authorization', 'Bearer $admin')
        ..set('Accept-Language', accept);
      final text = await utf8.decodeStream(await r.close());
      return (jsonDecode(text) as Map)['message'] as String;
    }

    final (it, en) = (await message('it-IT'), await message('en-US'));
    expect(it, contains('ovat'));
    expect(en, 'Not found');
  });

  // A syntax error blocks the whole page, and the other tests do not see it.
  final node = Platform.isWindows ? 'node.exe' : 'node';
  final hasNode = (Platform.environment['PATH'] ?? '')
      .split(Platform.isWindows ? ';' : ':')
      .any((d) => File('$d/$node').existsSync());
  test('the JavaScript of the pages is valid', () async {
    for (final path in [
      '/admin.js',
      '/tidy.js',
      '/web/app.js',
      '/web/player.js',
      '/web/library.js',
      '/web/watch.js',
      '/tv/tv.js',
      '/tv/extra.js',
      '/tv/rules.js',
      '/tv/guide.js',
      '/tv/probe.js',
      '/tv/qr.js',
      '/tv/info.js',
      '/tv/keys.js',
      '/tv/parental.js',
      '/tv/playback.js',
      '/tv/official.js',
      '/lists/remote.js',
    ]) {
      final js = File('${tmp.path}/pagina.js')
        ..writeAsStringSync(await text(await send('GET', path)));
      final r = Process.runSync('node', ['--check', js.path]);
      expect(r.exitCode, 0, reason: '$path: ${r.stderr}');
    }
  }, skip: hasNode ? false : 'serve Node.js');

  test('duplicates: only hidden, in bulk only the certain ones', () async {
    up.playlist =
        '#EXTM3U\n'
        '#EXTINF:-1 tvg-id="r3" group-title="TV",Rai 3\nhttp://a/u:segreto@x/3\n'
        '#EXTINF:-1 tvg-id="r3" group-title="HD",Rai 3 HD\nhttp://a/3hd\n'
        '#EXTINF:-1 tvg-id="r3" group-title="Regionali",Rai 3 Lazio\nhttp://a/3l\n'
        '#EXTINF:-1 group-title="TV",La7\nhttp://a/7?password=segreto\n'
        '#EXTINF:-1 group-title="Altri",La7 +1\nhttp://a/7?password=segreto\n';
    await addList();
    Future<Map<String, Object?>> ask([Object? body]) async =>
        await api(body == null ? 'GET' : 'POST', 'duplicates', body: body)
            as Map<String, Object?>;
    Future<List<String>> names() async => [
      for (final c in await api('GET', 'channels') as List)
        '${(c as Map)['name']}',
    ];
    final before = await ask();
    final sets = (before['sets'] as List).cast<Map<String, Object?>>();
    expect(
      {for (final d in sets) d['reason']: d['certain']},
      {'sameUrl': false, 'sameTvgId': true},
    );
    expect('$before', isNot(contains('password=segreto')));
    final done = await ask({'certain': true});
    expect(done['hidden'], [
      {'playlist': 'p', 'title': 'Rai 3 HD', 'ordinal': 0},
    ]);
    expect(await names(), ['Rai 3', 'La7', 'Rai 3 Lazio', 'La7 +1']);
    // Nothing certain is left.
    await api('POST', 'duplicates', body: {'certain': true}, status: 409);
    await ask({'show': done['hidden']});
    expect(await names(), contains('Rai 3 HD'));

    final same = sets.firstWhere((d) => d['certain'] == false)['id'];
    await ask({'separate': same});
    expect((await ask())['sets'], hasLength(1));
    await ask({'together': same});
    await ask({
      'hide': [same],
    });
    expect(await names(), isNot(contains('La7 +1')));
  });

  test('derived playlists: create, new channels, parents', () async {
    up.playlist =
        '#EXTM3U\n#EXTINF:-1 group-title="TV",Uno\nhttp://a/1\n'
        '#EXTINF:-1 group-title="TV",Due\nhttp://a/2\n';
    await addList();
    final made = await api(
      'POST',
      'derived',
      status: 201,
      body: {
        'name': 'Figlia',
        'parents': [
          {'id': 'p', 'newChannels': 'ignore'},
        ],
        'parentsOff': true,
      },
    ) as Map;
    final id = made['id'] as String;
    Future<Map<String, Object?>> child() async =>
        (await api('GET', 'derived') as Map)[id] as Map<String, Object?>;
    expect((await child())['entries'], 2);
    expect(
      {
        for (final s in await api('GET', 'sources') as List)
          s['id']: s['enabled'],
      },
      {'p': false, id: true},
    );

    // Those there were are in; from now on they are to be approved.
    await api(
      'PATCH',
      'derived/$id',
      body: {
        'parents': [
          {'id': 'p', 'newChannels': 'review'},
        ],
      },
    );
    // Off, the parent still brings the new channels.
    up.playlist += '#EXTINF:-1 group-title="TV",Tre\nhttp://a/3\n';
    await api('POST', 'refresh?source=p');
    await api('POST', 'refresh?source=$id');
    final pending = (await child())['pending'] as List;
    expect(pending.single, containsPair('title', 'Tre'));
    await api(
      'POST',
      'derived/$id/pending',
      status: 409,
      body: {
        'approve': true,
        'entries': [
          {'index': 0, 'title': 'Altro'},
        ],
      },
    );
    await api(
      'POST',
      'derived/$id/pending',
      body: {'approve': true, 'entries': pending},
    );
    expect((await child())['entries'], 3);

    // A playlist cannot come from its own child.
    final nephew = await api(
      'POST',
      'derived',
      status: 201,
      body: {
        'name': 'Nipote',
        'parents': [
          {'id': id},
        ],
      },
    ) as Map;
    await api(
      'PATCH',
      'derived/$id',
      status: 400,
      body: {
        'parents': [
          {'id': nephew['id']},
        ],
      },
    );
    await api('PATCH', 'derived/$id', body: {'parents': [], 'follow': false});
    final alone = await child();
    expect(alone['independent'], 3);
    expect(alone['follow'], isFalse);
    await api('PATCH', 'derived/none', status: 404, body: {'follow': true});
  });

  test('groups and order of the server: page and playlists', () async {
    await addList();
    expect(
      await text(await send('GET', '/lists/')),
      File('../tv/remote/index.html').readAsStringSync(),
      reason: 'to be regenerated with tools/embed_tv.dart',
    );
    final denied = await send('GET', '/lists/api/state', token: admin);
    await denied.drain<void>();
    expect(denied.statusCode, 401);
    final token = (await api('POST', 'lists') as Map)['token'] as String;
    Future<Map<String, Object?>> ask(String path, [Object? body]) async {
      final r = await send(
        body == null ? 'GET' : 'POST',
        '/lists/api/$path',
        token: token,
        body: body,
      );
      final t = await text(r);
      expect(r.statusCode, 200, reason: t);
      return jsonDecode(t) as Map<String, Object?>;
    }

    expect((await ask('state'))['device'], 'Palinsestra Server');
    Future<List<String>> groups() async => [
      for (final m in RegExp('group-title="([^"]*)"').allMatches(
        await text(
          await send('GET', '/playlist.m3u?token=${server.tokens.player}'),
        ),
      ))
        m[1]!,
    ];
    final stream = await streamOf('Tre');
    expect((await groups()).first, 'Italia | News');
    await ask('place', {'id': 'p', 'key': 'film', 'to': 0});
    await ask('show', {'id': 'p', 'key': 'italia', 'shown': false});
    expect((await groups()).toSet(), {'Film', 'Altro'});
    expect((await groups()).first, 'Film');
    // Several groups together.
    await ask('show', {
      'id': 'p',
      'keys': ['film', 'altro'],
      'shown': false,
    });
    expect(await groups(), isEmpty);
    await ask('show', {
      'id': 'p',
      'keys': ['film', 'altro'],
      'shown': true,
    });
    expect((await groups()).toSet(), {'Film', 'Altro'});
    expect(await streamOf('Tre'), stream, reason: 'identifier changed');
    expect(
      jsonDecode(File('${tmp.path}/lists.json').readAsStringSync()),
      containsPair('groupOrder', {
        '': ['film'],
      }),
    );
    // The exported file is the playlist as it is seen, with its addresses.
    final file = await ask('export', {'id': 'p'});
    expect(file['full'], isTrue);
    expect(file['text'], startsWith('#EXTM3U'));
    expect(file['text'], isNot(contains('/stream/')));
    expect(
      RegExp('group-title="([^"]*)"').firstMatch(file['text']! as String)![1],
      'Film',
    );
    expect(file['text'], isNot(contains('Italia')));
    // The history takes it back to how it was, and the playlist served follows.
    Future<List<Map<String, Object?>>> past([String? id]) async =>
        ((await ask('history', {'id': ?id}))['items'] as List).cast();
    final order = await past(), settings = await past('p');
    expect(order.first['author'], 'Palinsestra Server');
    expect((await ask('compare', {'version': order.last['id']}))['total'], 1);
    await ask('restore', {'version': order.last['id']});
    await ask('keep', {
      'id': 'p',
      'version': settings.last['id'],
      'name': 'Tutto acceso',
    });
    await ask('restore', {'id': 'p', 'version': settings.last['id']});
    expect((await groups()).first, 'Italia | News');
    expect((await past('p')).last['name'], 'Tutto acceso');
    await ask('leave', {});
    final gone = await send('GET', '/lists/api/state', token: token);
    await gone.drain<void>();
    expect(gone.statusCode, 401);
  });

  test('choosing what to import, before and after adding', () async {
    final token = (await api('POST', 'lists') as Map)['token'] as String;
    Future<Map<String, Object?>> ask(
      String path,
      Map<String, Object?> body, [
      int status = 200,
    ]) async {
      final r = await send(
        'POST',
        '/lists/api/$path',
        token: token,
        body: {'id': 'n', ...body},
      );
      final t = await text(r);
      expect(r.statusCode, status, reason: t);
      return jsonDecode(t) as Map<String, Object?>;
    }

    Future<Set<String>> names() async => {
      for (final c in await api('GET', 'channels') as List)
        (c as Map)['name']! as String,
    };
    List<Map<String, Object?>> items(Map<String, Object?> r) =>
        (r['items']! as List).cast();

    final added = await api(
      'POST',
      'sources',
      status: 201,
      body: {'id': 'n', 'location': '${up.base}/list.m3u', 'choose': true},
    ) as Map;
    expect(added['pending'], isTrue);
    expect(await names(), isEmpty, reason: 'nothing until one chooses');

    var now = await ask('import', {});
    expect(now['selected'], now['all']);
    final groups = items(now);
    expect(groups.first, containsPair('on', true));
    final draft = {'draft': now['draft']};
    // The same request twice (network hiccup) counts once.
    for (var i = 0; i < 2; i++) {
      now = await ask('import', {...draft, 'do': 'invert', 'op': 'x'});
      expect(now['selected'], 0);
    }
    now = await ask('import', {
      ...draft,
      'do': 'pick',
      'on': true,
      'q': 'uno',
      'channels': true,
    });
    final one = items(now).first; // and "Uno HD"
    expect(one['name'], 'Uno');
    expect(now['selected'], 2);
    now = await ask('import', {
      ...draft,
      'do': 'range',
      'from': groups.first['row'],
      'row': groups.last['row'],
      'on': true,
    });
    expect(now['selected'], now['all']);
    now = await ask('import', {...draft, 'do': 'only', 'row': one['row']});
    now = await ask('import', {...draft, 'do': 'new', 'on': false});
    expect(now['new'], isFalse);
    expect(await names(), isEmpty, reason: 'not confirmed yet');
    final state = await ask('choose', draft);
    expect((state['lists']! as List).single, isNot(contains('pending')));
    expect(await names(), {'Uno'});
    await ask('choose', draft, 400); // already used

    // Reopened, it starts from the saved choice; the same channels from another
    // playlist are already present.
    now = await ask('import', {});
    expect(now['selected'], 1);
    expect(now['new'], isFalse);
    await api(
      'POST',
      'sources',
      status: 201,
      body: {'id': 'm', 'location': '${up.base}/list.m3u', 'choose': true},
    );
    now = await ask('import', {'id': 'm'});
    expect(now['present'], 2); // same address, same tvg-id
    now = await ask('import', {
      'id': 'm',
      'draft': now['draft'],
      'do': 'skip',
      'on': true,
    });
    expect(now['skip'], isTrue);
    expect(now['selected'], (now['all']! as int) - 2);
    await ask('import', {'id': 'm', 'draft': 'boh'}, 400);
  });

  test('installs on a TV and lets phones download the app', () async {
    Future<(int, String)> upload(String content) async {
      final req = await client.openUrl(
        'POST',
        Uri.parse('http://127.0.0.1:${server.port}/v1/installer/files'),
      );
      req.headers.set('authorization', 'Bearer $admin');
      req.write(content);
      final r = await req.close();
      return (r.statusCode, await text(r));
    }

    Future<Map<String, Object?>> settled() async {
      for (var i = 0; i < 100; i++) {
        final s = await api('GET', 'installer') as Map<String, Object?>;
        if (s['busy'] == false && s['searching'] == false) return s;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      fail('it does not finish');
    }

    expect((await send('GET', '/v1/installer')).statusCode, 401);
    expect((await upload('una foto')).$1, 400);
    expect((await upload('ok-android')).$1, 200);
    expect(
      [
        for (final f in Directory('${tmp.path}/installers').listSync())
          f.uri.pathSegments.last,
      ],
      ['palinsestra-legacy.apk'],
    );

    await api('POST', 'installer/search', body: {});
    expect((await settled())['targets'], hasLength(1));
    await api(
      'POST',
      'installer/install',
      status: 400,
      body: {'kind': 'android', 'address': '8.8.8.8'},
    );
    await api(
      'POST',
      'installer/install',
      body: {'kind': 'android', 'address': '192.168.1.50'},
    );
    expect((await settled())['stage'], 'done');

    final page = await send(
      'GET',
      '/installa',
      headers: {'user-agent': 'Mozilla/5.0 (Linux; Android 9; AFTKA)'},
    );
    expect(await text(page), contains('href="palinsestra-legacy.apk"'));
    final file = await send('GET', '/installa/palinsestra-legacy.apk');
    expect(await text(file), 'ok-android');
    expect((await send('GET', '/installa/altro')).statusCode, 404);
  });

  test('a paired device stays equal, even after being switched off', () async {
    await addList();
    // The same requests as the real LG TV.
    final tv = FakeDevice();
    await tv.start();
    addTearDown(tv.stop);
    tv.lists.add({
      'id': 'tv1',
      'name': 'Sua',
      'enabled': true,
      'link': {'type': 'm3u', 'url': '${up.base}/list.m3u?password=segreta'},
      'sort': 'list',
      'hidden': <String>[],
      'groups': <String>[],
      'channels': <String, Object?>{},
    });
    Future<Map<String, Object?>> state() async =>
        await api('GET', 'devices') as Map<String, Object?>;
    Future<Map<String, Object?>> device() async =>
        ((await state())['devices']! as List).single as Map<String, Object?>;
    Future<void> soon(FutureOr<bool> Function() ok) async {
      for (var i = 0; i < 100; i++) {
        if (await ok()) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('it did not happen: ${await state()}');
    }

    await api(
      'POST',
      'devices',
      status: 502,
      body: {'address': tv.address, 'code': '000000'},
    );
    await api(
      'POST',
      'devices',
      status: 201,
      body: {'address': tv.address, 'code': '123 456', 'sync': true},
    );
    expect(tv.app, isTrue);
    await soon(() => tv.lists.length == 2);
    await soon(() async => (await api('GET', 'sources') as List).length == 2);
    await soon(() async => (await device())['busy'] == false);
    // Keys and passwords only where they must be.
    for (final name in ['devices.json', 'devices-sync.json']) {
      final saved = File('${tmp.path}/$name').readAsStringSync();
      expect(saved, isNot(contains(FakeDevice.token)));
      expect(saved, isNot(contains('segreta')));
    }

    // Off: the edit waits, then it arrives.
    final port = tv.port;
    await tv.stop();
    await api('PATCH', 'sources/p', body: {'name': 'Rinominata'});
    await soon(() async => (await device())['away'] == true);
    await tv.start(port);
    await api('POST', 'devices/sync');
    Map<String, Object?> there(String id) =>
        tv.lists.firstWhere((l) => l['id'] == id);
    final copy = tv.lists.firstWhere((l) => l['id'] != 'tv1')['id']! as String;
    await soon(() => there(copy)['name'] == 'Rinominata');

    // From the TV to the server, groups included.
    Future<Object?> hidden() async => (await server.lists.records.read())
        .firstWhere((r) => r['id'] == 'p')['hidden'];
    there(copy)
      ..['hidden'] = ['Film']
      ..['groups'] = ['Altro'];
    await soon(() async => '${await hidden()}' == '[Film]');

    // "The device decides them": its choices no longer get through.
    final id = (await device())['id'];
    await api('PATCH', 'devices/$id', body: {'listsOnly': true});
    there(copy)
      ..['hidden'] = <String>[]
      ..['name'] = 'Dalla TV';
    await soon(() => server.lists.sources.any((s) => s.name == 'Dalla TV'));
    expect(await hidden(), ['Film']);

    // Removed from the TV: it asks, and is not removed by itself.
    tv.lists.removeWhere((l) => l['id'] == copy);
    await soon(() async => ((await device())['missing']! as List).isNotEmpty);
    expect(server.lists.sources, hasLength(2));
    await api(
      'POST',
      'devices/$id/missing',
      body: {'list': 'p', 'choice': 'removeToo'},
    );
    await soon(() => server.lists.sources.length == 1);

    await api('DELETE', 'devices/$id');
    expect(tv.left, isTrue);
    expect((await state())['devices'], isEmpty);
    expect(
      File('${tmp.path}/device-keys.json').readAsStringSync(),
      isNot(contains(FakeDevice.token)),
    );
  });

  test('TV: code, visible channels, numbers and guide', () async {
    await addList();
    final page = await send('GET', '/tv');
    expect(page.statusCode, 200);
    expect(
      page.headers.value('content-security-policy'),
      contains("media-src 'self' blob:"),
    );
    await page.drain<void>();
    final lib = await send('GET', '/tv/mpegts.js');
    expect(
      await text(lib),
      File('../third_party/mpegts/mpegts.js').readAsStringSync(),
      reason: 'to be regenerated with tools/embed_tv.dart',
    );
    expect(
      await text(await send('GET', '/tv/tv.js')),
      File('../tv/ui/tv.js').readAsStringSync(),
      reason: 'to be regenerated with tools/embed_tv.dart',
    );
    final health = await send('GET', '/health');
    expect(health.headers.value('access-control-allow-origin'), '*');
    await health.drain<void>();

    Future<Map<String, Object?>> tv(String path, {String? token}) async {
      final r = await send('GET', '/tv/$path', token: token);
      expect(r.statusCode, 200);
      return jsonDecode(await text(r)) as Map<String, Object?>;
    }

    // The TV asks for a code, the administrator types it, the TV collects the
    // token.
    final r = await send('POST', '/tv/pair');
    final asked = jsonDecode(await text(r)) as Map<String, Object?>;
    expect(asked['code'], matches(r'^\d{6}$'));
    expect(await tv('pair/${asked['key']}'), {'token': null});
    final wrong = asked['code'] == '000000' ? '111111' : '000000';
    await api('POST', 'tv', body: {'code': wrong}, status: 404);
    final anna = server.users.add('Anna');
    server.users.save(anna.copyWith(hiddenGroups: {'Italia'}));
    await api('POST', 'tv', body: {'code': asked['code'], 'user': anna.id});
    final token = (await tv('pair/${asked['key']}'))['token']! as String;
    expect(token, anna.token);
    final again = await send('GET', '/tv/pair/${asked['key']}');
    await again.drain<void>();
    expect(again.statusCode, 404);

    final denied = await send('GET', '/tv/channels');
    await denied.drain<void>();
    expect(denied.statusCode, 401);

    List<Object?> numbers(Map<String, Object?> d) => [
      for (final c in (d['channels']! as List).cast<Map<String, Object?>>())
        (c['name'], c['number'], c['kind']),
    ];
    // "Quattro" (udp) cannot be relayed: it does not appear, but it is counted.
    final all = await tv('channels', token: server.tokens.player);
    expect(numbers(all), [
      ('Uno', null, null),
      ('Due', null, 'hls'),
      ('Cinque', null, null),
      ('Sei', null, null),
      ('Tre', null, 'file'),
    ]);
    expect(all['numbered'], isFalse);
    expect(all['skipped'], 1);
    // "Uno" and "Uno HD" are the same channel: only once, with a choice.
    final uno = (all['channels']! as List).first as Map;
    final versions = (uno['variants'] as List).cast<Map<String, Object?>>();
    expect(
      [for (final v in versions) (v['name'], v['safe'])],
      [('Uno', true), ('Uno HD', true)],
    );
    expect(versions.first['id'], uno['id']);
    final hd = versions.last['id'];
    Future<int> open(Object? id, String token) async {
      final r = await send('HEAD', '/stream/$id?token=$token');
      await r.drain<void>();
      return r.statusCode;
    }

    expect(await open(hd, server.tokens.player), 200);
    expect(await open('${uno['id']}~niente', server.tokens.player), 404);
    // The variant of a hidden channel stays hidden too.
    expect(await open(hd, token), 404);
    // Anna does not see "Italia".
    final hers = await tv('channels', token: token);
    expect(numbers(hers).first, ('Due', null, 'hls'));

    final id = ((all['channels']! as List).first as Map)['id'];
    var now = <String, Object?>{};
    for (var i = 0; i < 50; i++) {
      now = await tv('now?ids=$id,niente', token: server.tokens.player);
      if ((now[id]! as Map)['now'] != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(((now[id]! as Map)['now'] as Map)['title'], 'Tizio & Caio');
    expect(await tv('now?ids=$id', token: token), isEmpty);
  });

  group('VPN', () {
    late HttpServer proxy;
    late List<String> passed;

    /// It acts as the tunnel: what goes through the VPN arrives here.
    setUp(() async {
      passed = [];
      proxy = await HttpServer.bind('127.0.0.1', 0);
      proxy.listen((r) async {
        passed.add('${r.uri.host}${r.uri.path}');
        r.response.headers.set('content-type', 'video/mp4');
        r.response.contentLength = 4;
        r.response.write('SVIZ');
        await r.response.close();
      });
    });
    tearDown(() async {
      NetworkOptions.routes = const NetworkRoutes();
      await proxy.close(force: true);
    });

    Future<Map<String, Object?>> add(String name, String config) async =>
        await api(
          'POST',
          'vpn',
          status: 201,
          body: {'name': name, 'config': '$config PORTA${proxy.port} '},
        ) as Map<String, Object?>;

    String idIn(Map<String, Object?> vpn) =>
        ((vpn['profiles']! as List).last as Map<String, Object?>)['id']
            as String;

    Future<void> list(String entries) async {
      up.playlist = '#EXTM3U\n$entries';
      await addList();
    }

    test('only the chosen channel or group; the keys apart', () async {
      // Names that do not exist outside the fake tunnel.
      await list(
        '#EXTINF:-1 group-title="Svizzera",RSI\nhttp://rsi.invalid/f.mp4\n'
        '#EXTINF:-1 group-title="Svizzera",SRF\nhttp://srf.invalid/f.mp4\n'
        '#EXTINF:-1 group-title="Italia",Rai\n${up.base}/film.mp4\n',
      );
      final v = await add('Svizzera', 'BUONA segretissima');
      final id = idIn(v);
      expect(jsonEncode(v), isNot(contains('segretissima')));
      await server.vpn.flush();
      expect(
        File('${tmp.path}/vpn.json').readAsStringSync(),
        isNot(contains('segretissima')),
      );
      final keys = File('${tmp.path}/vpn-keys.json');
      expect(keys.readAsStringSync(), contains('segretissima'));
      expect(keys.statSync().modeString(), 'rw-------');

      final rsi = await streamOf('RSI'), srf = await streamOf('SRF');
      final channel = Uri.parse(rsi).pathSegments.last;
      await api('PUT', 'vpn/rules', body: {'channel': channel, 'vpn': id});
      expect(await text(await send('GET', rsi)), 'SVIZ');
      expect((await send('GET', srf)).statusCode, 502);
      expect(
        await text(await send('GET', await streamOf('Rai'))),
        '0123456789',
      );
      expect(passed.toSet(), {'rsi.invalid/f.mp4'});

      final targets = (await api('GET', 'vpn/targets') as List)
          .cast<Map<String, Object?>>();
      final group = targets.firstWhere(
        (t) => (t['label'] as String).endsWith('Svizzera'),
      );
      expect(targets.map((t) => t['target']), contains('s:p'));
      await api(
        'PUT',
        'vpn/rules',
        body: {'target': group['target'], 'vpn': id},
      );
      expect(await text(await send('GET', srf)), 'SVIZ');
      // Nothing else goes through it, and it says what it applies to.
      expect((await api('GET', 'vpn') as Map)['everything'], isNull);
      // Several in one go; the channel wins over its group.
      await api(
        'PUT',
        'vpn/rules',
        body: {
          'items': [
            {'channel': channel},
          ],
          'vpn': null,
        },
      );
      await api('POST', 'vpn/$id/disconnect');
      expect((await send('GET', rsi)).statusCode, 502);

      await api('DELETE', 'vpn/$id');
      expect(keys.readAsStringSync(), isNot(contains('segretissima')));
      expect((await send('GET', srf)).statusCode, 502);
    });

    test('the viewer chooses for the channel, a user can only read', () async {
      await list('#EXTINF:-1 group-title="G",RSI\nhttp://rsi.invalid/f.mp4\n');
      final id = idIn(await add('Svizzera', 'BUONA'));
      final rsi = await streamOf('RSI');
      final path = '/tv/vpn?channel=${Uri.parse(rsi).pathSegments.last}';
      final player = server.tokens.player;
      Future<Map<String, Object?>> ask(String method, [Object? body]) async =>
          jsonDecode(
            await text(await send(method, path, token: player, body: body)),
          ) as Map<String, Object?>;
      expect(await ask('GET'), {
        'enabled': true,
        'editable': true,
        'levels': ['channel', 'group', 'playlist'],
        'label': 'RSI',
        'own': false,
        'vpn': null,
        'inherited': null,
        'scopes': [
          {'of': 'channel', 'label': 'RSI', 'own': false, 'vpn': null},
          {'of': 'group', 'label': 'G', 'own': false, 'vpn': null},
          {'of': 'playlist', 'label': 'Prova', 'own': false, 'vpn': null},
        ],
        'why': null,
        'profiles': [
          {'id': id, 'name': 'Svizzera', 'state': 'off'},
        ],
      });
      expect((await ask('PUT', {'vpn': id}))['vpn'], id);
      expect(await text(await send('GET', rsi)), 'SVIZ');
      // "Only this": the wider choices that use a VPN go.
      await send('PUT', '$path&of=group', token: player, body: {'vpn': id});
      final only = await ask('PUT', {'vpn': id, 'only': true});
      expect(
        [for (final s in only['scopes'] as List) (s as Map)['vpn']],
        [id, null, null],
      );
      final marks = await send('GET', path.split('?').first, token: player);
      expect(jsonDecode(await text(marks)), {
        'channels': {Uri.parse(rsi).pathSegments.last: 'Svizzera'},
      });
      // Out of the VPN, without leaving a choice behind.
      expect((await ask('PUT', {'vpn': null, 'only': true}))['own'], false);
      expect((await ask('PUT', {'inherit': true}))['own'], false);
      final byGroup = await send(
        'PUT',
        '$path&of=group',
        token: player,
        body: {'vpn': id},
      );
      expect(
        jsonDecode(await text(byGroup)),
        allOf(containsPair('label', 'G'), containsPair('own', true)),
      );
      expect(await ask('GET'), containsPair('inherited', id));
      // As a linked app sees it.
      final app = ServerVpn.ofStream('http://127.0.0.1:${server.port}$rsi')!;
      final seen = await app.read();
      expect((seen.own, seen.nameOf(seen.inherited)), (false, 'Svizzera'));
      expect((await app.choose('channel', null)).vpn, isNull);
      expect((await app.inherit('group')).own, isFalse);
      expect((await app.inherit('channel')).own, isFalse);
      await api('POST', 'users', status: 201, body: {'name': 'Ospite'});
      final guest = server.users.all.single.token;
      expect((await send('GET', path, token: guest)).statusCode, 200);
      final denied = await send('PUT', path, token: guest, body: {'vpn': id});
      expect(denied.statusCode, 403);
      expect((await send('GET', path)).statusCode, 401);
    });

    test(
      'blocked by country: finds the VPN by itself and remembers it',
      () async {
        // A normal proxy acts as "the Internet from here", which answers 451.
        NetworkOptions.current = NetworkOptions(
          proxy: '127.0.0.1:${up.http.port}',
        );
        addTearDown(() => NetworkOptions.current = const NetworkOptions());
        await list(
          '#EXTINF:-1 tvg-id="rsi.ch" group-title="G",RSI\n'
          'http://rsi.invalid/bloccato.mp4\n',
        );
        final id = idIn(await add('Svizzera', 'BUONA'));
        expect(server.vpn.auto, isFalse, reason: 'off by default');
        server.vpn.setAuto(true);
        expect(await text(await send('GET', await streamOf('RSI'))), 'SVIZ');
        final rules =
            (await api('GET', 'vpn') as Map<String, Object?>)['rules'] as List;
        expect(rules.single, containsPair('vpn', id));
      },
    );

    test('clear errors: password, wrong file, country', () async {
      final r = await api(
        'POST',
        'vpn',
        status: 422,
        body: {'config': 'PASSWORD'},
      );
      expect((r! as Map<String, Object?>)['error'], 'login');
      await api(
        'POST',
        'vpn',
        status: 201,
        body: {'config': 'PASSWORD', 'username': 'io', 'password': 'x'},
      );
      await api('POST', 'vpn', status: 400, body: {'config': 'boh'});
      final id = server.vpn.profiles.single.id;
      await api('PATCH', 'vpn/$id', status: 400, body: {'country': 'svizzera'});
      await api('PATCH', 'vpn/$id', body: {'country': 'CH', 'block': true});
      final p = server.vpn.profiles.single;
      expect((p.country, p.block), ('ch', true));
      await api('PATCH', 'vpn', status: 404, body: {'everything': 'altra'});
      await api('PUT', 'vpn/rules', status: 404, body: {'target': 'g:x/y'});
    });
  });

  test('synchronisation: every user has their own state', () async {
    final base = Uri.parse('http://127.0.0.1:${server.port}/');
    final all = ServerSync(base, server.tokens.player);
    SyncState fav(List<String> l) => SyncState(favorites: {'Preferiti': l});
    await all.update((_) => fav(['a']));
    // Two devices together: neither overwrites the other.
    await Future.wait([
      for (final id in ['b', 'c', 'd'])
        all.update((r) => fav([...?r.favorites['Preferiti'], id])),
    ]);
    final now = await all.update((r) => r);
    expect(now.favorites['Preferiti'], unorderedEquals(['a', 'b', 'c', 'd']));

    final anna = server.users.add('Anna');
    final hers = ServerSync(base, anna.token);
    expect((await hers.update((r) => r)).favorites, isEmpty);
    await hers.update((_) => fav(['z']));
    expect(File('${tmp.path}/sync/${anna.id}.json').existsSync(), isTrue);
    await api('DELETE', 'users/${anna.id}');
    expect(File('${tmp.path}/sync/${anna.id}.json').existsSync(), isFalse);
    await expectLater(
      hers.update((r) => r),
      throwsA(
        isA<ServerLinkException>().having((e) => e.unauthorized, 'no', isTrue),
      ),
    );
  });

  test(
    'recording: the token given to the TV is enough, visible only',
    () async {
      await addList();
      final uno = Uri.parse(await streamOf('Uno')).pathSegments.last;
      final due = Uri.parse(await streamOf('Due')).pathSegments.last;
      final anna = server.users.add('Anna');
      server.users.save(anna.copyWith(hiddenGroups: {'Italia'}));

      Future<Map<String, Object?>> pair(String? user) async {
        final asked = jsonDecode(await text(await send('POST', '/tv/pair')));
        final code = (asked as Map)['code'];
        await api('POST', 'tv', body: {'code': code, 'user': user});
        final got = await send('GET', '/tv/pair/${asked['key']}');
        return jsonDecode(await text(got)) as Map<String, Object?>;
      }

      Future<int> record(String? token, String channel, {String? path}) async {
        final stop = DateTime.now().add(const Duration(hours: 3));
        final r = await send(
          'POST',
          path ?? '/v1/recordings',
          token: token,
          body: {
            'channel': channel,
            'start': stop.subtract(const Duration(hours: 1)).toIso8601String(),
            'stop': stop.toIso8601String(),
          },
        );
        await r.drain<void>();
        return r.statusCode;
      }

      final tv = await pair(null), hers = await pair(anna.id);
      final all = tv['control']! as String, own = hers['control']! as String;
      expect(tv['token'], server.tokens.player);
      expect(all, isNot(own));
      // The token in the addresses is only for watching; the recording one is
      // not valid in addresses, and does not administer.
      expect(await record(server.tokens.player, uno), 401);
      expect(await record(null, uno, path: '/v1/recordings?token=$all'), 401);
      expect((await send('GET', '/v1/status', token: all)).statusCode, 401);
      expect(await record(all, uno), 201);
      // Anna only records the channels she sees, and does not see the others.
      expect(await record(own, uno), 400);
      expect(await record(own, due), 201);
      Future<List<Object?>> list(String token, String path) async =>
          jsonDecode(await text(await send('GET', '/v1/$path', token: token)))
              as List;
      expect(await list(all, 'recordings'), hasLength(2));
      expect(await list(own, 'recordings'), hasLength(1));
      final other = server.recorder.all.firstWhere((r) => r.channelId == uno);
      final denied = await send(
        'DELETE',
        '/v1/recordings/${other.id}',
        token: own,
      );
      expect(denied.statusCode, 404);
      // Rules: Anna only on a channel of hers.
      Future<int> rule(String token, String? channel) async {
        final r = await send(
          'POST',
          '/v1/rules',
          token: token,
          body: {'text': 'Qualcosa', 'channelId': ?channel},
        );
        await r.drain<void>();
        return r.statusCode;
      }

      expect(await rule(own, null), 400);
      expect(await rule(own, uno), 400);
      expect(await rule(own, due), 201);
      expect(await rule(all, null), 201);
      expect(await list(own, 'rules'), hasLength(1));
      // Guide and search are enough for whoever watches, for their channels.
      expect(await list(server.tokens.player, 'search?q=tizio'), isNotEmpty);
      expect(await list(anna.token, 'search?q=tizio'), isEmpty);
      final hidden = await send(
        'GET',
        '/v1/channels/$uno/guide',
        token: anna.token,
      );
      expect(hidden.statusCode, 404);
      // Permission removed: immediately.
      await api('PATCH', 'users/${anna.id}', body: {'record': false});
      expect(await record(own, due), 401);
      await api('POST', 'control', body: {'token': anna.token}, status: 403);
      expect(
        await api('POST', 'control', body: {'token': server.tokens.player}),
        {'control': all},
      );
    },
  );

  test('catch-up from the playlist of the server', () async {
    up.playlist =
        '#EXTM3U\n#EXTINF:-1 catchup="default" catchup-days="2" '
        'catchup-source="${up.base}/archivio/a?da={utc}&a={utcend}",Uno\n'
        '${up.base}/live/a|User-Agent=Mio Lettore\n';
    await addList();
    final m3u = await text(
      await send('GET', '/playlist.m3u?token=${server.tokens.player}'),
    );
    // The real source is not visible, and the app understands this form.
    expect(m3u, isNot(contains('archivio')));
    final entry = M3uDocument.parseString(m3u).entries.single;
    final info = catchupOf(entry)!;
    expect(info.days, 2);
    final now = DateTime.now();
    final start = now.subtract(const Duration(hours: 5));
    String url(DateTime from) => catchupUrl(
      entry,
      info,
      start: from,
      end: from.add(const Duration(hours: 1)),
      now: now,
    )!;
    final r = await client.getUrl(Uri.parse(url(start)));
    final res = await r.close();
    expect(await text(res), 'ARCHIVIO');
    final s = start.millisecondsSinceEpoch ~/ 1000;
    expect(up.replays, ['da=$s&a=${s + 3600}']);
    expect(up.agents['/archivio/a'], 'Mio Lettore');
    final old = await client.getUrl(
      Uri.parse(url(now.subtract(const Duration(days: 4)))),
    );
    expect((await old.close()).statusCode, 404);
  });

  test(
    'films and series: catalogue, watching, users, shared history',
    () async {
      await api(
        'POST',
        'sources',
        status: 201,
        body: {
          'name': 'Xtream',
          'id': 'x',
          'location': '${up.base}/player_api.php?username=u&password=segreta',
        },
      );
      final player = server.tokens.player;
      Future<Object?> get(
        String path, {
        String? token,
        int status = 200,
      }) async {
        final r = await send('GET', path, token: token ?? player);
        final t = await text(r);
        expect(r.statusCode, status, reason: t);
        expect(t, isNot(contains('segreta')));
        return jsonDecode(t);
      }

      for (var i = 0; i < 100; i++) {
        final page = await get('/tv/films/movie') as Map;
        if (page['total'] == 2) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final page = await get('/tv/films/movie?q=viaggio') as Map;
      expect(page['total'], 1);
      final film = (page['titles'] as List).single as Map;
      expect(film['name'], 'Il viaggio');
      final sheet = await get('/tv/films/movie/${film['id']}') as Map;
      expect(sheet['plot'], 'Si parte.');
      expect(
        await text(await send('GET', '/movie/tv/$player/${film['id']}.mkv')),
        'FILM',
      );
      final series =
          ((await get('/tv/films/series') as Map)['titles'] as List).single
              as Map;
      final seasons =
          (await get('/tv/films/series/${series['id']}') as Map)['seasons']
              as List;
      final episode =
          ((seasons.single as Map)['episodes'] as List).single as Map;
      expect(episode['title'], 'Pilota');
      expect(
        await text(
          await send('GET', '/series/tv/$player/${episode['id']}.mp4'),
        ),
        'FILM',
      );
      expect(
        ((await get('/tv/channels') as Map)['features'] as Map)['films'],
        isTrue,
      );

      // The same catalogue for whoever speaks Xtream Codes, the app included.
      final media = XtreamMedia(MemoryCredentialVault());
      addTearDown(media.close);
      final link = PlaylistSource(
        id: 's',
        name: 'Server',
        kind: SourceKind.url,
        location: 'http://127.0.0.1:${server.port}/playlist.m3u?token=$player',
      );
      await media.refresh(link);
      final t = media.catalog
          .titles(const CatalogQuery(sourceId: 's', kind: MediaKind.movie))
          .first;
      expect((t.id, t.name, t.category), (film['id'], 'Il viaggio', 'Azione'));
      expect((await media.details(link, MediaKind.movie, t.id)).format, 'mkv');
      final s = media.catalog
          .titles(const CatalogQuery(sourceId: 's', kind: MediaKind.series))
          .single;
      final d = await media.details(link, MediaKind.series, s.id);
      expect(d.seasons.single.episodes.single.id, episode['id']);
      expect(
        Uri.parse(
          await media.streamUrl(
            link,
            MediaKind.series,
            episode['id'] as int,
            'mp4',
          ),
        ).pathSegments.last,
        '${episode['id']}.mp4',
      );

      // Anna hides a category: it is not there, neither in the list nor by
      // number.
      expect(
        await api('GET', 'groups'),
        containsAll(['Film', 'Film | Adulti', 'Serie | Drammi']),
      );
      final anna = server.users.add('Anna');
      await api(
        'PATCH',
        'users/${anna.id}',
        body: {
          'hiddenGroups': ['Film | Adulti'],
        },
      );
      final all = (await get('/tv/films/movie') as Map)['titles'] as List;
      final adult = (all.last as Map)['id'];
      expect(
        (await get('/tv/films/movie', token: anna.token) as Map)['total'],
        1,
      );
      await get('/tv/films/movie/$adult', token: anna.token, status: 404);
      final direct = await send('GET', '/movie/tv/${anna.token}/$adult.mp4');
      expect(direct.statusCode, 404);
      await api('PATCH', 'users/${anna.id}', body: {'films': false});
      expect(
        (await get('/tv/films/series', token: anna.token) as Map)['total'],
        0,
      );

      // Watched: the most recent wins, each with their own.
      Future<Map<String, Object?>> seen(String at, int position) async {
        final r = await send(
          'POST',
          '/viewing',
          token: player,
          body: {
            'entries': [
              {
                'kind': 'movie',
                'id': film['id'],
                'title': 'Il viaggio',
                'position': position,
                'at': at,
                'indirizzo': 'http://altro',
              },
            ],
          },
        );
        return ((jsonDecode(await text(r)) as Map)['entries'] as List).single
            as Map<String, Object?>;
      }

      final first = await seen('2026-01-02T00:00:00Z', 600);
      expect(first['position'], 600);
      expect(first, isNot(contains('indirizzo')));
      expect((await seen('2026-01-01T00:00:00Z', 5))['position'], 600);
      expect((await seen('2026-01-03T00:00:00Z', 900))['position'], 900);
      expect(
        (await get('/viewing', token: anna.token) as Map)['entries'],
        isEmpty,
      );
    },
  );

  test('unified playlist and guide', () async {
    await addList();
    final m3u = await text(
      await send('GET', '/playlist.m3u', token: server.tokens.player),
    );
    expect(m3u, startsWith('#EXTM3U url-tvg="http://127.0.0.1:'));
    // The two variants are a single channel; the addresses go through here.
    expect('#EXTINF'.allMatches(m3u), hasLength(6));
    expect(m3u, isNot(contains(up.base)));
    expect(m3u, contains('group-title="Italia | News",Uno\n'));
    expect(m3u, contains('udp://@239.0.0.1:1234'));
    expect(m3u, isNot(contains('plugin://')));
    expect(m3u, isNot(contains(admin)));

    var xml = '';
    for (var i = 0; i < 50 && !xml.contains('<programme'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final r = await send('GET', '/epg.xml.gz?token=${server.tokens.player}');
      if (r.statusCode == 503) {
        await r.drain<void>();
        continue;
      }
      xml = await utf8.decodeStream(r.transform(gzip.decoder));
    }
    expect(xml, contains('<channel id="uno.it">'));
    expect(xml, contains('<title>Tizio &amp; Caio</title>'));
    final items = await const XmltvReader()
        .read(Stream.value(utf8.encode(xml)))
        .toList();
    expect(items.whereType<EpgProgramme>(), hasLength(1));

    final all = await api('GET', 'channels') as List;
    expect(((all.first as Map)['now'] as Map)['title'], 'Tizio & Caio');
  });

  test('linking from the app: either of the two tokens is enough', () async {
    await addList();
    final address = '127.0.0.1:${server.port}';
    final expected =
        'http://$address/playlist.m3u?token=${server.tokens.player}';
    for (final token in [admin, server.tokens.player]) {
      final link = await ServerLink.connect(address, token);
      expect(link.playlistUrl, expected);
    }
    // Playlist address copied from the server page.
    expect((await ServerLink.connect(expected, '')).playlistUrl, expected);
    Future<void> fails(String to, String token, String part) => expectLater(
      ServerLink.connect(to, token),
      throwsA(
        isA<ServerLinkException>().having(
          (e) => e.message,
          'message',
          contains(part),
        ),
      ),
    );
    await fails(address, 'token-sbagliato', 'token');
    await fails('127.0.0.1:${up.http.port}', admin, 'server Palinsestra');
  });

  test('WorldLiveTV: lists chosen without typing a link', () async {
    final found = await api('GET', 'worldlive') as Map;
    expect(found['lists'], [
      {
        'id': 'tv',
        'name': 'Canali di prova',
        'groups': [
          {'id': 'g1', 'name': 'Piazza'},
        ],
      },
    ]);
    // The component is starting or has no network: a readable reason, not a 500.
    resolver.away = true;
    final away = await api('GET', 'worldlive', status: 502) as Map;
    expect((away['error'], away['message']), ('worldlive', 'component away'));
    resolver.away = false;
    await api('POST', 'worldlive', status: 400, body: {'picks': {}});
    final added = await api(
      'POST',
      'worldlive',
      status: 201,
      body: {
        'picks': {
          'tv': ['g1'],
          'radio': [],
        },
      },
    ) as Map;
    expect(added['name'], 'WorldLiveTV');
    expect(resolver.asked, {
      'tv': {'g1'},
      'radio': <String>{},
    });
    final all = await api('GET', 'channels') as List;
    expect(all, isNotEmpty);

    // The choices are reopened and changed on the same playlist.
    final id = added['id'] as String;
    expect(((await api('GET', 'worldlive')) as Map)['chosen'], {
      id: {
        'tv': ['g1'],
        'radio': <String>[],
      },
    });
    final again = await api(
      'POST',
      'worldlive',
      status: 201,
      body: {
        'id': id,
        'picks': {'tv': []},
      },
    ) as Map;
    expect(again['id'], id);
    expect(resolver.asked, {'tv': <String>{}});
    expect((await api('GET', 'sources') as List).length, 1);
    expect(((await api('GET', 'worldlive')) as Map)['chosen'], {
      id: {'tv': <String>[]},
    });
    await api(
      'POST',
      'worldlive',
      status: 404,
      body: {
        'id': 'altra',
        'picks': {'tv': []},
      },
    );
    // Version and updates of the add-on, only for the administrators.
    final addon = await api('GET', 'worldlive/addon') as Map;
    expect(
      (addon['installed'], addon['previous']),
      ('1.0, hotfix 8', '1.0, hotfix 7'),
    );
    final failed = await api('POST', 'worldlive/addon/update', status: 502);
    expect('$failed', contains('Non si è scaricato'));
    final back = await api('POST', 'worldlive/addon/rollback') as Map;
    expect(back['skipped'], '1.0, hotfix 8');
  });

  test('linking from the app with the code, without a token', () async {
    await addList();
    final address = '127.0.0.1:${server.port}';
    final anna = server.users.add('Anna');
    final pairing = await ServerPairing.begin(address);
    expect(pairing.code, matches(r'^\d{6}$'));
    expect(await pairing.collect(), isNull);
    await api('POST', 'tv', body: {'code': pairing.code, 'user': anna.id});
    final link = (await pairing.collect())!;
    expect(
      link.playlistUrl,
      'http://$address/playlist.m3u?token=${anna.token}',
    );
    // Once collected, the code is no longer valid.
    await expectLater(
      pairing.collect(),
      throwsA(
        isA<ServerLinkException>().having(
          (e) => e.message,
          'message',
          contains('scaduto'),
        ),
      ),
    );
    await expectLater(
      ServerPairing.begin('127.0.0.1:${up.http.port}'),
      throwsA(isA<ServerLinkException>()),
    );
  });

  test('recordings controlled from the app', () async {
    await addList();
    final path = await streamOf('Uno');
    final target = ServerAdmin.parseStream(
      'http://127.0.0.1:${server.port}$path',
    )!;
    expect('${target.base}', 'http://127.0.0.1:${server.port}/');
    final app = ServerAdmin(target.base, admin);
    expect(await app.recordings(), isEmpty);
    final start = DateTime.now().add(const Duration(hours: 1));
    final planned = (await app.record(
      channelId: target.channelId,
      title: 'Prima\n${'lungo ' * 60}',
      start: start,
      stop: start.add(const Duration(hours: 1)),
    )).single;
    expect(planned.scheduled, isTrue);
    expect(planned.title, startsWith('Prima lungo'));
    expect(planned.start.isAtSameMomentAs(start), isTrue);
    expect(await app.cancel(planned.id), isEmpty);

    // Begun: "cancel" stops it but the file stays.
    await app.record(
      channelId: target.channelId,
      stop: DateTime.now().add(const Duration(hours: 1)),
    );
    await until(() => server.recorder.all.single.file != null);
    final r = (await app.recordings()).single;
    expect(r.recording, isTrue);
    expect((await app.cancel(r.id)).single.state, 'done');
    expect(
      File('${tmp.path}/rec/${server.recorder.all.single.file}').existsSync(),
      isTrue,
    );

    Future<void> fails(ServerAdmin a, String part, {bool token = false}) =>
        expectLater(
          a.record(
            channelId: 'f' * 20,
            stop: DateTime.now().add(const Duration(hours: 1)),
          ),
          throwsA(
            isA<ServerLinkException>()
                .having((e) => e.message, 'message', contains(part))
                .having((e) => e.unauthorized, 'unauthorized', token),
          ),
        );
    await fails(app, 'aggiorna la playlist');
    // With the watching token there is no recording.
    await fails(
      ServerAdmin(target.base, server.tokens.player),
      'amministrazione',
      token: true,
    );
    free = 0;
    await expectLater(
      app.record(
        channelId: target.channelId,
        stop: DateTime.now().add(const Duration(hours: 1)),
      ),
      throwsA(
        isA<ServerLinkException>().having(
          (e) => e.message,
          'message',
          Recorder.lowSpace,
        ),
      ),
    );
  });

  test('the guides of the playlists update by themselves', () async {
    await addList();
    await until(() => up.hits['/epg.xml'] == 1);
    final feeds = await _feeds(server.backend);
    expect(feeds.single.refreshInterval, const Duration(hours: 12));
  });

  test(
    'live: a single connection for several clients, closed at the end',
    () async {
      await addList();
      final path = await streamOf('Uno');
      final a = StreamIterator(await send('GET', path));
      await a.moveNext();
      final b = StreamIterator(await send('GET', path));
      await b.moveNext();
      expect(up.open['/live/a'], 1);
      expect(up.hits['/live/a'], 1);
      expect(up.agents['/live/a'], 'Speciale');
      final status = await api('GET', 'status') as Map;
      expect(((status['streams'] as List).single as Map)['clients'], 2);
      await a.cancel();
      await until(() => server.hub.active.single.clients == 1);
      expect(up.open['/live/a'], 1);
      await b.cancel();
      await until(() => server.hub.active.isEmpty && up.open['/live/a'] == 0);
    },
  );

  test('two clients together: still a single connection', () async {
    await addList();
    final path = await streamOf('Uno');
    final both = await Future.wait([send('GET', path), send('GET', path)]);
    final its = [for (final r in both) StreamIterator(r)];
    for (final it in its) {
      expect(await it.moveNext(), isTrue);
    }
    expect(up.hits['/live/a'], 1);
    for (final it in its) {
      await it.cancel();
    }
  });

  test('safe failover without closing the client', () async {
    await addList();
    final r = await send('GET', await streamOf('Uno'));
    final seen = <int>{};
    final sub = r.listen((c) => seen.addAll(c));
    await until(() => seen.contains('a'.codeUnitAt(0)));
    up.down.add('/live/a');
    up.cut('/live/a');
    await until(() => seen.contains('b'.codeUnitAt(0)));
    expect(server.hub.active.single.clients, 1);
    await sub.cancel();
  });

  test(
    'all variants down: it closes after a while, never other channels',
    () async {
      await addList();
      final r = await send('GET', await streamOf('Uno'));
      final seen = <int>{};
      final done = r.forEach(seen.addAll);
      await until(() => seen.isNotEmpty);
      up.down.addAll(['/live/a', '/live/b']);
      up.cut('/live/a');
      await done.timeout(const Duration(seconds: 10));
      expect(seen, {'a'.codeUnitAt(0)});
      expect(server.hub.active, isEmpty);

      final again = await send('GET', await streamOf('Uno'));
      expect(again.statusCode, 502);
      expect(await text(again), isNot(contains('127.0.0.1')));
    },
  );

  test(
    'HLS: everything goes through the server, segments fetched once',
    () async {
      await addList();
      final path = await streamOf('Due');
      final base = Uri.parse(path);
      String next(String playlist) =>
          playlist.split('\n').firstWhere((l) => l.isNotEmpty && l[0] != '#');

      final master = await text(await send('GET', path));
      expect(master, isNot(contains('segreto')));
      final mediaUri = base.resolve(next(master));
      // Chrome's own player asks for the playlists with a range too.
      final ranged = await send(
        'GET',
        '$mediaUri',
        headers: {'range': 'bytes=0-'},
      );
      expect(ranged.statusCode, 200);
      final media = await text(await send('GET', '$mediaUri'));
      expect(await text(ranged), media);
      expect(media, isNot(contains('segreto')));
      final seg = '${mediaUri.resolve(next(media))}';
      final parts = await Future.wait([
        for (var i = 0; i < 3; i++) send('GET', seg).then(text),
      ]);
      expect(parts, everyElement('SEGM'));
      expect(up.hits['/hls/seg.ts'], 1);
      expect((await send('GET', seg.split('?').first)).statusCode, 401);
      final unknown = '${base.path}/${'0' * 64}?${base.query}';
      expect((await send('GET', unknown)).statusCode, 404);
    },
  );

  test('protected channels: pieces and licence pass, nothing is recorded', () async {
    const k = '#KODIPROP:inputstream.adaptive.';
    up.playlist =
        '#EXTM3U\n#EXTINF:-1,Chiuso\n${k}license_type=com.widevine.alpha\n'
        '${k}license_key=${up.base}/lic?k=segreto|X-T=7|{"c":"b{SSM}"}|JBlicense\n'
        '${up.base}/dash/drm.mpd\n'
        '#EXTINF:-1,Chiavi\n${k}license_type=clearkey\n'
        '${k}license_key=${'0' * 32}:${'1' * 32}\n${up.base}/dash/wv.mpd\n'
        '#EXTINF:-1,Mela\n${k}license_type=com.apple.fps\n'
        '${k}license_key=x\n${up.base}/dash/drm.mpd\n';
    await addList();
    final guest = server.tokens.player;
    Future<List<Map<String, Object?>>> channels(String query) async {
      final r = await send('GET', '/tv/channels$query', token: guest);
      final all = (jsonDecode(await text(r)) as Map)['channels'] as List;
      return all.cast();
    }

    // Only whoever has the DRM module is shown them.
    expect(await channels(''), isEmpty);
    final ids = {for (final c in await channels('?drm=1')) c['name']: c['id']};
    expect(ids.keys, containsAll(['Chiuso', 'Chiavi', 'Mela']));

    final r = await send('GET', '/tv/protected/${ids['Chiuso']}', token: guest);
    final body = await text(r);
    expect(body, isNot(anyOf(contains('segreto'), contains('/lic?'))));
    final open = jsonDecode(body) as Map<String, Object?>;
    expect(open['kind'], 'dash');
    expect((open['drm']! as Map)['servers'], ['com.widevine.alpha']);
    String piece(String url) =>
        '/${open['fetch']}&t=manifest&u=${Uri.encodeQueryComponent(url)}';
    final manifest = await send('GET', piece('${open['url']}'));
    expect(
      manifest.headers.value('content-security-policy'),
      contains('sandbox'),
    );
    expect(await text(manifest), contains('<MPD'));
    final elsewhere = Uri.parse(up.base).replace(host: 'localhost');
    // Not a way into the devices at home.
    expect((await send('GET', piece('$elsewhere/page'))).statusCode, 502);
    expect(
      (await send('GET', piece(up.base).replaceAll(guest, admin))).statusCode,
      404,
    );

    final license = await send(
      'POST',
      '/${open['license']}',
      body: {
        'system': 'com.widevine.alpha',
        'url': 'https://licenza.invalid/',
        'challenge': base64.encode([1, 2, 255]),
        'headers': <String, String>{},
      },
    );
    expect(await text(license), 'OK');
    expect(up.licence, ('7', '{"c":"AQL/"}'));

    // Keys the broadcaster did not publish.
    final keys = jsonDecode(
      await text(
        await send('GET', '/tv/protected/${ids['Chiavi']}', token: guest),
      ),
    ) as Map<String, Object?>;
    final no = await send(
      'GET',
      '/${keys['fetch']}&t=manifest&u=${Uri.encodeQueryComponent('${keys['url']}')}',
    );
    expect(no.statusCode, 403);
    expect(await text(no), contains('refused'));
    final apple = await send(
      'GET',
      '/tv/protected/${ids['Mela']}',
      token: guest,
    );
    expect(jsonDecode(await text(apple)), containsPair('protected', true));
  });

  test('DASH: everything goes through the server, also for the browser', () async {
    up.playlist =
        '#EXTM3U\n#EXTINF:-1,Dash\n${up.base}/dash/a.mpd\n'
        '#EXTINF:-1,Chiuso\n${up.base}/dash/drm.mpd\n';
    await addList();
    final path = await streamOf('Dash');
    final first = await send('GET', path);
    expect(first.headers.value('content-type'), 'application/dash+xml');
    final manifest = await text(first);
    expect(manifest, isNot(anyOf(contains('segreto'), contains('Location'))));
    final media = RegExp('media="([^"]+)"').firstMatch(manifest)![1]!;
    String seg(String n) =>
        '${Uri.parse(path).resolve(media.replaceAll('&amp;', '&').replaceAll(r'$Number$', n))}';
    expect(await text(await send('GET', seg('7'))), '7');
    expect(await text(await send('GET', seg('8'))), '8');
    expect(await text(await send('GET', seg('7'))), '7');
    expect(up.hits['/dash/7.m4s'], 1);
    expect((await send('GET', seg('..%2Fx'))).statusCode, 404);
    expect((await send('GET', seg('7').split('?').first)).statusCode, 401);

    // Asked again: from the address the source gave, without starting over.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(await text(await send('GET', path)), contains(media));
    expect((up.hits['/dash/a.mpd'], up.hits['/dash/b.mpd']), (1, 1));

    final closed = await send('GET', await streamOf('Chiuso'));
    expect(closed.statusCode, 502);
    expect(jsonDecode(await text(closed)), containsPair('protected', true));

    final r = await send('GET', '/tv/channels?all=1', token: admin);
    final list = (jsonDecode(await text(r)) as Map)['channels'] as List;
    final dash = list.cast<Map<String, Object?>>().firstWhere(
      (c) => c['name'] == 'Dash',
    );
    expect((dash['blocked'], dash['kind'] ?? 'dash'), (null, 'dash'));
  });

  test('film: Range relayed, no sharing', () async {
    await addList();
    final path = await streamOf('Tre');
    final whole = await send('GET', path);
    expect(whole.contentLength, 10);
    expect(await text(whole), '0123456789');
    final r = await send('GET', path, headers: {'range': 'bytes=6-'});
    expect(r.statusCode, 206);
    expect(r.headers.value('content-range'), 'bytes 6-9/10');
    expect(await text(r), '6789');
  });

  test('WorldLiveTV through the resolver; web pages refused', () async {
    await addList();
    final it = StreamIterator(await send('GET', await streamOf('Cinque')));
    expect(await it.moveNext(), isTrue);
    expect(up.agents['/live/p'], 'da-sidecar');
    await it.cancel();
    expect((await send('GET', await streamOf('Sei'))).statusCode, 502);
  });

  test('"All" of every playlist: by number or LCN, one channel once', () async {
    up.playlist =
        '#EXTM3U\n'
        '#EXTINF:-1 tvg-chno="9" group-title="Tutti",Solo web\nhttp://a/1\n'
        '#EXTINF:-1 tvg-id="C5" group-title="Tutti",Canale 5\nhttp://a/2\n'
        '#EXTINF:-1,Rete\nudp://@239.0.0.1:1\n'
        '#EXTINF:-1 tvg-id="R1" group-title="Rai",Rai 1\nhttp://a/3\n'
        '#EXTINF:-1 tvg-id="R1" group-title="HD",Rai 1 HD\nhttp://a/4\n';
    await addList();
    Future<(Object?, List<String>, Map<String, Object?>)> everything() async {
      final r = await send('GET', '/tv/channels', token: server.tokens.player);
      final d = jsonDecode(await text(r)) as Map<String, Object?>;
      final all = (d['channels']! as List).cast<Map<String, Object?>>();
      final p = (d['playlists']! as List).single as Map<String, Object?>;
      expect(p['id'], 'p');
      final rows = p['channels']! as List;
      return (
        p['order'],
        [
          for (final x in rows)
            '${all[x is int ? x : (x as Map)['at']! as int]['name']}',
        ],
        rows.whereType<Map<String, Object?>>().single,
      );
    }

    var (order, names, rai) = await everything();
    expect(order, 'number');
    expect(names, ['Solo web', 'Canale 5', 'Rai 1']);
    expect(
      [
        for (final v in rai['variants']! as List)
          ((v as Map)['name'], v['safe']),
      ],
      [('Rai 1', true), ('Rai 1 HD', true)],
    );
    await server.lists.view.sort('p', 'lcn:it');
    (order, names, rai) = await everything();
    expect(order, 'lcn');
    expect(names, ['Rai 1', 'Canale 5', 'Solo web']);
  });

  test('guide with ids and logos spelled its own way', () async {
    up.playlist =
        '#EXTM3U url-tvg="${up.base}/epg.xml"\n'
        '#EXTINF:-1 tvg-id="due2" tvg-logo="",Due 2\n${up.base}/a.ts\n'
        '#EXTINF:-1 tvg-id="due2+1",Due 2 +1\n${up.base}/b.ts\n';
    up.moreGuide =
        '<channel id="Due 2"><icon src="http://l/due.png"/></channel>'
        '<programme start="${xmltvTime(DateTime.now())}" channel="Due 2">'
        '<title>Prova</title></programme>';
    await addList();
    final token = server.tokens.player;
    Future<Map<String, Object?>> read(String path) async =>
        jsonDecode(await text(await send('GET', path, token: token)))
            as Map<String, Object?>;
    var channels = <Map<String, Object?>>[];
    for (var i = 0; i < 50 && channels.firstOrNull?['logo'] == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      channels = ((await read('/tv/channels'))['channels']! as List).cast();
    }
    expect(
      [for (final c in channels) c['logo']],
      ['http://l/due.png', null],
      reason: '+1 is another channel',
    );
    final guide = await read(
      '/tv/guide?ids=${channels.map((c) => c['id']).join(',')}',
    );
    expect([for (final list in guide.values) (list! as List).length], [1, 0]);
    final m3u = await text(await send('GET', '/playlist.m3u', token: token));
    expect(m3u, contains('tvg-id="due2" tvg-logo="http://l/due.png"'));
  });

  test('YouTube and Twitch: the TV opens them, the server stays out', () async {
    up.playlist =
        '#EXTM3U\n#EXTINF:-1,Tubo\nhttps://youtu.be/M7lc1UVf-VE\n'
        '#EXTINF:-1,Cinque\nplugin://plugin.video.wltvhelper/?play/x/y\n'
        '#EXTINF:-1,Rete\nudp://@239.0.0.1:1\n';
    await addList();
    final token = server.tokens.player;
    final r = await send('GET', '/tv/channels', token: token);
    final all = jsonDecode(await text(r)) as Map<String, Object?>;
    final list = (all['channels']! as List).cast<Map<String, Object?>>();
    expect([for (final c in list) c['name']], ['Tubo', 'Cinque']);
    expect(all['skipped'], 1);
    const tube = {
      'service': 'YouTube',
      'url': 'https://www.youtube.com/watch?v=M7lc1UVf-VE',
      'video': 'M7lc1UVf-VE',
      'embed': {'kind': 'video', 'id': 'M7lc1UVf-VE'},
    };
    expect(list.first['official'], tube);
    expect(list.last, isNot(contains('official')));
    // Apps keep the original link, which they know how to open.
    final m3u = await text(await send('GET', '/playlist.m3u?token=$token'));
    expect(m3u, contains('\nhttps://youtu.be/M7lc1UVf-VE\n'));
    // For WorldLiveTV you only find out by opening it.
    resolver.url = 'plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE';
    final opened = await send('GET', await streamOf('Cinque'));
    expect(opened.statusCode, 502);
    expect((jsonDecode(await text(opened)) as Map)['official'], tube);
  });

  test('YouTube: the open stream of the same channel comes first', () async {
    up.playlist =
        '#EXTM3U\n'
        '#EXTINF:-1 tvg-id="f.fr" group-title="A",France 24\n'
        'https://www.youtube.com/c/FRANCE24/live\n'
        '#EXTINF:-1 tvg-id="f.en" group-title="A",France 24\n'
        'https://www.youtube.com/c/france24english/live\n'
        '#EXTINF:-1 tvg-id="f.fr" group-title="B",France 24\n'
        '${up.base}/live.ts\n';
    await addList();
    final token = server.tokens.player;
    final r = await send('GET', '/tv/channels', token: token);
    final all = jsonDecode(await text(r)) as Map<String, Object?>;
    final list = (all['channels']! as List).cast<Map<String, Object?>>();
    // The English one is another channel.
    expect([for (final c in list) c['twin']], [list.last['id'], null, null]);
    expect((list.first['official']! as Map)['name'], 'FRANCE24');
    final whole = ((all['playlists']! as List).single as Map)['channels'];
    final joined = (whole as List).whereType<Map<String, Object?>>().single;
    expect(
      [for (final v in joined['variants']! as List) (v as Map)['official']],
      [isNull, isNotNull],
    );
    final page = await send('GET', '/tv');
    expect(
      page.headers.value('content-security-policy'),
      contains('frame-src https://www.youtube.com https://player.twitch.tv'),
    );
    await text(page);
  });

  test('sources: an Xtream Codes login instead of an address', () async {
    final login = {'server': up.base, 'username': 'u'};
    await api('POST', 'sources', status: 400, body: login);
    final added = await api(
      'POST',
      'sources',
      status: 201,
      body: {...login, 'id': 'x', 'password': 'segreta'},
    ) as Map;
    expect(added['name'], '127.0.0.1');
    expect(jsonEncode(added), isNot(contains('segreta')));
    expect(
      File('${tmp.path}/secrets.json').readAsStringSync(),
      contains('segreta'),
    );
  });

  test('sources: credentials apart, editing and deletion', () async {
    final added = await api(
      'POST',
      'sources',
      status: 201,
      body: {
        'name': 'Con password',
        'id': 'x',
        'location': '${up.base}/list.m3u?username=u&password=segreta',
      },
    ) as Map;
    expect(added['error'], isNull);
    expect(jsonEncode(added), isNot(contains('segreta')));
    expect(
      File('${tmp.path}/secrets.json').readAsStringSync(),
      contains('segreta'),
    );
    final edited =
        await api('PATCH', 'sources/x', body: {'enabled': false}) as Map;
    expect(edited['enabled'], false);
    expect(await api('GET', 'channels'), isEmpty);
    await api('DELETE', 'sources/x');
    await api('DELETE', 'sources/x', status: 404);
    expect(
      File('${tmp.path}/secrets.json').readAsStringSync(),
      isNot(contains('segreta')),
    );
  });

  test('general settings: immediate, saved and checked', () async {
    final before = await api('GET', 'settings') as Map;
    expect(before['minFreeGb'], 5);
    expect(before['recordingsDir'], '${tmp.path}/rec');
    final after = await api(
      'PATCH',
      'settings',
      body: {
        'recordingsDir': '${tmp.path}/altra',
        'minFreeGb': 20,
        'marginBefore': 3,
        'marginAfter': null,
        'backupHours': 6,
        'backupKeep': 3,
      },
    ) as Map;
    expect(after['backupKeep'], 3);
    expect(server.recorder.minFree, 20 * 1000000000);
    expect(server.recorder.before, const Duration(minutes: 3));
    expect(server.recorder.after, const Duration(minutes: 10));
    expect(server.backup.every, const Duration(hours: 6));
    for (final bad in [
      {'minFreeGb': 0},
      {'marginBefore': -1},
      {'marginAfter': 181},
      {'minFreeGb': 'dieci'},
      {'recordingsDir': 'relativa'},
      {'recordingsDir': '/proc/no'},
      {'boh': 1},
    ]) {
      await api(
        'PATCH',
        'settings',
        status: 400,
        body: {'backupKeep': 9, ...bad},
      );
    }
    expect((await api('GET', 'settings') as Map)['backupKeep'], 3);
    // They stay after a restart; null goes back to the starting value.
    ServerSettings load() => ServerSettings.load(
      server.config,
      File('${tmp.path}/settings.json'),
      (_) {},
    );
    expect(load().minFreeGb, 20);
    await api('PATCH', 'settings', body: {'minFreeGb': null});
    expect(load().minFreeGb, 5);
    expect(load().recordingsDir, '${tmp.path}/altra');
  });

  test('alerts: recordings, space and playlists, each to whom it concerns', () async {
    await addList();
    expect(await api('GET', 'alerts'), isEmpty);
    final id = Uri.parse(await streamOf('Uno')).pathSegments.last;
    const paths = ['/live/a', '/live/b', '/hls/master.m3u8', '/film.mp4'];
    up.down.addAll(paths);
    final now = DateTime.now();
    await server.recorder.add(
      channelId: id,
      channel: 'Uno',
      title: 'Persa',
      start: now,
      stop: now.add(const Duration(seconds: 1)),
    );
    await until(
      () => server.recorder.all.single.state == RecordingState.failed,
    );
    List<String> kinds(Object? all) => [
      for (final a in all! as List) (a as Map)['kind'] as String,
    ];
    final failed = (await api('GET', 'alerts') as List).first as Map;
    expect(failed['title'], contains('Persa'));

    // Three different channels in a row that do not open: the playlist is off.
    for (final name in ['Uno', 'Due', 'Tre']) {
      await send('GET', await streamOf(name)).then((r) => r.drain<void>());
    }
    expect(kinds(await api('GET', 'alerts')), ['recording', 'source']);

    // Who only records does not manage the playlists.
    final made = await api(
      'POST',
      'users',
      status: 201,
      body: {'name': 'Salotto', 'record': true},
    );
    final token = Uri.parse(
      ((made as List).single as Map)['playlistUrl'] as String,
    ).queryParameters['token']!;
    final hers = await send(
      'GET',
      '/v1/alerts',
      token: server.tokens.controlOf(token),
    );
    expect(kinds(jsonDecode(await utf8.decodeStream(hers))), ['recording']);
    final seen = await api(
      'POST',
      'alerts/seen',
      body: {
        'ids': [failed['id']],
      },
    );
    expect(kinds(seen), ['source']);

    // One that opens is enough to say that it is back.
    up.down.removeAll(paths);
    final r = await send('GET', await streamOf('Due'));
    await r.drain<void>();
    expect(r.statusCode, 200);
    expect(await api('GET', 'alerts'), isEmpty);
    free = 1000;
    expect(kinds(await api('GET', 'alerts')), ['space']);
  });

  test('changed folder: the old recordings stay visible', () async {
    await addList();
    final id = Uri.parse(await streamOf('Uno')).pathSegments.last;
    Future<void> record(String title) async {
      final all = await api(
        'POST',
        'recordings',
        status: 201,
        body: {
          'channel': id,
          'title': title,
          'stop': DateTime.now()
              .add(const Duration(minutes: 1))
              .toUtc()
              .toIso8601String(),
        },
      ) as List;
      final r = server.recorder[(all.first as Map)['id'] as String]!;
      await until(() => server.recorder.sizeOf(r) > 0);
      await api('POST', 'recordings/${r.id}/stop');
    }

    await record('Prima');
    await api(
      'PATCH',
      'settings',
      body: {'recordingsDir': '${tmp.path}/altra'},
    );
    await record('Dopo');
    expect(Directory('${tmp.path}/rec').listSync(), hasLength(1));
    expect(Directory('${tmp.path}/altra').listSync(), hasLength(1));
    for (final r in server.recorder.all) {
      final path = '/recordings/${r.id}?token=${server.tokens.player}';
      expect((await send('HEAD', path)).statusCode, 200, reason: r.title);
    }
  });

  test('users: own addresses and only the chosen groups', () async {
    await addList();
    expect(
      await api('GET', 'groups'),
      containsAll(['Italia', 'Italia | News']),
    );
    final made = await api(
      'POST',
      'users',
      status: 201,
      body: {'name': 'Salotto'},
    ) as List;
    final user = made.single as Map;
    final id = user['id'];
    await api('POST', 'users', status: 409, body: {'name': 'SALOTTO'});
    await api('POST', 'users', status: 400, body: {'name': ' '});
    var token = Uri.parse(user['playlistUrl'] as String)
        .queryParameters['token']!;
    // For watching only.
    expect((await send('GET', '/v1/status', token: token)).statusCode, 401);

    final due = Uri.parse(await streamOf('Due')).pathSegments.last;
    final uno = Uri.parse(await streamOf('Uno')).pathSegments.last;
    final hls = await text(await send('GET', '/stream/$due?token=$token'));
    // Data saving: only the qualities within the limit are left.
    final light = await text(
      await send('GET', '/stream/$due?token=$token&max=480'),
    );
    expect(hls, contains('1920x1080'));
    expect(light, allOf(contains('640x360'), isNot(contains('1920x1080'))));
    expect(hls, contains('token=$token'));
    expect(hls, isNot(contains(server.tokens.player)));

    await api(
      'PATCH',
      'users/$id',
      body: {
        'hiddenGroups': ['Italia'],
        'recordings': false,
      },
    );
    final m3u = await text(await send('GET', '/playlist.m3u?token=$token'));
    expect(m3u, contains(',Due\n'));
    expect(m3u, isNot(contains(',Uno\n')));
    expect(m3u, isNot(contains(server.tokens.player)));
    expect((await send('GET', '/stream/$uno?token=$token')).statusCode, 404);
    // The others still see everything.
    expect(
      await text(
        await send('GET', '/playlist.m3u', token: server.tokens.player),
      ),
      contains(',Uno\n'),
    );
    // The app can also link with a user's address.
    final link = await ServerLink.connect('127.0.0.1:${server.port}', token);
    expect(link.playlistUrl, endsWith('token=$token'));

    // Read again from the file, which nobody else can read.
    final file = File('${tmp.path}/users.json');
    expect(file.statSync().mode & 0x3f, 0);
    expect(ServerUsers.load(file, (_) {}).byToken(token)?.name, 'Salotto');

    final old = token;
    final renewed =
        (await api('POST', 'users/$id/token') as List).single as Map;
    token = Uri.parse(renewed['playlistUrl'] as String)
        .queryParameters['token']!;
    expect((await send('GET', '/playlist.m3u?token=$old')).statusCode, 401);
    expect((await send('GET', '/playlist.m3u?token=$token')).statusCode, 200);
    await api('DELETE', 'users/$id');
    expect((await send('GET', '/playlist.m3u?token=$token')).statusCode, 401);
  });

  test('from the browser: page, who I am, channels and permissions', () async {
    await addList();
    for (final (path, file) in [
      ('/', 'index.html'),
      ('/admin', 'admin.html'),
    ]) {
      // library.js has the form of the automatic rules in front.
      expect(
        await text(await send('GET', path)),
        (file == 'library.js'
                ? File('../tv/ui/rules.js').readAsStringSync()
                : '') +
            File('web/$file').readAsStringSync(),
        reason: 'to be regenerated with tools/embed_tv.dart',
      );
    }
    expect(
      await text(await send('GET', '/web/library.js')),
      endsWith(File('web/library.js').readAsStringSync()),
      reason: 'to be regenerated with tools/embed_tv.dart',
    );
    // app.js has the checkboxes of the lists in front, like admin.js.
    expect(
      await text(await send('GET', '/web/app.js')),
      File('../tv/remote/several.js').readAsStringSync() +
          File('web/app.js').readAsStringSync(),
      reason: 'to be regenerated with tools/embed_tv.dart',
    );
    Future<(int, Map<String, Object?>)> ask(
      String path,
      String? token, [
      Object? body,
    ]) async {
      final r = await send(
        body == null ? 'GET' : 'POST',
        path,
        token: token,
        body: body,
      );
      return (r.statusCode, jsonDecode(await text(r)) as Map<String, Object?>);
    }

    expect((await ask('/web/me', null)).$1, 401);
    expect((await ask('/web/me', admin)).$2['admin'], isTrue);
    // The administrator watches with the players' token: their own does not
    // circulate.
    final mine = (await ask('/web/me', admin)).$2;
    expect(jsonEncode(mine), isNot(contains(admin)));
    final guest = server.users.add('Ospite');
    final me = (await ask('/web/me', guest.token)).$2;
    expect((me['name'], me['admin']), ('Ospite', false));

    // Channels beyond the browser's reach are visible, with the reason.
    Future<Map<String, Map<String, Object?>>> channels(String query) async {
      final (_, data) = await ask('/tv/channels$query', guest.token);
      return {
        for (final c
            in (data['channels']! as List).cast<Map<String, Object?>>())
          c['name']! as String: c,
      };
    }

    expect(await channels(''), isNot(contains('Quattro')));
    final all = await channels('?all=1');
    expect(all['Quattro']!['blocked'], 'protocol');
    expect(all['Uno']!['blocked'], isNull);

    // A WorldLiveTV channel is marked: doubtful until it is opened, then for
    // what it turned out to be. It stays in the list anyway.
    final plugin = all.values.where((c) => c['drm'] != null).toList();
    expect(plugin.map((c) => c['drm']), everyElement('maybe'));
    expect(plugin, isNotEmpty);
    ProtectionMemory.current.learn(
      'plugin://plugin.video.wltvhelper/?play/rai/Rai 1',
      protected: true,
    );
    final name = plugin.first['name'];
    expect((await channels('?all=1'))[name]!['drm'], 'yes');
    expect((await channels(''))[name]!['drm'], 'yes');
    expect(all['Uno']!['drm'], isNull);

    // Only what can be seen is converted, and only from here.
    final play = {'kind': 'channel', 'id': all['Uno']!['id']};
    expect((await ask('/web/play', null, play)).$1, 401);
    await api(
      'PATCH',
      'users/${guest.id}',
      body: {
        'hiddenGroups': ['Italia'],
      },
    );
    expect((await ask('/web/play', guest.token, play)).$1, 404);
    for (final bad in [
      {'kind': 'boh', 'id': 'x'},
      {...play, 'at': -1},
    ]) {
      expect((await ask('/web/play', server.tokens.player, bad)).$1, 400);
    }
    expect((await ask('/web/play/boh/index.m3u8', null)).$1, 404);
  });

  test('channel links: the original one only for those allowed', () async {
    await addList();
    final id = Uri.parse(await streamOf('Uno')).pathSegments.last;
    Future<Map<String, Object?>> link(String token, [String? of]) async {
      final r = await send('GET', '/tv/link?channel=${of ?? id}', token: token);
      expect(r.statusCode, 200);
      return jsonDecode(await text(r)) as Map<String, Object?>;
    }

    List<Object?> urls(Map<String, Object?> j) => [
      for (final v in j['versions']! as List) (v as Map)['url'],
    ];
    final admin = await link(server.tokens.admin);
    expect(admin['provider'], isTrue);
    expect(urls(admin), ['${up.base}/live/a', '${up.base}/live/b']);
    final first = (admin['versions']! as List).first as Map;
    expect(first['id'], id);
    expect(first['server'], contains('/stream/$id?token='));
    expect(first['server'], isNot(contains(server.tokens.admin)));
    expect(first['serverHidden'], endsWith('token=***'));

    // With the players' token, in the address too, never the original one.
    for (final j in [
      await link(server.tokens.player),
      await link(server.tokens.control),
    ]) {
      expect(j['provider'], isFalse);
      expect(jsonEncode(j), isNot(contains(up.base)));
      expect(urls(j), hasLength(2));
    }
    // The server does not relay udp: those who are not allowed are left with
    // nothing.
    final quattro = server.users.add('Prova');
    final all = await api('GET', 'channels') as List;
    final udp =
        all.cast<Map<String, Object?>>().firstWhere(
              (c) => c['name'] == 'Quattro',
            )['id']!
            as String;
    expect(urls(await link(quattro.token, udp)), isEmpty);
    expect(urls(await link(server.tokens.admin, udp)), hasLength(1));

    // Permission for a user: off, on, off.
    final u = quattro.id;
    expect((await link(quattro.token))['provider'], isFalse);
    await api('PATCH', 'users/$u', body: {'providerLinks': true});
    expect(urls(await link(quattro.token)).first, '${up.base}/live/a');
    expect(
      ServerUsers.load(
        File('${tmp.path}/users.json'),
        (_) {},
      )[u]!.providerLinks,
      isTrue,
    );
    // A hidden group stays hidden here too.
    await api(
      'PATCH',
      'users/$u',
      body: {
        'hiddenGroups': ['Italia'],
      },
    );
    final r = await send('GET', '/tv/link?channel=$id', token: quattro.token);
    await r.drain<void>();
    expect(r.statusCode, 404);
    await api(
      'PATCH',
      'users/$u',
      body: {'hiddenGroups': <String>[], 'providerLinks': false},
    );
    expect((await link(quattro.token))['provider'], isFalse);
    final none = await send('GET', '/tv/link?channel=$id');
    await none.drain<void>();
    expect(none.statusCode, 401);
  });

  test('files only from the playlists folder', () async {
    File('${tmp.path}/fuori.m3u').writeAsStringSync('#EXTM3U\n');
    File('${tmp.path}/playlists/casa.m3u')
        .writeAsStringSync('#EXTM3U\n#EXTINF:-1,Casa\nhttp://h/1\n');
    Link('${tmp.path}/playlists/furbo.m3u').createSync('${tmp.path}/fuori.m3u');
    for (final bad in [
      '../fuori.m3u',
      '${tmp.path}/fuori.m3u',
      'furbo.m3u',
      '/etc/passwd',
      'manca.m3u',
    ]) {
      await api('POST', 'sources', status: 400, body: {'location': bad});
    }
    final ok = await api(
      'POST',
      'sources',
      status: 201,
      body: {'location': 'casa.m3u'},
    ) as Map;
    expect(ok['entries'], 1);
  });

  test('guides added by hand', () async {
    await api(
      'POST',
      'guides',
      status: 201,
      body: {'name': 'mia', 'location': '${up.base}/epg.xml'},
    );
    await until(() => up.hits['/epg.xml'] == 1);
    await api(
      'POST',
      'guides',
      status: 409,
      body: {'name': 'mia', 'location': 'http://h/'},
    );
    expect(await api('DELETE', 'guides/mia'), isEmpty);
    // Several together; names that are not there do not matter.
    for (final name in ['uno', 'due', 'tre']) {
      await api(
        'POST',
        'guides',
        status: 201,
        body: {'name': name, 'location': '${up.base}/epg.xml?$name'},
      );
    }
    final left = await api(
      'POST',
      'guides/remove',
      body: {
        'names': ['uno', 'tre', 'mai vista'],
      },
    );
    expect([for (final g in left as List) (g as Map)['name']], ['due']);
    await api(
      'POST',
      'guides/remove',
      status: 400,
      body: {
        'names': ['uno'],
      },
    );
  });

  test(
    'recording: same connection as the viewer, then it can be watched',
    () async {
      await addList();
      final path = await streamOf('Uno');
      final id = Uri.parse(path).pathSegments.last;
      final viewer = StreamIterator(await send('GET', path));
      await viewer.moveNext();
      await api('POST', 'recordings', status: 400, body: {'channel': id});
      final stop = DateTime.now().add(const Duration(milliseconds: 1500));
      await api(
        'POST',
        'recordings',
        status: 201,
        body: {
          'channel': id,
          'title': 'Tizio: "prova"?',
          'stop': stop.toUtc().toIso8601String(),
        },
      );
      await until(() => server.recorder.all.single.file != null);
      expect(up.hits['/live/a'], 1);
      // The source drops: it continues on the other variant, in the same file.
      up.down.add('/live/a');
      up.cut('/live/a');
      await until(
        () => server.recorder.all.single.state == RecordingState.done,
      );
      await viewer.cancel();
      final r = server.recorder.all.single;
      expect(
        r.file,
        '${recordingBaseName(r.start, 'Uno', "Tizio 'prova'")}.ts',
      );
      final bytes = File('${tmp.path}/rec/${r.file}').readAsBytesSync();
      expect(bytes.toSet(), {'a'.codeUnitAt(0), 'b'.codeUnitAt(0)});
      expect(r.health.bytes, bytes.length);
      final shown = (await api('GET', 'recordings') as List).single as Map;
      expect(shown['quality'], isNotNull);
      expect(shown['paused'], isFalse);

      final m3u = await text(
        await send('GET', '/playlist.m3u', token: server.tokens.player),
      );
      expect(m3u, contains('group-title="Registrazioni"'));
      final url = '/recordings/${r.id}?token=${server.tokens.player}';
      final part = await send('GET', url, headers: {'range': 'bytes=0-9'});
      expect(part.statusCode, 206);
      expect(part.headers.value('content-range'), 'bytes 0-9/${bytes.length}');
      await part.drain<void>();
      await api('DELETE', 'recordings/${r.id}');
      expect(File('${tmp.path}/rec/${r.file}').existsSync(), isFalse);
    },
  );

  test('margins: two programmes in a row, two whole files', () async {
    await addList();
    final id = Uri.parse(await streamOf('Uno')).pathSegments.last;
    final recorder = server.recorder
      ..before = const Duration(seconds: 2)
      ..after = const Duration(seconds: 2);
    final t0 = DateTime.now();
    final change = t0.add(const Duration(seconds: 1));
    final end = change.add(const Duration(seconds: 1));
    final a = await recorder.add(
      channelId: id,
      channel: 'Uno',
      title: 'Prima',
      start: t0,
      stop: change,
    );
    final b = await recorder.add(
      channelId: id,
      channel: 'Uno',
      title: 'Seconda',
      start: change,
      stop: end,
    );
    expect(a.before, Duration.zero, reason: 'no recording in the past');
    expect(b.before, greaterThan(Duration.zero));
    expect(b.from.isBefore(change), isTrue);
    await until(() => a.file != null && b.file != null);
    // After the change they both still record.
    await until(() => DateTime.now().isAfter(change));
    expect(a.state, RecordingState.recording);
    expect(b.state, RecordingState.recording);
    expect(up.hits['/live/a'], 1, reason: 'a single connection');
    await until(() => b.state == RecordingState.done);
    expect(DateTime.now().isBefore(b.to), isFalse);
    expect(a.state, RecordingState.done);
    expect({a.file, b.file}, hasLength(2));
    for (final r in [a, b]) {
      expect(recorder.sizeOf(r), greaterThan(0));
      expect(r.error, isNull);
    }
    // The restart does not lose the margins.
    final again = Recording.fromJson(
      jsonDecode(jsonEncode(b.toJson())) as Map<String, Object?>,
    );
    expect(again.to.isAtSameMomentAs(b.to), isTrue);
  });

  test('name from the guide, and never two files with the same name', () async {
    await addList();
    final id = Uri.parse(await streamOf('Uno')).pathSegments.last;
    for (var i = 0; i < 100; i++) {
      final all = await api('GET', 'channels') as List;
      if ((all.first as Map)['now'] != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final stop = DateTime.now().add(const Duration(minutes: 1));
    final start = DateTime.now().toUtc().toIso8601String();
    final body = {
      'channel': id,
      'start': start,
      'stop': stop.toUtc().toIso8601String(),
    };
    await Future.wait([
      for (var i = 0; i < 2; i++)
        api('POST', 'recordings', status: 201, body: body),
    ]);
    await until(() => server.recorder.all.every((r) => r.file != null));
    expect(server.recorder.all.map((r) => r.file!.substring(23)).toSet(), {
      '-Uno-Tizio & Caio.ts',
      '-Uno-Tizio & Caio (2).ts',
    });
  });

  test('automatic rules: new episodes only once, repeats no', () async {
    String show(int h, String sub, {int minutes = 0}) {
      String t(int m) =>
          xmltvTime(DateTime.now().add(Duration(hours: h, minutes: m)));
      return '<programme start="${t(minutes)}" stop="${t(minutes + 30)}" '
          'channel="Uno.it"><title>Perché NO?</title>'
          '<sub-title>$sub</sub-title></programme>';
    }

    up.moreGuide = show(3, 'Prima') + show(5, 'Prima') + show(27, 'Seconda');
    await addList();
    Future<List<Object?>> search(String q) async =>
        await api('GET', 'search?q=${Uri.encodeQueryComponent(q)}') as List;
    for (var i = 0; i < 100 && (await search('perche no')).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(await search('perche no'), hasLength(3));
    expect(await search('SECONDA'), hasLength(1));

    await api('POST', 'rules', status: 400, body: {'text': ' '});
    final rule = {'text': 'perche', 'match': 'startsWith'};
    final found = await api('POST', 'rules/preview', body: rule) as List;
    expect(
      [for (final f in found) (f as Map)['title']],
      ['Perché NO? - Prima', 'Perché NO? - Seconda'],
    );
    final rules = await api('POST', 'rules', status: 201, body: rule) as List;
    final id = (rules.single as Map)['id'];
    expect((rules.single as Map)['planned'], 2);

    // Cancelled by hand: it does not come back.
    final all = server.recorder.all;
    expect(all.map((r) => r.rule).toSet(), {id});
    await api('DELETE', 'recordings/${all.last.id}');
    await server.auto.run();
    expect(server.recorder.all, hasLength(1));

    // The guide moves the episode: the recording moves too.
    final before = server.recorder.all.single.start;
    up.moreGuide = show(27, 'Seconda', minutes: 20);
    // The guides' round is hourly: here it is brought forward.
    await api('DELETE', 'sources/p');
    await addList();
    await until(
      () =>
          server.recorder.all.length == 1 &&
          server.recorder.all.single.start.difference(before).inMinutes >= 19,
    );

    // Off: nothing scheduled any more; on again: scheduled again.
    await api('PUT', 'rules/$id', body: {...rule, 'enabled': false});
    expect(server.recorder.all, isEmpty);
    await api('PUT', 'rules/$id', body: rule);
    expect(server.recorder.all, hasLength(1));
    // Read again from the file; with the rule removed, the scheduled ones go
    // too.
    expect(
      File('${tmp.path}/record-rules.json').readAsStringSync(),
      contains('"startsWith"'),
    );
    await api('DELETE', 'rules/$id');
    expect(server.recorder.all, isEmpty);
  });

  test('automatic rules: expressions, groups, folder, limit, connections, '
      'export', () async {
    String show(String channel, String title, int h, {String plot = ''}) {
      String t(int m) =>
          xmltvTime(DateTime.now().add(Duration(hours: h, minutes: m)));
      return '<programme start="${t(0)}" stop="${t(30)}" channel="$channel">'
          '<title>$title</title><desc>$plot</desc></programme>';
    }

    up.playlist =
        '#EXTM3U url-tvg="${up.base}/epg.xml"\n'
        '#EXTINF:-1 tvg-id="A.it" group-title="Italia",Alfa\n${up.base}/a.ts\n'
        '#EXTINF:-1 tvg-id="B.it" group-title="Sport",Beta\n${up.base}/b.ts\n';
    up.moreGuide =
        show('A.it', 'Tg 1', 3) +
        show('A.it', 'Tg 2', 5, plot: 'in replica') +
        show('A.it', 'Tg 3', 7) +
        show('A.it', 'Tgcom', 9) +
        show('B.it', 'Tg 9', 11) +
        show('B.it', 'Partita', 3);
    await addList();
    Future<List<String>> preview(Map<String, Object?> rule) async => [
      for (final f in await api('POST', 'rules/preview', body: rule) as List)
        (f as Map)['title'] as String,
    ];
    final tg = <String, Object?>{'text': r'^tg \d$', 'match': 'regex'};
    for (var i = 0; i < 100 && (await preview(tg)).length < 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(await preview(tg), ['Tg 1', 'Tg 2', 'Tg 3', 'Tg 9']);
    // Only a group, and no reruns by a filter.
    final rule = {
      ...tg,
      'label': 'Telegiornali',
      'groups': [
        ['Italia'],
      ],
      'exclude': [
        {'where': 'description', 'text': 'Replica'},
      ],
      'folder': 'Notizie/Tg: sera',
      'fileName': '{title} {date}',
      'after': 1,
      'limit': 1,
      'priority': 0,
    };
    expect(await preview(rule), ['Tg 1', 'Tg 3']);
    // An expression that cannot be read is refused with its reason.
    await api(
      'POST',
      'rules',
      status: 400,
      body: {'text': '(tg', 'match': 'regex'},
    );
    var rules = await api('POST', 'rules', status: 201, body: rule) as List;
    final low = rules.single as Map;
    // The limit stops at the first one.
    expect(low['planned'], 1);
    expect(low['made'], 1);
    expect(low['channel'], 'Italia');
    final planned = server.recorder.all.single;
    expect(planned.title, 'Tg 1');
    expect(planned.subfolder, isNot(contains(':')));
    expect(planned.subfolder, startsWith('Notizie'));
    expect(planned.nameAs, '{title} {date}');
    expect(planned.after, const Duration(minutes: 1));

    // One connection only: the rule with the higher priority takes the
    // hour, and the other one moves to its next programme.
    server.auto.connections = (_) async => (provider: 'p', max: 1);
    final beta = server.recorder.all.single.channelId;
    final other = (await api('GET', 'channels') as List)
        .cast<Map<String, Object?>>()
        .firstWhere((c) => c['id'] != beta)['id'];
    rules = await api(
      'POST',
      'rules',
      status: 201,
      body: {
        'text': 'Partita',
        'channelIds': [other],
        'priority': 2,
      },
    ) as List;
    expect({for (final r in server.recorder.all) r.title}, {'Partita', 'Tg 3'});
    // With the same priority who came first stays.
    await api('POST', 'rules', status: 201, body: {'text': 'Tg 1'});
    expect(server.recorder.all, hasLength(2));
    rules = await api('GET', 'rules') as List;
    expect((rules.last as Map)['skipped'], 1);

    // A protected channel is refused at once with its reason, and the rules
    // leave it out saying so: nothing is scheduled to fail at its hour.
    up.playlist =
        '#EXTM3U url-tvg="${up.base}/epg.xml"\n'
        '#EXTINF:-1 tvg-id="A.it" group-title="Italia",Alfa\n${up.base}/a.ts\n'
        '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
        '#KODIPROP:inputstream.adaptive.license_key=https://l.invalid/k\n'
        '#EXTINF:-1 tvg-id="B.it" group-title="Sport",Beta\n'
        '${up.base}/b.mpd\n';
    await api('DELETE', 'sources/p');
    await addList();
    final locked = (await api('GET', 'channels') as List)
        .cast<Map<String, Object?>>()
        .firstWhere((c) => c['name'] == 'Beta')['id'];
    final refused = await api(
      'POST',
      'recordings',
      status: 422,
      body: {
        'channel': locked,
        'stop': DateTime.now()
            .add(const Duration(hours: 1))
            .toUtc()
            .toIso8601String(),
      },
    ) as Map;
    expect(refused['message'], contains('DRM'));
    expect(await preview({'text': 'Partita'}), isEmpty);
    // The playlist was added again: its guide arrives a moment later.
    for (var i = 0; i < 100; i++) {
      await server.auto.run();
      rules = await api('GET', 'rules') as List;
      if ((rules[1] as Map)['blocked'] != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(server.recorder.all.map((r) => r.channel).toSet(), {'Alfa'});
    final blocked = (rules[1] as Map)['blocked'] as List;
    expect((blocked.single as Map)['channel'], 'Beta');
    expect((blocked.single as Map)['reason'], contains('DRM'));

    // Exported and read again elsewhere: the same rules.
    final file = await api('GET', 'rules/export') as Map<String, Object?>;
    expect(file['rules'], hasLength(3));
    for (final r in rules) {
      await api('DELETE', 'rules/${(r as Map)['id']}');
    }
    expect(server.recorder.all, isEmpty);
    await api('POST', 'rules/import', status: 400, body: {'rules': 'boh'});
    final back = await api('POST', 'rules/import', body: file) as Map;
    expect(back['imported'], 3);
    expect(
      [for (final r in back['rules'] as List) (r as Map)['text']],
      [r'^tg \d$', 'Partita', 'Tg 1'],
    );
  });

  test('a recording that would fail is refused when it is scheduled', () async {
    await addList();
    final id = Uri.parse(await streamOf('Due')).pathSegments.last;
    final start = DateTime.now().toUtc().add(const Duration(hours: 1));
    Future<Object?> record(int status) => api(
      'POST',
      'recordings',
      status: status,
      body: {
        'channel': id,
        'title': 'Prova',
        'start': start.toIso8601String(),
        'stop': start.add(const Duration(hours: 1)).toIso8601String(),
      },
    );
    up.hlsExtra = '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="k"\n';
    final no = await record(422) as Map;
    expect(no['error'], 'not_recordable');
    expect(no['message'], contains('cifrato'));
    expect(server.recorder.all, isEmpty);
    expect(up.hits['/hls/seg.ts'], isNull, reason: 'only the playlists');
    // Off for the moment: it may be back in an hour, so it is only said.
    // (The relay keeps a copy of the playlist for a second.)
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    up
      ..hlsExtra = ''
      ..down.addAll(const ['/hls/media.m3u8', '/hls/big.m3u8']);
    await record(201);
    final shown = (await api('GET', 'recordings') as List).single as Map;
    expect(shown['state'], 'scheduled');
    expect(shown['error'], contains('non si apre'));
  });

  test('the same channel in two playlists: the open one is recorded', () async {
    up
      ..playlist =
          '#EXTM3U url-tvg="${up.base}/epg.xml"\n'
          '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
          '#KODIPROP:inputstream.adaptive.license_key=https://l.invalid/k\n'
          '#EXTINF:-1 tvg-id="Uno.it" group-title="Italia",Uno\n'
          '${up.base}/b.mpd\n'
          '#EXTINF:-1 group-title="Italia",Due\n'
          'plugin://plugin.video.wltvhelper/?play/rai/Due\n'
      ..openList =
          '#EXTM3U\n'
          '#EXTINF:-1 tvg-id="uno" group-title="Libere",Uno HD\n'
          '${up.base}/live/u\n'
          '#EXTINF:-1 tvg-id="uno" group-title="Libere",Uno +1\n'
          '${up.base}/live/x\n'
          '#EXTINF:-1 group-title="Libere",Due\n${up.base}/live/d\n'
      ..moreGuide =
          '<programme start="${xmltvTime(DateTime.now().add(const Duration(hours: 2)))}" '
          'stop="${xmltvTime(DateTime.now().add(const Duration(hours: 3)))}" '
          'channel="Uno.it"><title>Film</title></programme>';
    await addList();
    await api(
      'POST',
      'sources',
      status: 201,
      body: {'name': 'Libera', 'location': '${up.base}/libera.m3u', 'id': 'q'},
    );
    final all = (await api('GET', 'channels') as List)
        .cast<Map<String, Object?>>();
    Map<String, Object?> channel(String name, String group) => all.firstWhere(
      (c) => c['name'] == name && (c['group']! as List).contains(group),
    );
    final uno = channel('Uno', 'Italia'), due = channel('Due', 'Italia');
    expect((uno['drm'], uno['recordFrom']), ('yes', 'Libera'));
    expect((due['drm'], due['recordFrom']), ('maybe', 'Libera'));
    expect(channel('Uno HD', 'Libere')['recordFrom'], isNull);

    Future<HttpClientResponse> record(Object? id, [String? token]) => send(
      'POST',
      '/v1/recordings',
      token: token ?? admin,
      body: {
        'channel': id,
        'stop': DateTime.now()
            .add(const Duration(hours: 1))
            .toUtc()
            .toIso8601String(),
      },
    );
    Future<Recording> made(Object? id) async {
      final old = server.recorder.all.toSet();
      final r = await record(id);
      expect(r.statusCode, 201, reason: await text(r));
      final x = server.recorder.all.firstWhere((r) => !old.contains(r));
      await until(() => server.recorder.sizeOf(x) > 1000);
      return x;
    }

    // With several playlists each channel says which one it comes from.
    final tv = await send('GET', '/tv/channels', token: server.tokens.player);
    final listed = (jsonDecode(await text(tv)) as Map)['channels'] as List;
    expect({
      for (final c in listed.cast<Map<String, Object?>>()) c['from'],
    }, contains('Libera'));
    final joined = await send(
      'GET',
      '/playlist.m3u?token=${server.tokens.player}',
    );
    expect(await text(joined), contains('x-palinsestra-source="Libera"'));

    // Asked on the protected copy, taken from the open one.
    final first = await made(uno['id']);
    expect((first.channel, first.playlist), ('Uno', 'Libera'));
    expect(up.hits['/b.mpd'], isNull);
    expect(up.hits['/live/x'], isNull, reason: '+1 is another channel');
    final shown = (await api('GET', 'recordings') as List).single as Map;
    expect((shown['playlist'], shown['error']), ('Libera', null));
    expect(shown.keys, isNot(contains('via')));
    await server.recorder.stop(first);

    // Unknown protection: the one known to be open comes first…
    final second = await made(due['id']);
    expect((second.playlist, resolver.opened), ('Libera', 0));
    await server.recorder.stop(second);
    // …and if that one is off, the other is tried.
    await until(() => server.hub.active.isEmpty);
    up.down.add('/live/d');
    final third = await made(due['id']);
    expect((third.playlist, third.error), (null, null));
    expect(resolver.opened, greaterThan(0));
    await server.recorder.stop(third);

    // Rules too, which start from the guide of the protected copy.
    await api('POST', 'rules', status: 201, body: {'text': 'Film'});
    // Both copies have the same guide: it is the same recording.
    final planned = server.recorder.all.where((r) => r.rule != null).single;
    expect((planned.channelId, planned.title), (uno['id'], 'Film'));

    // Whoever does not see the group of the open copy does not use it.
    final anna = server.users.add('Anna');
    server.users.save(
      anna.copyWith(
        hiddenGroups: {
          (channel('Uno HD', 'Libere')['group']! as List).join(' | '),
        },
      ),
    );
    final control = server.tokens.controlOf(anna.token);
    final no = await record(uno['id'], control);
    expect(no.statusCode, 422, reason: await text(no));
    // Found protected once opened: nothing is left for her.
    resolver.drm = const DrmInfo([DrmConfig(DrmSystem.widevine)]);
    server.recorder.all
        .where((r) => r.state == RecordingState.scheduled)
        .forEach(server.recorder.remove);
    ProtectionMemory.current.learn(
      'plugin://plugin.video.wltvhelper/?play/rai/Due',
      protected: true,
    );
    final neither = await record(due['id'], control);
    expect(neither.statusCode, 422, reason: await text(neither));
    up.down.clear();
    expect((await made(due['id'])).playlist, 'Libera');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('disk space: checked before and during', () async {
    await addList();
    final id = Uri.parse(await streamOf('Uno')).pathSegments.last;
    String at(int s) =>
        DateTime.now().toUtc().add(Duration(seconds: s)).toIso8601String();
    Future<Object?> record({int start = 0, int status = 201}) => api(
      'POST',
      'recordings',
      status: status,
      body: {'channel': id, 'start': at(start), 'stop': at(60)},
    );
    for (final f in [1000, null]) {
      free = f;
      await record(status: 507);
    }
    expect(server.recorder.all, isEmpty);

    // Scheduled: it waits for space to be freed, then starts.
    free = 1000;
    await record(start: 1);
    final r = server.recorder.all.single;
    await until(() => r.error == Recorder.lowSpace);
    expect(r.state, RecordingState.scheduled);
    expect(up.hits['/live/a'], isNull);
    free = 100 * 1000 * 1000 * 1000;
    await until(() => server.recorder.sizeOf(r) > 0);
    expect(r.error, isNull);

    // The disk fills up: clean stop, the file stays and can be watched.
    free = 1000;
    await until(() => r.state == RecordingState.done);
    expect(r.error, Recorder.stoppedForSpace);
    expect(server.recorder.sizeOf(r), greaterThan(0));
    await until(() => server.hub.active.isEmpty);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('backup with rotation', () async {
    await addList();
    final dir = Directory('${tmp.path}/backups')..createSync();
    final mine = File('${dir.path}/library-mio.db')..writeAsStringSync('x');
    for (final d in ['20200101', '20200102']) {
      File('${dir.path}/library-$d-000000.db').writeAsStringSync('x');
    }
    final list = await api('POST', 'backups', status: 201) as List;
    expect(list, hasLength(2));
    expect(mine.existsSync(), isTrue);
    final store = LibraryStore.open(server.backup.existing().last.path);
    expect(store.sources().single.id, 'p');
    store.close();
  });

  group('parental control', () {
    const pin = '2468';
    late String player, control;

    Future<(int, String)> ask(
      String path, {
      String? token,
      String method = 'GET',
      Object? body,
    }) async {
      final r = await send(method, path, token: token, body: body);
      return (r.statusCode, await text(r));
    }

    Future<Map<String, Object?>> json(
      String path, {
      String? token,
      String method = 'GET',
      Object? body,
      int status = 200,
    }) async {
      final (code, t) = await ask(
        path,
        token: token,
        method: method,
        body: body,
      );
      expect(code, status, reason: '$path: $t');
      return jsonDecode(t) as Map<String, Object?>;
    }

    Future<String> idOf(String name) async =>
        Uri.parse(await streamOf(name)).pathSegments.last;

    Future<Map<String, Object?>> set(
      Map<String, Object?> body, {
      String? token,
    }) => json(
      '/v1/parental',
      method: 'PATCH',
      token: token ?? admin,
      body: body,
    );

    Future<String> unlock([String? token]) async =>
        (await json(
              '/parental/unlock',
              method: 'POST',
              token: token ?? control,
              body: {'pin': pin, 'minutes': 30},
            ))['token']!
            as String;

    setUp(() {
      player = server.tokens.player;
      control = server.tokens.control;
      up.playlist +=
          '#EXTINF:-1 group-title="Film | Adulti",Notte\n${up.base}/live/n\n';
    });

    test('without a PIN nothing changes', () async {
      await addList();
      final notte = await streamOf('Notte');
      expect((await send('HEAD', notte)).statusCode, 200);
      final tv = await json('/tv/channels', token: player);
      expect(tv.containsKey('parental'), isFalse);
      expect(jsonEncode(tv), isNot(contains('"pin"')));
      expect((await json('/parental', token: player))['state'], isNull);
      expect(File('${tmp.path}/parental.json').existsSync(), isFalse);
      final (_, m3u) = await ask('/playlist.m3u?token=$player');
      expect(m3u, isNot(contains(ParentalView.attribute)));
    });

    test('a blocked channel does not open from any address', () async {
      await addList();
      final uno = await idOf('Uno'), due = await idOf('Due');
      final tre = await idOf('Tre'), notte = await idOf('Notte');
      await set({
        'pin': pin,
        'items': [
          {'kind': 'channel', 'id': due, 'on': true},
          {'kind': 'title', 'id': 'Italia | News', 'on': true},
        ],
      });
      final saved = File('${tmp.path}/parental.json');
      expect(saved.readAsStringSync(), isNot(contains(pin)));
      expect(saved.statSync().modeString(), 'rw-------');

      final start = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200;
      for (final token in [player, control, admin]) {
        for (final id in [uno, due]) {
          for (final path in [
            '/stream/$id',
            '/stream/$id/x',
            '/replay/$id?start=$start&end=${start + 60}',
            '/replay/$id-1-2/x',
            '/tv/link?channel=$id',
            '/tv/protected/$id',
          ]) {
            final (code, t) = await ask(path, token: token);
            expect((code, t.contains('"locked"')), (423, true), reason: path);
          }
          final (code, _) = await ask(
            '/web/play',
            method: 'POST',
            token: token,
            body: {'kind': 'channel', 'id': id},
          );
          expect(code, 423);
        }
        // Groups for adults: as if they did not exist.
        for (final path in [
          '/stream/$notte',
          '/stream/$notte/x',
          '/tv/link?channel=$notte',
          '/v1/channels/$notte/guide',
        ]) {
          expect((await ask(path, token: token)).$1, 404, reason: path);
        }
        expect(
          (await send('HEAD', '/stream/$tre', token: token)).statusCode,
          200,
        );
      }
      expect(up.hits['/live/a'], isNull, reason: 'the source is not opened');
      expect((await ask('/stream/$due?token=$player')).$1, 423);

      final (_, m3u) = await ask('/playlist.m3u?token=$player');
      expect(m3u, isNot(contains('Notte')));
      expect(
        ParentalView.attribute.allMatches(m3u).length,
        m3u
            .split('\n')
            .where((l) => RegExp(r',(Uno|Uno HD|Due)$').hasMatch(l))
            .length,
      );
      final tv = await json('/tv/channels', token: control);
      final listed = (tv['channels']! as List).cast<Map<String, Object?>>();
      expect({
        for (final c in listed)
          if (c['pin'] == true) c['id'],
      }, containsAll([uno, due]));
      expect(listed.map((c) => c['name']), isNot(contains('Notte')));
      expect((tv['parental']! as Map)['locked'], isTrue);

      // Recording is refused too, and so are the rules.
      final stop = DateTime.now().toUtc().add(const Duration(minutes: 5));
      for (final (path, body) in [
        ('recordings', {'channel': uno, 'stop': stop.toIso8601String()}),
        ('rules', {'channelId': uno, 'text': 'Tizio'}),
      ]) {
        final (code, t) = await ask(
          '/v1/$path',
          method: 'POST',
          token: control,
          body: body,
        );
        expect(code, 423, reason: t);
      }
      // The administration token alone does not change the blocks.
      for (final token in [admin, control]) {
        final (code, _) = await ask(
          '/v1/parental',
          method: 'PATCH',
          token: token,
          body: {
            'items': [
              {'kind': 'channel', 'id': due, 'on': false},
            ],
          },
        );
        expect(code, 423);
      }
      expect((await ask('/v1/parental', token: player)).$1, 401);
    });

    test('the PIN opens only the device that typed it, for a while', () async {
      await addList();
      final due = await idOf('Due'), uno = await idOf('Uno');
      await set({
        'pin': pin,
        'items': [
          {'kind': 'channel', 'id': due, 'on': true},
          {'kind': 'channel', 'id': uno, 'on': true},
        ],
      });
      final open = await unlock();
      expect((await ask('/stream/$due', token: control)).$1, 423);
      final (code, hls) = await ask('/stream/$due?token=$open');
      expect(code, 200);
      // The addresses inside carry the temporary token, not the real ones.
      expect(hls, contains(open));
      expect(hls, isNot(contains(player)));
      final tv = await json('/tv/channels', token: open);
      expect(jsonEncode(tv), contains('Notte'));
      expect(jsonEncode(tv), isNot(contains('"pin":true')));
      expect((tv['parental']! as Map)['until'], isNotNull);
      expect((await json('/web/me', token: open))['control'], control);
      // In an address it is for watching only.
      expect((await ask('/v1/parental?token=$open')).$1, 401);
      expect((await ask('/v1/recordings?token=$open')).$1, 401);
      expect((await ask('/v1/status', token: open)).$1, 401);

      // Locking again cuts what is under way, for that device only.
      final other = await unlock(player);
      final mine = await send('GET', '/stream/$uno?token=$open');
      final theirs = await send('GET', '/stream/$uno?token=$other');
      final ended = Completer<void>();
      mine.listen(
        (_) {},
        onDone: ended.complete,
        onError: (_) => ended.complete(),
        cancelOnError: true,
      );
      var bytes = 0;
      final sub = theirs.listen((b) => bytes += b.length, onError: (_) {});
      await until(() => bytes > 0);
      expect(ended.isCompleted, isFalse);
      await json('/parental/lock', method: 'POST', token: open);
      await ended.future.timeout(const Duration(seconds: 5));
      final before = bytes;
      await until(() => bytes > before);
      await sub.cancel();
      // The address is still of that viewer, who is now locked.
      expect((await ask('/stream/$uno?token=$open')).$1, 423);

      // Expired by itself, it cuts too.
      final short = server.parental.unlock(
        control,
        const Duration(milliseconds: 400),
      );
      final last = await send('GET', '/stream/$uno?token=${short.token}');
      expect(last.statusCode, 200);
      await last
          .drain<void>()
          .onError<Object>((_, _) {})
          .timeout(const Duration(seconds: 5));
      expect((await ask('/stream/$uno?token=${short.token}')).$1, 423);
    });

    test(
      'wrong PINs are counted, changing the PIN takes the old one',
      () async {
        await addList();
        await set({'pin': pin});
        final open = await unlock(admin);
        for (final body in [
          {'pin': '9999'},
          {'pin': '9999', 'current': '1111'},
          {'off': true},
        ]) {
          final (code, t) = await ask(
            '/v1/parental',
            method: 'PATCH',
            token: open,
            body: body,
          );
          expect(code, 403, reason: t);
        }
        expect(
          (await set({'pin': '1357', 'current': pin}, token: open))['token'],
          isNotNull,
        );
        // Whoever had unlocked with the old one is locked again.
        expect((await ask('/v1/parental', token: open)).$1, 423);
        Future<(int, String)> attempt(String p) => ask(
          '/parental/unlock',
          method: 'POST',
          token: player,
          body: {'pin': p},
        );
        expect((await attempt(pin)).$1, 403);
        // Sent together, they count one by one.
        final all = await Future.wait([
          for (var i = 0; i < 8; i++) attempt('000$i'),
        ]);
        expect(all.where((r) => r.$1 == 403).length, lessThan(5));
        final (code, t) = await attempt('1357');
        expect(code, 429, reason: 'even the right one waits');
        expect((jsonDecode(t) as Map)['wait'], inInclusiveRange(1, 60));
        // It is also on disk: restarting the server does not help.
        final again = ServerParental(
          File('${tmp.path}/parental.json'),
          (_) {},
          changed: () {},
        );
        expect(again.wait, isNotNull);
      },
    );

    test('users: their own limits stay, and some can be left out', () async {
      await addList();
      final anna = server.users.add('Anna'), papa = server.users.add('Papà');
      server.users.save(anna.copyWith(hiddenGroups: {'Altro'}));
      final due = await idOf('Due'), uno = await idOf('Uno');
      final set1 = await set({
        'pin': pin,
        'hideAdult': false,
        'items': [
          {'kind': 'channel', 'id': due, 'on': true},
          {'kind': 'channel', 'id': uno, 'on': true},
          {'kind': 'user', 'id': papa.id, 'on': true},
        ],
      });
      expect((set1['users']! as List).last, containsPair('free', true));
      expect((await ask('/stream/$due?token=${papa.token}')).$1, 200);
      expect((await ask('/stream/$uno?token=${anna.token}')).$1, 423);
      expect((await ask('/stream/$due?token=${anna.token}')).$1, 404);
      final open = await unlock(anna.token);
      expect((await send('HEAD', '/stream/$uno?token=$open')).statusCode, 200);
      expect((await ask('/stream/$due?token=$open')).$1, 404);
      // Not hidden: it is listed, with the padlock.
      final (_, m3u) = await ask('/playlist.m3u?token=$player');
      expect(m3u, contains('Notte'));
      expect(
        (await ask('/stream/${await idOf('Notte')}?token=$player')).$1,
        423,
      );
    });

    test('recordings: made with the PIN, they ask for it', () async {
      await addList();
      final uno = await idOf('Uno');
      await set({
        'pin': pin,
        'items': [
          {'kind': 'channel', 'id': uno, 'on': true},
        ],
      });
      final open = await unlock();
      final now = DateTime.now().toUtc();
      final (code, t) = await ask(
        '/v1/recordings',
        method: 'POST',
        token: open,
        body: {
          'channel': uno,
          'stop': now.add(const Duration(minutes: 1)).toIso8601String(),
        },
      );
      expect(code, 201, reason: t);
      await json('/parental/lock', method: 'POST', token: open);
      final r = server.recorder.all.single;
      // It goes on even if the device that asked for it is locked again.
      await until(() => server.recorder.sizeOf(r) > 2000);
      expect(
        (await ask(
          '/v1/recordings/${r.id}',
          method: 'DELETE',
          token: control,
        )).$1,
        423,
      );
      await server.recorder.stop(r);
      expect((await ask('/recordings/${r.id}?token=$player')).$1, 423);
      final (_, listed) = await ask('/tv/recordings', token: player);
      final shown = (jsonDecode(listed) as List).single as Map;
      expect((shown['pin'], shown['url']), (true, null));
      final (_, m3u) = await ask('/playlist.m3u?token=$player');
      expect(m3u, isNot(contains('/recordings/')));
      expect(
        (await ask('/recordings/${r.id}?token=${await unlock()}')).$1,
        200,
      );
    });

    test('films, series and what was being watched', () async {
      final sources = await api(
        'POST',
        'sources',
        status: 201,
        body: {
          'name': 'X',
          'location': '${up.base}/player_api.php?username=u&password=segreta',
        },
      ) as Map;
      Future<List<Object?>> titles(String kind, [String? token]) async =>
          (await json('/tv/films/$kind', token: token ?? player))['titles']!
              as List;
      for (var i = 0; i < 200 && (await titles('movie')).length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final all = (await titles('movie')).cast<Map<String, Object?>>();
      final bad = all.firstWhere((t) => t['name'] == 'Vietato')['id'];
      final good = all.firstWhere((t) => t['name'] != 'Vietato')['id'];
      final series = ((await titles('series')).single! as Map)['id'];
      await json(
        '/viewing',
        method: 'POST',
        token: player,
        body: {
          'entries': [
            for (final (id, category) in [(bad, 'Adulti'), (good, 'Azione')])
              {
                'kind': 'movie',
                'id': id,
                'title': 'T$id',
                'category': category,
                'at': DateTime.now().toUtc().toIso8601String(),
              },
          ],
        },
      );
      final pinned = await set({'pin': pin});
      expect((await titles('movie')).length, 1);
      expect(
        jsonEncode(await json('/viewing', token: player)),
        isNot(contains('T$bad')),
      );
      expect((await ask('/tv/films/movie/$bad', token: player)).$1, 423);
      expect((await ask('/movie/x/$player/$bad.mp4')).$1, 423);
      expect((await ask('/movie/x/$player/movie-$bad/x')).$1, 423);
      final (_, list) = await ask(
        '/player_api.php?username=x&password=$player&action=get_vod_streams',
      );
      expect(list, isNot(contains('Vietato')));
      expect((await ask('/movie/x/$player/$good.mkv')).$1, 200);
      final open = await unlock();
      expect((await titles('movie', open)).length, 2);

      // An episode is known by the page of its series; otherwise it asks.
      final episode = series! as int;
      final ep = 31 * 1000 + episode % 1000;
      expect((await ask('/series/x/$player/$ep.mp4')).$1, 200);
      await set({
        'extraKeywords': ['drammi'],
      }, token: pinned['token']! as String);
      expect((await ask('/series/x/$player/$ep.mp4')).$1, 423);
      expect((await ask('/tv/films/series/$series', token: player)).$1, 423);
      expect(await titles('series'), isEmpty);
      // The whole login.
      await set({
        'extraKeywords': <String>[],
        'items': [
          {'kind': 'source', 'id': sources['id'], 'on': true},
        ],
      }, token: pinned['token']! as String);
      expect(await titles('movie'), isEmpty);
      expect((await ask('/movie/x/$player/$good.mkv')).$1, 423);
    });

    test('forgotten PIN: without its file nothing is blocked', () async {
      await addList();
      await set({'pin': pin});
      File('${tmp.path}/parental.json').deleteSync();
      final again = ServerParental(
        File('${tmp.path}/parental.json'),
        (_) {},
        changed: () {},
      );
      expect(again.enabled, isFalse);
      final off = await unlock(admin);
      expect(
        (await set({'off': true, 'current': pin}, token: off))['enabled'],
        isFalse,
      );
      expect((await send('HEAD', await streamOf('Notte'))).statusCode, 200);
    });
  });
}
