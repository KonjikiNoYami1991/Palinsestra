// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, FileSystemException, InternetAddress;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:storage_core/storage_core.dart';

import 'audio_output.dart';
import 'data_saver.dart';
import 'device_class.dart';
import 'light_master.dart';
import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';
import 'window.dart';

/// [PlaybackEngine] on libmpv (media_kit), with automatic hardware decoding
/// (see [hardwareDecoder]).
final class MediaKitEngine implements PlaybackEngine {
  MediaKitEngine()
    : player = Player(
        configuration: const PlayerConfiguration(
          title: 'Palinsestra',
          // media_kit's own plus `httpproxy`: without it, the https segments of
          // an HLS channel do not go through a proxy, hence not through the VPN
          // either.
          protocolWhitelist: [
            'udp', 'rtp', 'tcp', 'tls', 'data', 'file', 'http', 'https', //
            'crypto', 'httpproxy',
          ],
        ),
      ) {
    controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(hwdec: hardwareDecoder()),
    );
    // When a channel does not open mpv would retry with yt-dlp, if the computer
    // has it: another program, which knows nothing about the VPN.
    unawaited(_set('ytdl', 'no'));
    // media_kit keeps the stream's memory on disk, in a file that grows until
    // the channel changes: with the TV on for hours it is tens of GB.
    unawaited(_set('cache-on-disk', 'no'));
    // Recent mpv versions reject unrecognised certificates: many IPTV sources
    // have expired ones, and until now they could be watched.
    unawaited(_set('tls-verify', 'no'));
    unawaited(_set('demuxer-seekable-cache', 'yes'));
    // Never a limit in seconds: with live TV paused it must keep accumulating
    // (the limit is memory, see [setTimeshift]).
    unawaited(_set('cache-secs', '36000'));
    _log = player.stream.error.listen(_onLog);
    _buffer = player.stream.buffering.listen(_onBuffering);
    _qualities = player.stream.tracks.listen((_) {
      if (_limit != null) unawaited(_fitQuality());
    });
    _audio = player.stream.audioParams.listen((_) => _fitAudio());
    // Speakers connected or disconnected.
    _devices = player.stream.audioDevices.listen((_) => _fitAudio());
    _routes = NetworkOptions.routesChanges.listen((_) => _onRoutes());
  }

  final Player player;
  late final VideoController controller;

  @override
  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final opened = ++_opened;
    _reported = false;
    _paused = false;
    _asked = (url, headers);
    NativeWindow.opened(this, url);
    _choices = null;
    _light = false;
    var media = Media(url, httpHeaders: headers);
    _uri = media.uri;
    _remote = _leaves(url);
    _targets = NetworkOptions.targets;
    _through = NetworkOptions.tunnel?.proxy;
    if (_blocked(url) case final why?) {
      _reported = true;
      _remote = false;
      await player.stop();
      // While it stopped, another channel was chosen.
      if (opened == _opened && !_errors.isClosed) _errors.add(why);
      return;
    }
    await _applyNetwork(url);
    // The quality chosen by hand holds for the previous channel: in this one
    // that track may not exist.
    if (_videoPicked || _fitted) {
      _videoPicked = _fitted = false;
      await _set('vid', 'auto');
      await _set('aid', 'auto');
    }
    // Meanwhile the channel changed, or the VPN was turned on.
    if (opened != _opened) return;
    if (_limit case final max?) {
      // The previous channel keeps playing otherwise, as if nothing happened.
      if (!_buffering.isClosed) _buffering.add(true);
      await player.stop();
      final found = await lightMaster(
        url,
        max,
        headers: headers,
        folder: _folder ??= Directory.systemTemp.createTempSync('palinsestra'),
      );
      if (opened != _opened) return;
      if (found != null) {
        _choices = found.choices;
        _light = found.url != url;
        if (_light) {
          media = Media(found.url, httpHeaders: headers);
          _uri = media.uri;
        }
      }
    }
    await player.open(media);
    if (opened == _opened) _loaded = opened;
  }

  /// The last opening handed over to mpv: until then it still has the stream from
  /// before, perhaps with the same address.
  int _loaded = -1;

  /// What was last asked to be opened, as it was asked.
  (String, Map<String, String>)? _asked;

  /// Qualities of the open stream, if they were read before opening it.
  int? _choices;

  /// libmpv was only given the quality due (see [lightMaster]).
  bool _light = false;

  /// Where the playlists with a single quality go.
  Directory? _folder;

  /// The stream open right now comes from outside the computer.
  bool _remote = false;

  /// On whose behalf it was opened, and the VPN proxy it was due.
  List<String> _targets = const [];
  String? _through;

  /// True if [url] makes traffic leave the computer. A single letter is the
  /// drive of a Windows path.
  static bool _leaves(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url.contains('://');
    if (uri.scheme.length < 2 || uri.isScheme('file')) {
      return uri.path.toLowerCase().contains('.m3u');
    }
    return uri.host != 'localhost' &&
        !(InternetAddress.tryParse(uri.host)?.isLoopback ?? false);
  }

  /// Why [url] cannot be opened while the VPN is blocking (`null` = it can).
  static String? _blocked(String url) {
    final tunnel = NetworkOptions.tunnel;
    if (tunnel == null || !tunnel.block || !_leaves(url)) return null;
    if (tunnel.proxy == null) return EngineNotice.vpnDown;
    return switch (EngineNotice.outsideVpn(tunnel, url)) {
      final scheme? => EngineNotice.notOverVpn(scheme),
      _ => null,
    };
  }

  /// This channel's route has changed (VPN on, off, restarted or another rule):
  /// the previous connection must be dropped at once. Whoever listens to the
  /// errors takes care of reopening the channel.
  void _onRoutes() {
    if (!_remote) return;
    if (NetworkOptions.tunnelFor(_targets)?.proxy == _through) return;
    _remote = false;
    _opened++;
    _reported = true;
    unawaited(player.stop());
    if (!_errors.isClosed) _errors.add(EngineNotice.vpnChanged);
  }

  late final StreamSubscription<NetworkRoutes> _routes;

  /// Network preferences, address by address: whatever is at home (or in the
  /// app itself) does not go through the proxy.
  Future<void> _applyNetwork(String url) async {
    final n = NetworkOptions.current;
    final uri = Uri.tryParse(url);
    // With the VPN always through its proxy, towards home too: an HLS playlist
    // on the NAS can lead to segments elsewhere. The proxy decides what counts
    // as home.
    final proxy = switch (NetworkOptions.tunnel) {
      final t? => _leaves(url) ? t.proxy : null,
      _ => uri == null ? null : n.proxyFor(uri),
    };
    if (proxy != _proxy) {
      _proxy = proxy;
      // Recent mpv versions download with libcurl, which copes better with
      // servers that do not answer (Rai 4). But even with a proxy it asks the
      // home DNS for the site's name: with the VPN it goes back to FFmpeg's
      // network. Earlier mpv versions do not know the option and ignore it.
      await _set('curl-enabled', proxy == null ? 'yes' : 'no');
      await _set('http-proxy', proxy == null ? '' : 'http://$proxy');
    }
    if (n.userAgent != _agent) {
      _agent = n.userAgent;
      await _set('user-agent', n.userAgent);
    }
    if (n.timeout != _timeout) {
      _timeout = n.timeout;
      await _set('network-timeout', '${n.timeout.inSeconds}');
      await _set('curl-connect-timeout', '${n.timeout.inSeconds}');
    }
  }

  String? _proxy;
  String _agent = NetworkOptions.defaultUserAgent;

  /// `null` = never sent: media_kit starts mpv with a wait of its own, 5 seconds.
  Duration? _timeout;

  @override
  Future<void> stop() {
    _opened++;
    _reported = true; // nothing more to wait for
    _asked = null;
    _remote = false;
    NativeWindow.opened(this, null);
    return player.stop();
  }

  late final StreamSubscription<String> _log;
  late final StreamSubscription<bool> _buffer;
  late final StreamSubscription<Tracks> _qualities;
  final _buffering = StreamController<bool>.broadcast();
  String? _uri;
  final _errors = StreamController<String>.broadcast();
  var _opened = 0;
  var _reported = false;

  /// media_kit announces "ready" as soon as it opens, before receiving
  /// anything: a dead channel would seem to have started. Here it is ready only
  /// when the new stream has really begun to flow.
  Future<void> _onBuffering(bool on) async {
    final opened = _opened;
    if (!on) {
      while (_loaded != opened ||
          await _prop('path') != _uri ||
          await _prop('time-pos') == null) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (opened != _opened || _reported || _buffering.isClosed) return;
        if (player.state.buffering) return; // another "ready" will arrive
      }
      if (player.state.buffering) return; // it stopped again meanwhile
    }
    if (opened == _opened && !_buffering.isClosed) _buffering.add(on);
  }

  /// media_kit calls "error" every error line in mpv's log, even harmless ones:
  /// a broken frame at the start of a live stream, a computer without speakers.
  /// An error only counts if mpv has stopped playing.
  Future<void> _onLog(String text) async {
    final opened = _opened;
    void report() {
      if (_reported || opened != _opened || _errors.isClosed) return;
      _reported = true;
      _errors.add(text);
    }

    // The video format is not supported: only the audio would be left.
    if (text.contains('initialize a video decoder')) return report();
    for (final wait in const [200, 800, 2000, 4000]) {
      await Future<void>.delayed(Duration(milliseconds: wait));
      if (opened != _opened || _errors.isClosed) return;
      if (await _prop('idle-active') == 'yes') return report();
    }
  }

  @override
  Future<void> setVolume(double percent) => player.setVolume(percent);

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Stream<bool> get buffering => _buffering.stream;

  @override
  Future<void> setHardwareDecoding(bool enabled) async {
    final native = player.platform;
    if (native is NativePlayer) {
      // Applies from the next stream opened (mpv can also change it on the
      // fly).
      await native.setProperty('hwdec', enabled ? hardwareDecoder() : 'no');
    }
  }

  Future<void> _set(String name, String value) async {
    final native = player.platform;
    if (native is NativePlayer) await native.setProperty(name, value);
  }

  @override
  Future<Uint8List?> screenshot() => player.screenshot(format: 'image/png');

  @override
  Future<void> setBuffer(Duration ahead) async {
    final secs = ahead.inMilliseconds / 1000;
    // Live TV cannot be read ahead: to have a margin, playback waits until it
    // has built up before starting.
    await _set('demuxer-readahead-secs', '$secs');
    await _set('cache-pause-initial', secs > 1 ? 'yes' : 'no');
    await _set('cache-pause-wait', '$secs');
  }

  @override
  Stream<void> get ended => player.stream.completed.where((done) => done);

  @override
  Future<void> setPaused(bool paused) {
    _paused = paused;
    return paused ? player.pause() : player.play();
  }

  bool _paused = false;

  @override
  Future<void> setTimeshift(int megabytes) async {
    // Half for what has already been seen, half for what arrives while paused.
    final half = '${megabytes ~/ 2}MiB';
    await _set('demuxer-max-back-bytes', half);
    await _set('demuxer-max-bytes', half);
  }

  Future<void> _command(List<String> args) async {
    final native = player.platform;
    if (native is NativePlayer) await native.command(args);
  }

  @override
  Future<void> seekBy(Duration delta) =>
      _command(['seek', '${delta.inMilliseconds / 1000}', 'relative+exact']);

  @override
  Future<void> seekTo(Duration position) => player.state.completed
      // Otherwise media_kit would start a finished film again from the beginning.
      ? player.seek(position)
      : _command([
          'seek',
          '${position.inMilliseconds / 1000}',
          'absolute+exact',
        ]);

  LiveEdge _edge = LiveEdge();
  int _edgeOf = -1;

  @override
  Future<Timeline?> timeline() async {
    final opened = _opened;
    final position = double.tryParse(await _prop('time-pos') ?? '');
    if (position == null) return null;
    final duration = double.tryParse(await _prop('duration') ?? '') ?? 0;
    final cache = await _prop('demuxer-cache-state');
    final state = cache == null ? null : jsonDecode(cache);
    final network = await _prop('demuxer-via-network') == 'yes';
    final seekable = await _prop('seekable') == 'yes';
    final partial = await _prop('partially-seekable') == 'yes';
    final hls = (await _prop('file-format') ?? '').contains('hls');
    // Something else was opened meanwhile: these numbers are from before.
    if (opened != _opened) return null;
    if (_edgeOf != opened) {
      _edgeOf = opened;
      _edge = LiveEdge();
    }
    return _edge.read(
      position: position,
      duration: duration,
      cache: state is Map ? state : const {},
      network: network,
      seekable: seekable && !partial,
      partial: partial,
      hls: hls,
    );
  }

  // libavformat demuxer option for HLS: it applies from opening. For the
  // channel already open, switch to the right track.
  @override
  Future<void> setQualityLimit(int? max) async {
    if (max == _limit) return;
    _limit = max;
    await _set('hls-bitrate', DataSaver.rate(max));
    if (_uri == null || _asked == null) return;
    if (!_light) return _fitQuality();
    // The other qualities are not there: a live channel is opened again. A film,
    // or a live channel in pause, would lose its place: from the next time.
    if (_paused) return;
    final opened = _opened, targets = _targets;
    final film =
        await _prop('seekable') == 'yes' &&
        await _prop('partially-seekable') != 'yes';
    final (url, headers) = _asked!;
    if (film || opened != _opened || _paused) return;
    // On behalf of the same channel: its VPN is the one it was opened with.
    await NetworkOptions.via(targets, () => open(url, headers: headers));
  }

  /// Once the lines of every quality are known, moves to the right one: the
  /// bandwidth chosen at opening is only a guess.
  Future<void> _fitQuality() async {
    if (_videoPicked) return;
    final opened = _opened;
    final best = DataSaver.pick([
      for (final t in await tracks())
        if (t.kind == TrackKind.video && t.bitrate != null) t,
    ], _limit);
    if (best == null || best.selected || opened != _opened || _videoPicked) {
      return;
    }
    _fitted = true;
    await player.setVideoTrack(
      player.state.tracks.video.where((t) => t.id == best.id).firstOrNull ??
          VideoTrack.auto(),
    );
    await _followAudio(best.bitrate!);
  }

  /// In HLS every quality has its own audio: keeping the previous one would
  /// download both.
  Future<void> _followAudio(int bitrate) async {
    final list = jsonDecode(await _prop('track-list') ?? '[]');
    if (list is! List) return;
    final audio = [
      for (final t in list)
        if (t is Map && t['type'] == 'audio') t,
    ];
    final now = audio.where((t) => t['selected'] == true).firstOrNull;
    if (now == null || now['hls-bitrate'] == bitrate) return;
    final same = audio
        .where((t) => t['hls-bitrate'] == bitrate && t['lang'] == now['lang'])
        .firstOrNull;
    if (same != null) await _set('aid', '${same['id']}');
  }

  /// Highest quality, in lines: 0 = the lightest, `null` = no limit.
  int? _limit;

  /// Quality chosen by hand.
  bool _videoPicked = false;

  /// Quality chosen by [_fitQuality].
  bool _fitted = false;

  @override
  Future<void> setDeinterlace(bool enabled) =>
      _set('deinterlace', enabled ? 'yes' : 'no');

  // ffmpeg's dynamic normalisation: it works in real time and suits live
  // streams (loudnorm would want the whole piece).
  static const _leveller = 'dynaudnorm=f=250:g=31';

  @override
  Future<void> setVolumeNormalization(bool enabled) async {
    _normalize = enabled;
    await _fitAudio();
  }

  @override
  Future<void> setAudioOutput(
    AudioOutput output, {
    bool passthrough = false,
  }) async {
    if (output != _output) {
      _output = output;
      // The filter goes first: the output would reopen tailored to it.
      _fitting++;
      _filters = '';
      await _set('af', '');
      await _set('audio-channels', output.mpvChannels);
    }
    if (passthrough != _passthrough) {
      _passthrough = passthrough;
      await _set('audio-spdif', passthrough ? passthroughCodecs : '');
      // The decoder already open does not notice: start over.
      final track = await _prop('aid');
      if (_uri != null && track != null && track != 'no') {
        await _set('aid', 'no');
        await _set('aid', track);
      }
    }
    await _fitAudio();
  }

  bool _normalize = false;
  bool _passthrough = false;
  AudioOutput _output = AudioOutput.auto;
  String _filters = '';
  int _fitting = 0;
  late final StreamSubscription<AudioParams> _audio;
  late final StreamSubscription<List<AudioDevice>> _devices;

  /// Chooses the filters for the audio coming in and the speakers available.
  /// Redone when either changes.
  Future<void> _fitAudio() async {
    final turn = ++_fitting;
    String? upmix;
    if (_output.upmixes && _uri != null) {
      // When the channel (or the speakers) changes mpv reopens the output:
      // until then it reports the previous one.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (turn != _fitting) return;
      // The output opens a moment after the first sound.
      for (var i = 0; i < 20; i++) {
        final format = await _prop('audio-params/format');
        final source = int.tryParse(
          await _prop('audio-params/channel-count') ?? '',
        );
        final output =
            _output.channels ??
            int.tryParse(await _prop('audio-out-params/channel-count') ?? '');
        if (turn != _fitting) return;
        if (source == null) break;
        // In automatic mode only WASAPI says how many speakers there really
        // are. On Linux, PulseAudio and PipeWire fill the extra speakers by
        // themselves.
        if (_output == AudioOutput.auto) {
          final driver = await _prop('current-ao');
          if (turn != _fitting) return;
          if (driver != null && driver != 'wasapi') break;
        }
        if (output != null) {
          // Compressed: the AV receiver takes care of it.
          if (format != null && !format.startsWith('spdif')) {
            upmix = upmixFilter(source, output);
          }
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (turn != _fitting) return;
      }
    }
    final wanted = [
      if (_normalize && await hasFilter('dynaudnorm')) 'lavfi=[$_leveller]',
      if (upmix != null && await hasFilter('pan')) 'lavfi=[$upmix]',
    ].join(',');
    if (turn != _fitting || wanted == _filters) return;
    _filters = wanted;
    await _set('af', wanted);
  }

  static final _known = <String, bool>{};

  /// The libmpv for phones and TVs, and that of some Linux systems, lacks some of
  /// ffmpeg's filters. mpv rejects a filter it does not know when it is called by
  /// name: that is how to find out.
  Future<bool> hasFilter(String name) async {
    if (_known[name] case final known?) return known;
    await _set('af', 'lavfi-$name');
    final found = (await _prop('af'))?.contains(name) ?? false;
    await _set('af', _filters);
    return _known[name] = found;
  }

  @override
  Future<List<MediaTrack>> tracks() async {
    final all = player.state.tracks;
    final current = player.state.track;
    // `auto` and `no` are choices of the engine, not tracks of the stream.
    bool real(String id) => id != 'auto' && id != 'no';
    final video = all.video.where((t) => real(t.id)).toList();
    // With "auto" the engine does not say which one it is using: ask mpv.
    final currentVideo = await _prop('vid');
    return [
      for (final t in video)
        MediaTrack(
          kind: TrackKind.video,
          id: t.id,
          title: t.title,
          codec: t.codec,
          height: t.h,
          bitrate: await _hlsBitrate(video.indexOf(t)),
          selected: t.id == currentVideo,
        ),
      for (final t in all.audio.where((t) => real(t.id)))
        MediaTrack(
          kind: TrackKind.audio,
          id: t.id,
          title: t.title,
          language: t.language,
          codec: t.codec,
          selected: t.id == current.audio.id,
        ),
      for (final t in all.subtitle.where((t) => real(t.id)))
        MediaTrack(
          kind: TrackKind.subtitle,
          id: t.id,
          title: t.title,
          language: t.language,
          codec: t.codec,
          selected: t.id == current.subtitle.id,
        ),
    ];
  }

  @override
  Future<void> selectTrack(TrackKind kind, String? id) async {
    final all = player.state.tracks;
    switch (kind) {
      case TrackKind.video:
        _videoPicked = true;
        await player.setVideoTrack(
          all.video.where((t) => t.id == id).firstOrNull ?? VideoTrack.auto(),
        );
      case TrackKind.audio:
        await player.setAudioTrack(
          all.audio.where((t) => t.id == id).firstOrNull ?? AudioTrack.auto(),
        );
      case TrackKind.subtitle:
        await player.setSubtitleTrack(
          all.subtitle.where((t) => t.id == id).firstOrNull ??
              SubtitleTrack.no(),
        );
    }
  }

  @override
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  }) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    await native.setProperty('alang', audio.join(','));
    await native.setProperty('slang', subtitle.join(','));
  }

  Future<String?> _prop(String name) async {
    final native = player.platform;
    if (native is! NativePlayer) return null;
    try {
      final v = await native.getProperty(name);
      return v.isEmpty ? null : v;
    } on Object {
      return null; // property not available for this stream
    }
  }

  /// Declared bandwidth of the [i]-th video track (HLS variants).
  Future<int?> _hlsBitrate(int i) async {
    final list = jsonDecode(await _prop('track-list') ?? '[]');
    if (list is! List) return null;
    final video = [
      for (final t in list)
        if (t is Map && t['type'] == 'video' && t['albumart'] != true) t,
    ];
    final rate = i < video.length ? video[i]['hls-bitrate'] : null;
    return rate is num ? rate.round() : null;
  }

  /// How many qualities the stream offers (`null` = not known yet).
  Future<int?> _countQualities() async {
    final video = [
      for (final t in await tracks())
        if (t.kind == TrackKind.video) t,
    ];
    if (video.isEmpty) return null;
    return math.max(1, video.where((t) => t.bitrate != null).length);
  }

  @override
  Future<StreamStats> stats() async {
    final s = player.state;
    return StreamStats(
      width: s.videoParams.w ?? s.width,
      height: s.videoParams.h ?? s.height,
      fps: double.tryParse(
        await _prop('estimated-vf-fps') ?? await _prop('container-fps') ?? '',
      ),
      // Only in recent libmpv versions; elsewhere it stays unknown.
      videoProfile: await _prop('current-tracks/video/codec-profile'),
      gamma: await _prop('video-params/gamma'),
      pixelFormat:
          await _prop('video-params/hw-pixelformat') ??
          await _prop('video-params/pixelformat'),
      audioLanguage: await _prop('current-tracks/audio/lang'),
      dropped: switch ((
        int.tryParse(await _prop('frame-drop-count') ?? ''),
        int.tryParse(await _prop('decoder-frame-drop-count') ?? ''),
      )) {
        (null, null) => null,
        (final a, final b) => (a ?? 0) + (b ?? 0),
      },
      container: await _prop('file-format'),
      videoCodec: await _prop('video-codec'),
      audioCodec: await _prop('audio-codec-name'),
      audioChannels: s.audioParams.channelCount,
      videoBitrate: double.tryParse(await _prop('video-bitrate') ?? ''),
      audioBitrate:
          s.audioBitrate ?? double.tryParse(await _prop('audio-bitrate') ?? ''),
      buffer: s.buffer > s.position ? s.buffer - s.position : null,
      hwdec: await _prop('hwdec-current'),
      audioOutput: int.tryParse(
        await _prop('audio-out-params/channel-count') ?? '',
      ),
      passthrough:
          (await _prop('audio-out-params/format'))?.startsWith('spdif') ??
          false,
      upmixed: _filters.contains('pan='),
      limit: _limit,
      qualities: _limit == null ? null : _choices ?? await _countQualities(),
    );
  }

  @override
  Future<void> dispose() async {
    NativeWindow.opened(this, null);
    await _audio.cancel();
    await _devices.cancel();
    await _log.cancel();
    await _buffer.cancel();
    await _qualities.cancel();
    await _routes.cancel();
    await _errors.close();
    await _buffering.close();
    await player.dispose();
    try {
      _folder?.deleteSync(recursive: true);
    } on FileSystemException {
      // The system empties its own temporary folder.
    }
  }
}

