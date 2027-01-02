// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

/// A track read by ffprobe.
typedef MediaTrack = ({
  int index,
  bool video,
  String codec,
  String language,
  int channels,
  int height,
  bool deep,
});

/// What is in a stream. [seconds] is `null` for a live stream.
typedef MediaFacts = ({List<MediaTrack> tracks, double? seconds});

/// How a stream is prepared for a browser.
final class ConversionPlan {
  const ConversionPlan(this.video, this.audio, this.copyVideo, this.copyAudio);

  /// Chooses the tracks and copies everything the browser can already read
  /// ([caps]): re-encoding is costly, above all the video. [best] = the same
  /// picture is there in several sizes: the largest one up to Full HD.
  factory ConversionPlan.of(
    MediaFacts facts,
    Set<String> caps, {
    int? audioIndex,
    bool best = false,
  }) {
    var video = facts.tracks.where((t) => t.video).firstOrNull;
    if (best) {
      for (final t in facts.tracks) {
        if (t.video && t.height <= 1080 && t.height > video!.height) video = t;
      }
    }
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

  /// In HLS the new formats only go in MP4 segments; for the rest MPEG-TS copes
  /// better with changes in the middle of a live stream.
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
      // Digital TV is often interlaced: a browser would show the lines.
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

/// Prepares for browsers the streams they cannot read on their own (MPEG-2,
/// HEVC, Dolby, MKV…), with ffmpeg and only on request: other players keep
/// receiving the bytes as they arrive.
///
/// ffmpeg always reads from the server itself ([local]): this way shared
/// connections, failover, VPNs and the refusal of DRM-protected channels apply,
/// and it never opens a network address itself.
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

  /// Without requests for this long a conversion is closed.
  final Duration idle;

  final _sessions = <String, _Session>{};

  /// What there is in the streams opened lately, and until when it holds.
  final _facts = <String, (MediaFacts, DateTime)>{};
  final _client = HttpClient()..autoUncompress = false;
  Timer? _timer;
  Future<bool>? _ready;
  var _picky = false;

  /// Conversions under way that re-encode the video too.
  int get heavy => _sessions.values.where((s) => !s.plan.copyVideo).length;
  int get active => _sessions.length;

  /// True if ffmpeg is on this machine.
  Future<bool> get available => _ready ??= _look();

  Future<bool> _look() async {
    try {
      // What was left over from an abrupt stop.
      if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Writing will be tried again later.
    }
    try {
      final r = await Process.run(ffmpeg, [
        '-hide_banner',
        '-h',
        'demuxer=hls',
      ]);
      // Recent versions refuse segments without an extension, like ours;
      // earlier ones do not know the option.
      _picky = '${r.stdout}'.contains('extension_picky');
      final p = await Process.run(ffprobe, ['-version']);
      return r.exitCode == 0 && p.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  /// Begins (or shares) the conversion of [path], an address of the server
  /// itself. [seconds]: duration, if already known.
  Future<Map<String, Object?>> open(
    String path, {
    required bool live,
    double at = 0,
    Set<String> caps = const {},
    int? audio,
  }) async {
    // First the source: if it does not answer, that is the reason to give, not
    // a missing ffmpeg.
    final hold = await _hold(path);
    if (!await available) {
      hold.close();
      throw ConversionException(
        'missing',
        tr(
          'The server has no ffmpeg, needed for converting: run the installation '
              'script again',
          'Il server non ha ffmpeg, che serve a convertire: rilancia lo script '
              'd\'installazione',
        ),
      );
    }
    _Session? session;
    try {
      final options = [
        '-protocol_whitelist',
        'http,tcp,crypto,data',
        '-rw_timeout',
        '20000000',
        if (hold.dash) ...[
          '-allowed_extensions', 'ALL', //
        ] else if (hold.hls) ...[
          '-allowed_extensions', 'ALL', //
          if (_picky) ...['-extension_picky', '0'],
        ] else if (!live) ...[
          '-reconnect', '1', '-reconnect_delay_max', '5', //
        ],
      ];
      final input = '${_local(path)}';
      final facts = await _probe(path, input, options, live: live);
      final plan = ConversionPlan.of(
        facts,
        caps,
        audioIndex: audio,
        best: hold.dash,
      );
      if (plan.video == null && plan.audio == null) {
        throw ConversionException(
          'empty',
          tr(
            'In this stream there is no readable video or audio',
            'In questo flusso non c\'è né video né audio leggibile',
          ),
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
                ? tr(
                    'This video must be converted, but video conversion is off in '
                        'the server settings',
                    'Questo video va convertito, ma la conversione del video è '
                        'spenta nelle impostazioni del server',
                  )
                : tr(
                    'The server is already converting $heavy videos, the maximum chosen '
                        'in the settings: try again when one ends',
                    'Il server sta già convertendo $heavy video, il massimo '
                        'scelto nelle impostazioni: riprova quando uno finisce',
                  ),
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
        // If the processor is full, recordings and the other viewers come first.
        final gentle = !plan.copyVideo && !Platform.isWindows;
        final process = session.process = await Process.start(
          gentle ? 'nice' : ffmpeg,
          gentle ? ['-n', '5', ffmpeg, ...args] : args,
        );
        final own = session;
        unawaited(process.stdout.drain<void>());
        // The text may contain addresses: it does not end up in the log.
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

  /// Waits for the first piece.
  Future<void> _started(_Session s) async {
    final file = File('${s.folder.path}/index.m3u8');
    final until = DateTime.now().add(const Duration(seconds: 30));
    while (!file.existsSync()) {
      if (s.over || _sessions[s.key] != s) {
        throw ConversionException(
          'failed',
          tr(
            'The conversion failed: the stream is interrupted or in a format '
                'ffmpeg cannot read',
            'La conversione non è riuscita: il flusso è interrotto o in un '
                'formato che ffmpeg non legge',
          ),
        );
      }
      if (DateTime.now().isAfter(until)) {
        throw ConversionException(
          'slow',
          tr(
            'The conversion does not start: the source is too slow',
            'La conversione non parte: la sorgente è troppo lenta',
          ),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
      s.touched = DateTime.now();
    }
    s.touched = DateTime.now();
  }

  /// Opens [path] and, if it is a live stream, keeps it open until ffmpeg has
  /// started: a provider that allows a single connection does not see two in a
  /// row. A refusal (DRM, YouTube, channel off) arrives from here with its own
  /// words.
  Future<({bool hls, bool dash, void Function() close})> _hold(
    String path,
  ) async {
    final HttpClientResponse res;
    try {
      final req = await _client.getUrl(_local(path));
      req.followRedirects = false;
      res = await req.close().timeout(const Duration(seconds: 45));
    } on Object {
      throw StreamUnavailable(
        tr(
          'The source does not answer in time',
          'La sorgente non risponde in tempo',
        ),
      );
    }
    if (res.statusCode >= 400) {
      final text = await utf8.decodeStream(res);
      var message = tr('The channel does not answer', 'Il canale non risponde');
      Object? official;
      var code = 'stream';
      try {
        if (jsonDecode(text) case final Map<String, Object?> data) {
          message = '${data['message'] ?? message}';
          official = data['official'];
          if (data['protected'] == true) code = 'drm';
        }
      } on FormatException {
        // The generic message stays.
      }
      throw ConversionException(code, message, official: official);
    }
    final type = (res.headers.value('content-type') ?? '').toLowerCase();
    // Paused: only the beginning is read, the rest waits.
    final paused = res.listen((_) {}, onError: (_) {})..pause();
    void close() => unawaited(paused.cancel().then((_) {}, onError: (_) {}));
    // A file is reopened from where it is needed: keeping it open would be too
    // much.
    if (res.contentLength >= 0) close();
    return (
      hls: type.contains('mpegurl'),
      dash: type.contains('dash+xml'),
      close: close,
    );
  }

  Future<MediaFacts> _probe(
    String path,
    String input,
    List<String> options, {
    required bool live,
  }) async {
    final now = DateTime.now();
    _facts.removeWhere((_, v) => now.isAfter(v.$2));
    if (_facts[path] case (final known, _)?) return known;
    // Almost always a little is enough; if something is missing, listen longer.
    var facts = await _ask(input, options, live ? 1200000 : 5000000, live);
    if (live && (facts == null || facts.tracks.length < 2)) {
      facts = await _ask(input, options, 6000000, live) ?? facts;
    }
    if (facts == null) {
      throw ConversionException(
        'unreadable',
        tr(
          'The stream cannot be read: it is interrupted, protected or in '
              'an unknown format',
          'Il flusso non si legge: è interrotto, protetto o in un formato '
              'sconosciuto',
        ),
      );
    }
    // A film never changes; a channel may pass to another version, or its
    // broadcaster to another format.
    final keep = live
        ? const Duration(seconds: 30)
        : const Duration(minutes: 10);
    _facts[path] = (facts, now.add(keep));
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

  /// Reads ffprobe's response; `null` if it says nothing.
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
          height: s['height'] as int? ?? 0,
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

  /// Piece [name] of conversion [key]; `null` if there is none. The key, random
  /// and short-lived, serves as permission.
  Future<({List<int> bytes, String type})?> read(
    String key,
    String name,
  ) async {
    final s = _sessions[key];
    final m = _names.firstMatch(name);
    if (s == null || m == null) return null;
    s
      ..touched = DateTime.now()
      ..read = true;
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
      // A film opens from the beginning, not from the last piece ready.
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

  /// The conversion with this key is still there.
  bool has(String key) => _sessions.containsKey(key);

  /// One of the viewers has left: with the last one it closes right away,
  /// because many providers allow a single connection.
  void leave(String key) {
    final s = _sessions[key];
    if (s != null && --s.viewers <= 0) _end(s);
  }

  static const _unread = Duration(seconds: 10);

  void _tend(Timer _) {
    final now = DateTime.now();
    for (final s in _sessions.values.toList()) {
      // Finished but still to be watched: it stays as long as someone asks.
      // Nobody has asked for anything yet: a page closed while it was waiting
      // must not hold the place and the source's connection for long.
      if (now.difference(s.touched) > (s.read ? idle : _unread)) {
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

  /// A film is prepared shortly ahead of the viewer, and what has already gone
  /// by is thrown away: no gigabytes on disk and no processor at full load.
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
    // SIGKILL: it closes a paused process too.
    s.process?.kill(ProcessSignal.sigkill);
    unawaited(_clean(s));
  }

  Future<void> _clean(_Session s) async {
    try {
      await s.process?.exitCode;
      await s.folder.delete(recursive: true);
    } on FileSystemException catch (e) {
      _log(
        tr(
          'Conversion: folder not deleted (${e.osError?.message})',
          'Conversione: cartella non eliminata (${e.osError?.message})',
        ),
      );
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

/// A stream cannot be prepared for the browser. The message is for the viewer
/// and never contains addresses.
final class ConversionException implements Exception {
  const ConversionException(this.code, this.message, {this.official});

  final String code;
  final String message;

  /// Link to the official player, if the channel is on YouTube or Twitch.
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

  /// The same for everyone watching the same live stream with the same kind of
  /// browser.
  final String? share;
  Process? process;
  int? exitCode;
  int viewers = 0;

  /// Last piece asked for.
  int asked = 0;
  bool paused = false;
  DateTime touched = DateTime.now();

  /// The viewer has received something.
  bool read = false;

  bool get over => exitCode != null;
}
