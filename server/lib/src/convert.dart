// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:stream_core/stream_core.dart';

/// Una traccia letta da ffprobe.
typedef MediaTrack = ({
  int index,
  bool video,
  String codec,
  String language,
  int channels,
  bool deep,
});

/// Che cosa c'è in un flusso. [seconds] è `null` per una diretta.
typedef MediaFacts = ({List<MediaTrack> tracks, double? seconds});

/// Come si prepara un flusso per un browser.
final class ConversionPlan {
  const ConversionPlan(this.video, this.audio, this.copyVideo, this.copyAudio);

  /// Sceglie le tracce e copia tutto ciò che il browser sa già leggere
  /// ([caps]): ricodificare costa, soprattutto il video.
  factory ConversionPlan.of(
    MediaFacts facts,
    Set<String> caps, {
    int? audioIndex,
  }) {
    final video = facts.tracks.where((t) => t.video).firstOrNull;
    final sounds = facts.tracks.where((t) => !t.video);
    final audio =
        sounds.where((t) => t.index == audioIndex).firstOrNull ??
        sounds.firstOrNull;
    return ConversionPlan(
      video,
      audio,
      video == null ||
          (video.codec == 'h264' && !video.deep) ||
          (const {'hevc', 'av1', 'vp9'}.contains(video.codec) &&
              caps.contains(video.codec)),
      audio == null ||
          audio.codec == 'aac' ||
          (const {'mp3', 'ac3', 'eac3'}.contains(audio.codec) &&
              caps.contains(audio.codec)),
    );
  }

  final MediaTrack? video;
  final MediaTrack? audio;
  final bool copyVideo;
  final bool copyAudio;

  /// I formati nuovi in HLS vanno solo nei segmenti MP4; per il resto il
  /// MPEG-TS sopporta meglio i cambi a metà di una diretta.
  bool get _mp4 => copyVideo && video != null && video!.codec != 'h264';

  List<String> arguments({
    required String input,
    required String folder,
    required bool live,
    double at = 0,
    List<String> inputOptions = const [],
  }) => [
    '-hide_banner',
    '-nostdin',
    '-loglevel',
    'error',
    ...inputOptions,
    '-fflags',
    '+genpts+discardcorrupt',
    if (live) ...['-analyzeduration', '1500000'],
    if (at > 0) ...['-ss', at.toStringAsFixed(3)],
    '-i',
    input,
    if (video case final v?) ...['-map', '0:${v.index}'],
    if (audio case final a?) ...['-map', '0:${a.index}'],
    '-sn',
    '-dn',
    '-max_muxing_queue_size',
    '2048',
    if (video != null && copyVideo) ...[
      '-c:v', 'copy', //
      if (video!.codec == 'hevc') ...['-tag:v', 'hvc1'],
    ],
    if (video != null && !copyVideo) ...[
      '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '22', //
      '-maxrate', '8M', '-bufsize', '16M', '-pix_fmt', 'yuv420p',
      // Il digitale è spesso interlacciato: un browser mostrerebbe le righe.
      '-vf', "yadif=deint=interlaced,scale='min(1920,iw)':-2",
      '-force_key_frames', 'expr:gte(t,n_forced*2)',
    ],
    if (audio != null && copyAudio) ...['-c:a', 'copy'],
    if (audio != null && !copyAudio) ...[
      '-c:a', 'aac', '-b:a', '192k', '-ac', '2', //
      '-af', 'aresample=async=1000',
    ],
    '-f',
    'hls',
    '-hls_time',
    '2',
    '-hls_init_time',
    '1',
    if (live) ...[
      '-hls_list_size', '12', //
      '-hls_flags', 'delete_segments+independent_segments+temp_file',
    ] else ...[
      '-hls_list_size', '0', '-hls_playlist_type', 'event', //
      '-hls_flags', 'independent_segments+temp_file',
    ],
    if (_mp4) ...[
      '-hls_segment_type', 'fmp4', //
      '-hls_fmp4_init_filename', 'init.mp4',
    ],
    '-hls_segment_filename',
    '$folder/s%d.${_mp4 ? 'm4s' : 'ts'}',
    '$folder/index.m3u8',
  ];
}