/// Recognises live streams from mpv's numbers, for one open stream.
///
/// Recent FFmpeg versions declare HLS live streams "seekable" too, with a
/// duration: that of what the site keeps online (three hours for Rai 1). There,
/// however, the duration grows along with what is downloaded, while in a
/// finished video it is fully known from the start.
final class LiveEdge {
  bool _live = false;
  double? _first;

  static Duration _secs(num s) => Duration(milliseconds: (s * 1000).round());

  Timeline? read({
    required double position,
    required double duration,
    required Map<Object?, Object?> cache,
    required bool network,
    required bool seekable,
    required bool partial,
    required bool hls,
  }) {
    var live = _live;
    if (!live && seekable && hls && network && duration > 0) {
      final end = cache['cache-end'];
      // Right after opening it is too early to tell.
      if (end is! num) return null;
      final first = _first ??= duration;
      live = cache['eof-cached'] != true && end >= duration - 1;
      // From here on it stays live, even when going back beyond what is in
      // memory.
      if (live && duration > first + 0.5) _live = true;
    }
    // With a real duration (file, replay) you can go anywhere; in a live stream
    // only within what is still in memory.
    if (duration > 0 && seekable && !live) {
      return Timeline(
        position: _secs(position),
        start: Duration.zero,
        end: _secs(duration),
        live: false,
      );
    }
    if (cache['seekable-ranges'] case final List<Object?> ranges) {
      for (final r in ranges.whereType<Map<Object?, Object?>>()) {
        final (from, to) = (r['start'], r['end']);
        if (from is! num || to is! num) continue;
        if (position < from - 1 || position > to + 5) continue;
        return Timeline(
          position: _secs(position),
          start: _secs(from),
          end: _secs(to),
          live: network || partial,
        );
      }
    }
    return null;
  }
}