/// Prepara per i browser i flussi che da soli non leggono (MPEG-2, HEVC,
/// Dolby, MKV…), con ffmpeg e solo a richiesta: gli altri lettori continuano a
/// ricevere i byte come arrivano.
///
/// ffmpeg legge sempre dal server stesso ([local]): così valgono i
/// collegamenti condivisi, il failover, le VPN e il rifiuto dei canali
/// protetti da DRM, e lui non apre mai un indirizzo della rete.
final class Converter {
  Converter({
    required this._folder,
    required this._local,
    required this._maxVideo,
    required this._log,
    this.ffmpeg = 'ffmpeg',
    this.ffprobe = 'ffprobe',
    this.idle = const Duration(seconds: 40),
  });

  final Directory _folder;
  final Uri Function(String path) _local;
  final int Function() _maxVideo;
  final void Function(String message) _log;
  final String ffmpeg;
  final String ffprobe;

  /// Senza richieste per questo tempo una conversione si chiude.
  final Duration idle;

  final _sessions = <String, _Session>{};
  final _facts = <String, (MediaFacts, DateTime)>{};
  final _client = HttpClient()..autoUncompress = false;
  Timer? _timer;
  Future<bool>? _ready;
  var _picky = false;

  /// Conversioni in corso che ricodificano anche il video.
  int get heavy => _sessions.values.where((s) => !s.plan.copyVideo).length;
  int get active => _sessions.length;

  /// Vero se su questa macchina c'è ffmpeg.
  Future<bool> get available => _ready ??= _look();

  Future<bool> _look() async {
    try {
      // Ciò che è rimasto da un arresto brusco.
      if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Si riproverà a scrivere più avanti.
    }
    try {
      final r = await Process.run(ffmpeg, [
        '-hide_banner',
        '-h',
        'demuxer=hls',
      ]);
      // Le versioni recenti rifiutano i segmenti senza estensione, come i
      // nostri; quelle di prima non conoscono l'opzione.
      _picky = '${r.stdout}'.contains('extension_picky');
      final p = await Process.run(ffprobe, ['-version']);
      return r.exitCode == 0 && p.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  /// Comincia (o condivide) la conversione di [path], un indirizzo del server
  /// stesso. [seconds]: durata, se si sa già.
  Future<Map<String, Object?>> open(
    String path, {
    required bool live,
    double at = 0,
    Set<String> caps = const {},
    int? audio,
  }) async {
    if (!await available) {
      throw const ConversionException(
        'missing',
        'Il server non ha ffmpeg, che serve a convertire: rilancia lo script '
            'd\'installazione',
      );
    }
    final hold = await _hold(path);
    _Session? session;
    try {
      final options = [
        '-protocol_whitelist',
        'http,tcp,crypto,data',
        '-rw_timeout',
        '20000000',
        if (hold.hls) ...[
          '-allowed_extensions', 'ALL', //
          if (_picky) ...['-extension_picky', '0'],
        ] else if (!live) ...[
          '-reconnect', '1', '-reconnect_delay_max', '5', //
        ],
      ];
      final input = '${_local(path)}';
      final facts = await _probe(path, input, options, live: live);
      final plan = ConversionPlan.of(facts, caps, audioIndex: audio);
      if (plan.video == null && plan.audio == null) {
        throw const ConversionException(
          'empty',
          'In questo flusso non c\'è né video né audio leggibile',
        );
      }
      final share = live
          ? '$path|${plan.copyVideo}|${plan.copyAudio}|${plan.audio?.index}'
          : null;
      session = _sessions.values
          .where((s) => share != null && s.share == share && !s.over)
          .firstOrNull;
      if (session == null) {
        final limit = _maxVideo();
        if (!plan.copyVideo && heavy >= limit) {
          throw ConversionException(
            'busy',
            limit == 0
                ? 'Questo video va convertito, ma la conversione del video è '
                      'spenta nelle impostazioni del server'
                : 'Il server sta già convertendo $heavy video, il massimo '
                      'scelto nelle impostazioni: riprova quando uno finisce',
          );
        }
        final key = _newKey();
        final folder = Directory('${_folder.path}/$key')
          ..createSync(recursive: true);
        session = _Session(key, folder, plan, live: live, share: share);
        _sessions[key] = session;
        _timer ??= Timer.periodic(const Duration(milliseconds: 500), _tend);
        final args = plan.arguments(
          input: input,
          folder: folder.path,
          live: live,
          at: at,
          inputOptions: options,
        );
        // Se il processore è pieno passano prima le registrazioni e gli altri che guardano.
        final gentle = !plan.copyVideo && !Platform.isWindows;
        final process = session.process = await Process.start(
          gentle ? 'nice' : ffmpeg,
          gentle ? ['-n', '5', ffmpeg, ...args] : args,
        );
        final own = session;
        unawaited(process.stdout.drain<void>());
        // Il testo può contenere indirizzi: non finisce nel registro.
        unawaited(process.stderr.drain<void>());
        unawaited(process.exitCode.then((code) => own.exitCode = code));
      }
      session
        ..viewers += 1
        ..touched = DateTime.now();
      await _started(session);
      return {
        'key': session.key,
        'url': 'web/play/${session.key}/index.m3u8',
        'at': at,
        'duration': facts.seconds,
        'copyVideo': plan.copyVideo,
        'copyAudio': plan.copyAudio,
        'video': plan.video?.codec,
        'audio': plan.audio?.index,
        'audioCodec': plan.audio?.codec,
        'tracks': [
          for (final t in facts.tracks)
            if (!t.video)
              {
                'index': t.index,
                'codec': t.codec,
                'language': t.language,
                'channels': t.channels,
              },
        ],
      };
    } on Object {
      if (session != null) leave(session.key);
      rethrow;
    } finally {
      hold.close();
    }
  }

  /// Aspetta il primo pezzo.
  Future<void> _started(_Session s) async {
    final file = File('${s.folder.path}/index.m3u8');
    final until = DateTime.now().add(const Duration(seconds: 30));
    while (!file.existsSync()) {
      if (s.over || _sessions[s.key] != s) {
        throw const ConversionException(
          'failed',
          'La conversione non è riuscita: il flusso è interrotto o in un '
              'formato che ffmpeg non legge',
        );
      }
      if (DateTime.now().isAfter(until)) {
        throw const ConversionException(
          'slow',
          'La conversione non parte: la sorgente è troppo lenta',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    s.touched = DateTime.now();
  }

  /// Apre [path] e, se è una diretta, lo tiene aperto finché ffmpeg non è
  /// partito: chi permette un collegamento solo non ne vede due di fila.
  /// Un rifiuto (DRM, YouTube, canale spento) arriva da qui con le sue parole.
  Future<({bool hls, void Function() close})> _hold(String path) async {
    final HttpClientResponse res;
    try {
      final req = await _client.getUrl(_local(path));
      req.followRedirects = false;
      res = await req.close().timeout(const Duration(seconds: 45));
    } on Object {
      throw const StreamUnavailable('La sorgente non risponde in tempo');
    }
    if (res.isRedirect) {
      await res.drain<void>();
      throw const ConversionException(
        'dash',
        'Il canale è in formato DASH, che il server non passa ancora al '
            'browser: guardalo con l\'app',
      );
    }
    if (res.statusCode >= 400) {
      final text = await utf8.decodeStream(res);
      var message = 'Il canale non risponde';
      Object? official;
      try {
        if (jsonDecode(text) case final Map<String, Object?> data) {
          message = '${data['message'] ?? message}';
          official = data['official'];
        }
      } on FormatException {
        // Resta il messaggio generico.
      }
      throw ConversionException('stream', message, official: official);
    }
    final type = (res.headers.value('content-type') ?? '').toLowerCase();
    // Ferma: si legge solo l'inizio, il resto aspetta.
    final paused = res.listen((_) {}, onError: (_) {})..pause();
    void close() => unawaited(paused.cancel().then((_) {}, onError: (_) {}));
    // Un file si riapre da dove serve: tenerlo aperto sarebbe di troppo.
    if (res.contentLength >= 0) close();
    return (hls: type.contains('mpegurl'), close: close);
  }

  Future<MediaFacts> _probe(
    String path,
    String input,
    List<String> options, {
    required bool live,
  }) async {
    final now = DateTime.now();
    _facts.removeWhere((_, v) => now.difference(v.$2).inMinutes >= 10);
    if (_facts[path] case (final known, _)?) return known;
    // Quasi sempre basta poco; se manca qualcosa si ascolta più a lungo.
    var facts = await _ask(input, options, live ? 1200000 : 5000000, live);
    if (live && (facts == null || facts.tracks.length < 2)) {
      facts = await _ask(input, options, 6000000, live) ?? facts;
    }
    if (facts == null) {
      throw const ConversionException(
        'unreadable',
        'Il flusso non si legge: è interrotto, protetto o in un formato '
            'sconosciuto',
      );
    }
    _facts[path] = (facts, now);
    return facts;
  }

  Future<MediaFacts?> _ask(
    String input,
    List<String> options,
    int micros,
    bool live,
  ) async {
    final p = await Process.start(ffprobe, [
      '-v', 'error', ...options, //
      '-analyzeduration', '$micros', '-probesize', '5000000',
      '-show_streams', '-show_format', '-of', 'json', '-i', input,
    ]);
    unawaited(p.stderr.drain<void>());
    final kill = Timer(const Duration(seconds: 25), () {
      p.kill(ProcessSignal.sigkill);
    });
    final text = await utf8.decodeStream(p.stdout);
    kill.cancel();
    return readFacts(text, live: live);
  }

  /// Legge la risposta di ffprobe; `null` se non dice nulla.
  static MediaFacts? readFacts(String text, {required bool live}) {
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (data case {'streams': final List<Object?> streams}) {
      final tracks = <MediaTrack>[];
      for (final s in streams.whereType<Map<String, Object?>>()) {
        final kind = s['codec_type'], codec = s['codec_name'];
        final cover = (s['disposition'] as Map?)?['attached_pic'] == 1;
        if (codec is! String || cover) continue;
        if (kind != 'video' && kind != 'audio') continue;
        tracks.add((
          index: s['index']! as int,
          video: kind == 'video',
          codec: codec,
          language: '${(s['tags'] as Map?)?['language'] ?? ''}',
          channels: s['channels'] as int? ?? 0,
          deep: '${s['pix_fmt']}'.contains(RegExp('10|12|422|444')),
        ));
      }
      if (tracks.isEmpty) return null;
      final format = data['format'];
      return (
        tracks: tracks,
        seconds: live || format is! Map
            ? null
            : double.tryParse('${format['duration']}'),
      );
    }
    return null;
  }

  static final _names = RegExp(r'^(index\.m3u8|init\.mp4|s(\d+)\.(ts|m4s))$');

  /// Il pezzo [name] della conversione [key]; `null` se non c'è. La chiave, a
  /// caso e breve di vita, vale da permesso.
  Future<({List<int> bytes, String type})?> read(
    String key,
    String name,
  ) async {
    final s = _sessions[key];
    final m = _names.firstMatch(name);
    if (s == null || m == null) return null;
    s.touched = DateTime.now();
    if (int.tryParse(m[2] ?? '') case final n? when n > s.asked) s.asked = n;
    try {
      final file = File('${s.folder.path}/$name');
      if (name != 'index.m3u8') {
        return (
          bytes: await file.readAsBytes(),
          type: name.endsWith('.ts') ? 'video/mp2t' : 'video/mp4',
        );
      }
      var text = await file.readAsString();
      // Un film si apre dall'inizio, non dall'ultimo pezzo pronto.
      if (!s.live) {
        text = text.replaceFirst(
          '\n',
          '\n#EXT-X-START:TIME-OFFSET=0,PRECISE=YES\n',
        );
      }
      return (bytes: utf8.encode(text), type: 'application/vnd.apple.mpegurl');
    } on FileSystemException {
      return null;
    }
  }

  /// Uno di chi guardava se n'è andato: con l'ultimo si chiude subito, perché
  /// molti fornitori permettono un collegamento solo.
  void leave(String key) {
    final s = _sessions[key];
    if (s != null && --s.viewers <= 0) _end(s);
  }

  void _tend(Timer _) {
    final now = DateTime.now();
    for (final s in _sessions.values.toList()) {
      // Finito ma ancora da guardare: resta finché qualcuno chiede.
      if (now.difference(s.touched) > idle) {
        _end(s);
      } else if (!s.live) {
        _pace(s);
      }
    }
    if (_sessions.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Un film si prepara poco prima di chi guarda, e ciò che è già passato si
  /// butta: niente gigabyte sul disco né processore al massimo.
  void _pace(_Session s) {
    var made = 0;
    try {
      for (final f in s.folder.listSync()) {
        final name = f.uri.pathSegments.last;
        final n = int.tryParse(_names.firstMatch(name)?[2] ?? '');
        if (n == null) continue;
        made = max(made, n);
        if (n < s.asked - 45) f.deleteSync();
      }
    } on FileSystemException {
      return;
    }
    if (Platform.isWindows || s.over) return;
    final ahead = made - s.asked;
    if (!s.paused && ahead > 30) {
      s.paused = s.process?.kill(ProcessSignal.sigstop) ?? false;
    } else if (s.paused && ahead < 15) {
      s.process?.kill(ProcessSignal.sigcont);
      s.paused = false;
    }
  }

  void _end(_Session s) {
    _sessions.remove(s.key);
    // SIGKILL: chiude anche un processo in pausa.
    s.process?.kill(ProcessSignal.sigkill);
    unawaited(_clean(s));
  }

  Future<void> _clean(_Session s) async {
    try {
      await s.process?.exitCode;
      await s.folder.delete(recursive: true);
    } on FileSystemException catch (e) {
      _log('Conversione: cartella non eliminata (${e.osError?.message})');
    }
  }

  Future<void> close() async {
    _timer?.cancel();
    final all = _sessions.values.toList();
    all.forEach(_end);
    await Future.wait([for (final s in all) ?s.process?.exitCode]);
    _client.close(force: true);
  }

  static String _newKey() {
    final r = Random.secure();
    return [
      for (var i = 0; i < 24; i++)
        r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}

/// Un flusso non si può preparare per il browser. Il messaggio è per chi
/// guarda e non contiene mai indirizzi.
final class ConversionException implements Exception {
  const ConversionException(this.code, this.message, {this.official});

  final String code;
  final String message;

  /// Collegamento al lettore ufficiale, se il canale sta su YouTube o Twitch.
  final Object? official;

  @override
  String toString() => message;
}

final class _Session {
  _Session(this.key, this.folder, this.plan, {required this.live, this.share});

  final String key;
  final Directory folder;
  final ConversionPlan plan;
  final bool live;

  /// Uguale per chi guarda la stessa diretta con lo stesso tipo di browser.
  final String? share;
  Process? process;
  int? exitCode;
  int viewers = 0;

  /// Ultimo pezzo chiesto.
  int asked = 0;
  bool paused = false;
  DateTime touched = DateTime.now();

  bool get over => exitCode != null;
}
