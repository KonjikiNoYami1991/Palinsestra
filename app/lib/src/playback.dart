// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io' show InternetAddress;

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart'
    show NetworkOptions, NetworkTunnel;
import 'package:stream_core/stream_core.dart' show DrmSession, StreamHub;
import 'package:storage_core/language.dart';

import 'audio_output.dart';
import 'drm_engine.dart' show DrmFailure;
import 'media_library.dart' show MediaLibrary;
import 'sleep_timer.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// Playback engine. The real implementation uses libmpv (media_kit); the tests
/// use a fake one.
abstract interface class PlaybackEngine {
  Future<void> open(String url, {Map<String, String> headers});
  Future<void> stop();
  Future<void> setVolume(double percent);

  /// Opening or stream errors (libmpv messages).
  Stream<String> get errors;
  Stream<bool> get buffering;

  /// Statistics of the current stream (diagnostics panel).
  Future<StreamStats> stats();

  /// Automatic hardware decoding (default) or software only, for systems where
  /// the hardware decoder causes trouble.
  Future<void> setHardwareDecoding(bool enabled);

  /// Deinterlacing (for channels broadcast in fields, 576i/1080i).
  Future<void> setDeinterlace(bool enabled);

  /// Levelled volume: no jumps between ads and programmes.
  Future<void> setVolumeNormalization(bool enabled);

  /// How many speakers to send the audio to, and whether to send it still
  /// compressed to the AV receiver.
  Future<void> setAudioOutput(AudioOutput output, {bool passthrough});

  /// How much stream to keep ready ahead of playback (higher = fewer stutters
  /// on shaky networks, but slightly slower channel changes).
  Future<void> setBuffer(Duration ahead);

  /// Highest quality in multi-quality streams, in lines: `null` = no limit, 0 =
  /// the lightest. A quality chosen by hand from the tracks stays.
  Future<void> setQualityLimit(int? max);

  /// The stream has ended (film reached its end, live stream closed by the
  /// source).
  Stream<void> get ended;

  Future<void> setPaused(bool paused);

  /// Memory for pausing and rewinding live TV.
  Future<void> setTimeshift(int megabytes);
  Future<void> seekBy(Duration delta);
  Future<void> seekTo(Duration position);

  /// Where we are and how far we can go (`null` = no seeking).
  Future<Timeline?> timeline();

  /// Current frame as PNG (`null` if there is no video).
  Future<Uint8List?> screenshot();

  /// Audio and subtitle tracks of the current stream.
  Future<List<MediaTrack>> tracks();

  /// Selects a track; [id] `null` = automatic for audio, none for subtitles.
  Future<void> selectTrack(TrackKind kind, String? id);

  /// Preferred languages (ISO 639 codes, in order): they apply to every stream
  /// opened afterwards. Empty lists = the stream's choice.
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  });
  Future<void> dispose();
}

/// Engine that can also open protected channels, with the system's official DRM
/// module.
abstract interface class ProtectedPlayback {
  Future<void> openProtected(DrmSession session);

  /// Where the system can show a channel inside the app only with its own
  /// protection: the stream of [url] made for it. `null` = the usual route.
  Future<DrmSession?> ownStream(String url, {String title});
  Stream<DrmFailure> get failures;

  /// Paused (`true`) or resumed from the player's own controls.
  Stream<bool> get pauses;

  /// The video sits above everything else (system window on Windows): the
  /// controls must go around it.
  ValueListenable<bool> get videoOnTop;

  /// The last channel opened went through it (or through the official player).
  bool get inUse;
}

/// Engine that can show YouTube and Twitch channels with their official player.
/// The stream stays theirs: no recording, tiles, app VPN or audio processing.
/// Errors come from [ProtectedPlayback.failures].
abstract interface class OfficialPlayback {
  Future<void> openOfficial(OfficialVideo video, {String title});

  /// The service's page or app, outside Palinsestra.
  Future<void> openOfficialPage();
}

/// Engine errors due to the VPN, which are handled separately.
abstract final class EngineNotice {
  /// The VPN is on but not there yet: the channel waits.
  static String get vpnDown => tr(
    'The VPN is not ready: the channel is waiting',
    'La VPN non è pronta: il canale aspetta',
  );

  /// The VPN changed while watching: the stream stopped.
  static String get vpnChanged =>
      tr('The VPN has changed', 'La VPN è cambiata');

  /// Protocol of [url] if [tunnel] cannot carry it (`null` = it can, or it is
  /// at home). libmpv goes through a proxy only with HTTP.
  static String? outsideVpn(NetworkTunnel tunnel, String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return '?';
    if (uri.scheme.length < 2 ||
        const {'file', 'http', 'https'}.contains(uri.scheme)) {
      return null;
    }
    final home =
        InternetAddress.tryParse(uri.host) != null && !tunnel.covers(uri.host);
    return home ? null : uri.scheme;
  }

  static String get _protocol => tr(
    'It cannot go through the VPN: it uses ',
    'Non può passare dalla VPN: usa ',
  );
  static String notOverVpn(String scheme) => '$_protocol$scheme://';
}

/// Stretch you can seek in: the whole film, or the part of live TV still in
/// memory.
final class Timeline {
  const Timeline({
    required this.position,
    required this.start,
    required this.end,
    required this.live,
  });

  final Duration position;
  final Duration start;
  final Duration end;
  final bool live;

  /// Delay with respect to live.
  Duration get behind => end - position;

  /// A live stream always has a few seconds already in memory: up to there it
  /// counts as "live".
  static const edge = Duration(seconds: 12);
  bool get atLive => live && behind <= edge;
}

/// Player state for the interface.
enum PlaybackState { idle, opening, playing, failed }

/// Programme taken from the archive.
typedef _Replay = ({String title, DateTime start, DateTime end});

/// What was being watched, and how, when the app left the screen.
typedef _Left = ({
  ChannelNode channel,
  ChannelVariant? variant,
  ChannelNode? previous,
  _Replay? replay,
  Duration? at,
  bool paused,
});

/// Manages what is being watched and **safe failover**: if a variant does not
/// work, it only moves to variants of the same channel
/// (`ChannelNode.failoverCandidates`), never to a different channel.
///
/// If they all fail, it stays on the channel and retries by itself with a
/// growing wait ([retryBackoff]), starting again from the preferred variant:
/// **never automatic zapping**. [retryNow] retries at once.
class PlaybackController extends ChangeNotifier {
  PlaybackController(
    this.engine, {
    this.retryBackoff = const RetryBackoff(
      base: Duration(seconds: 5),
      max: Duration(minutes: 2),
    ),
    this.pluginResolver,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _subs = [
      engine.errors.where((_) => _mine).listen(_onError),
      engine.ended.where((_) => _mine).listen((_) => _onEnded()),
      if (engine case final ProtectedPlayback p) ...[
        p.failures
            .where((_) => _mine)
            .listen(
              (f) => f.closed
                  ? _onClosed(f.message)
                  : _onError(f.message, reason: f.message, retry: f.retry),
            ),
        p.pauses.where((_) => _mine).listen((on) {
          if (on == _paused || on && _state != PlaybackState.playing) return;
          _paused = on;
          _onWaiting(_waiting);
          notifyListeners();
        }),
      ],
      NetworkOptions.routesChanges.listen((_) {
        // Back (or turned off): whoever was waiting starts again at once.
        final tunnel = NetworkOptions.tunnelFor(_variant?.route ?? const []);
        if (tunnel == _seen) return; // someone else's route has changed
        _seen = tunnel;
        final ready = tunnel == null || tunnel.proxy != null;
        if (ready && _state == PlaybackState.failed && _replay == null) {
          unawaited(retryNow());
        }
      }),
      engine.buffering.where((_) => _mine).listen((b) {
        if (_state == PlaybackState.opening && !b) {
          _state = PlaybackState.playing;
          _start?.cancel();
          _start = null;
          _playingSince = _now();
          if (_variant case final v?) {
            if (_replay == null && _official == null) v.playsFreely();
          }
          _backToCut();
          notifyListeners();
        }
        _onWaiting(b);
      }),
    ];
  }

  final PlaybackEngine engine;

  /// Local address of the channel when the app is already receiving it to
  /// record it: a single connection to the source (`null` = none).
  String? Function(ChannelNode channel)? relay;

  /// What to do when a channel does not open in any way (look for a VPN):
  /// returns a message for the user, or `null`.
  Future<String?> Function(ChannelNode channel)? rescue;

  /// Why the server this channel comes from does not pass it on.
  Future<ServerRefusal?> Function(String url) askServer = ServerRefusal.of;

  /// WorldLiveTV link of the same channel in the other playlists of this app. A
  /// Palinsestra server cannot relay protected channels: with the link they
  /// open here, with the system's official module.
  String? Function(ChannelVariant v)? ownLink;

  /// The link to use instead of the server's address, which would be refused.
  String? linkFor(ChannelVariant v) =>
      ServerAdmin.parseStream(v.entry.streamUrl) != null &&
          v.protection == Protection.protected &&
          !ServerLocks.shared.closes(v.entry)
      ? ownLink?.call(v)
      : null;

  /// The link the current opening uses in place of the server's address.
  String? _link;

  /// The server wants its parental control PIN for [url]: asks for it; `true` =
  /// unlocked. Without it (tiles, detached windows) the channel stays closed.
  Future<bool> Function(ChannelNode channel, String url)? askServerPin;

  /// Opening the server was already asked about: once is enough.
  int _asked = -1;

  /// Which way the last opening went.
  NetworkTunnel? _through;

  /// The last route of this channel announced by the network.
  NetworkTunnel? _seen;

  final DateTime Function() _now;

  /// Start of the stretch played without stopping (`null` = none yet).
  DateTime? _playingSince;

  /// It has been playing for a while: the attempts start again from zero, and if
  /// it drops later the variants already discarded are tried again too. Not at
  /// the first frame: some sources give a two-second notice and close.
  bool _settle() {
    final since = _playingSince;
    if (since == null || _now().difference(since) < steady) return false;
    _failures = 0;
    _tried
      ..clear()
      ..addAll({?_variant?.key});
    return true;
  }

  static const steady = Duration(seconds: 20);

  /// The opening handed over to the engine. Until it is the current one, what
  /// the engine says concerns the channel just left.
  int _given = -1;
  bool get _mine => _given == _openSeq;

  /// It went to libmpv, not to the protected player.
  bool _clear = true;

  void _handOver({bool clear = true}) {
    _given = _openSeq;
    _clear = clear;
    _start?.cancel();
    _start = null;
    if (clear && _another != null) _countStart(_openSeq);
  }

  /// The next version to try of this channel.
  ChannelVariant? get _another {
    final v = _variant;
    if (v == null || _replay != null) return null;
    return _channel
        ?.failoverCandidates(v)
        .where((c) => !_tried.contains(c.key))
        .firstOrNull;
  }

  Timer? _start;

  /// A source that answers and then sends nothing: with another version of the
  /// channel to try, the engine's whole wait is too long.
  void _countStart(int seq) {
    _start = Timer(_stallLimit, () async {
      final end = (await engine.timeline())?.end;
      if (seq != _openSeq || _state != PlaybackState.opening) return;
      // A large reserve is filling up.
      if (end != null && end > Duration.zero) return _countStart(seq);
      if (_another == null) return;
      unawaited(engine.stop());
      _onError(
        tr('no data', 'nessun dato'),
        reason: tr('The source does not answer', 'La sorgente non risponde'),
      );
    });
  }

  /// The picture has been still for a moment: nothing arrives from the source.
  bool get stalled => _stalled;
  bool _stalled = false;
  bool _waiting = false;
  Timer? _stall;

  static const stallNotice = Duration(milliseconds: 1500);

  /// A live channel that receives nothing for this long is opened again. The
  /// protected player already insists by itself: it is given more time.
  Duration get _stallLimit {
    final chosen = NetworkOptions.current.timeout;
    const most = Duration(seconds: 12);
    return _clear
        ? (chosen < most ? chosen : most)
        : const Duration(seconds: 30);
  }

  /// The engine starts ([on]) or stops waiting for data.
  void _onWaiting(bool on) {
    _waiting = on;
    final still =
        on &&
        !_paused &&
        !_ended &&
        _official == null &&
        _state == PlaybackState.playing;
    if (still == (_stall != null)) return;
    _stall?.cancel();
    _stall = null;
    if (still) {
      // Moving along the stream stops it for an instant too.
      _stall = Timer(stallNotice, () {
        _stalled = true;
        if (!_settle()) _playingSince = null;
        notifyListeners();
        unawaited(_countStall(_stallLimit - stallNotice));
      });
    } else if (_stalled) {
      _stalled = false;
      _playingSince ??= _now();
      notifyListeners();
    }
  }

  Future<void> _countStall(Duration wait) async {
    final v = _variant;
    // A film or a replay has an end: there it is the engine that says so.
    if (v == null || _replay != null || StreamHub.isFile(v)) return;
    final stall = _stall;
    final before = (await engine.timeline())?.end;
    if (!identical(stall, _stall)) return;
    late final Timer timer;
    _stall = timer = Timer(wait, () async {
      final now = (await engine.timeline())?.end;
      if (!identical(timer, _stall)) return;
      // A large reserve takes its time to fill up: something is arriving.
      if (_clear && before != null && now != null && now > before) {
        return _countStall(_stallLimit);
      }
      if (_settle()) return _open(v);
      // It could start again by itself under the error.
      if (_clear) unawaited(engine.stop());
      _onError(
        tr('no more data', 'niente più dati'),
        reason: tr(
          'The source has stopped sending the channel',
          'La sorgente ha smesso di mandare il canale',
        ),
      );
    });
  }

  /// A film or a replay has come to its end: the last frame stays there.
  bool get ended => _ended;
  bool _ended = false;

  /// Nothing to keep an eye on any more: another opening, an error, a stop.
  void _calm() {
    _stall?.cancel();
    _stall = null;
    _start?.cancel();
    _start = null;
    _stalled = _waiting = _ended = false;
    _playingSince = null;
  }

  bool _paused = false;

  /// Paused (live TV meanwhile accumulates in memory).
  bool get paused => _paused;

  Future<void> setPaused(bool on) async {
    if (_channel == null || on == _paused) return;
    if (_ended) return watchAgain();
    _paused = on;
    _onWaiting(_waiting);
    notifyListeners();
    await engine.setPaused(on);
  }

  /// Goes to [position]; from the end of a film it also starts playing again.
  Future<void> seekTo(Duration position) async {
    final over = _ended;
    await engine.seekTo(position.isNegative ? Duration.zero : position);
    if (!over || !_ended) return;
    _ended = false;
    notifyListeners();
    await engine.setPaused(false);
  }

  /// Moves by [delta], without leaving what is available.
  Future<void> seekBy(Duration delta) async {
    final t = await engine.timeline();
    if (t == null) return;
    if (_ended) {
      if (delta.isNegative) await seekTo(t.position + delta);
    } else if (t.live &&
        t.position + delta >= t.end - const Duration(seconds: 2)) {
      await goLive();
    } else if (t.position + delta <= t.start) {
      await engine.seekTo(t.start);
    } else {
      await engine.seekBy(delta);
    }
  }

  /// Back to live (and unpauses).
  Future<void> goLive() async {
    await setPaused(false);
    final t = await engine.timeline();
    if (t == null || !t.live || t.atLive) return;
    // A piece of an HLS live stream often lasts 10 seconds: closer to the edge
    // it would stall waiting for the next one.
    final target = t.end - const Duration(seconds: 10);
    await engine.seekTo(target < t.start ? t.start : target);
  }

  /// Resolves `plugin://` links (WorldLiveTV sidecar); `null` = not available,
  /// and those channels say so instead of trying to open.
  final PluginResolver? pluginResolver;

  /// Grows at every opening: a slow resolution that arrives after a channel
  /// change is discarded.
  int _openSeq = 0;

  /// Grows at every choice of the user: a [gate] slow to answer (a server, a
  /// PIN being typed) does not bring back a channel already left.
  int _request = 0;

  /// Wait between one round of attempts and the next.
  final RetryBackoff retryBackoff;
  late final List<StreamSubscription<Object?>> _subs;

  /// Stream statistics panel on or off (`I` key).
  final showStats = ValueNotifier<bool>(false);

  /// Real address of an already resolved `plugin://` channel (`null` = none).
  /// It may contain secrets: it is only shown in `channel_link_dialog.dart`.
  String? get resolvedUrl => _resolvedUrl;
  String? _resolvedUrl;

  /// How long the information bar stays visible after a channel change or a
  /// mouse movement (`null` = always visible).
  Duration? infoBarTimeout = const Duration(seconds: 5);

  /// Requests to show the information bar (Info key).
  final infoRequests = ValueNotifier<int>(0);

  void showInfo() => infoRequests.value++;

  /// Requests to show or hide it (O key).
  final infoToggles = ValueNotifier<int>(0);

  void toggleInfo() => infoToggles.value++;

  /// If present, it can satisfy a request for a channel by itself (it is
  /// already open in a tile): `true` = done.
  bool Function(ChannelNode channel)? divert;

  /// Message when a channel does not open and retrying would do harm (the
  /// source gives no more connections); `null` = retry as always.
  String? Function(ChannelVariant variant)? refusal;

  /// Also stops what runs alongside (tiles): for the sleep timer and the other
  /// automatic stops.
  Future<void> Function()? stopOthers;

  Future<void> stopAll() async {
    await stopOthers?.call();
    await stop();
  }

  static final _never = ValueNotifier<bool>(false);

  /// See [ProtectedPlayback.videoOnTop].
  ValueListenable<bool> get videoOnTop => switch (engine) {
    final ProtectedPlayback p => p.videoOnTop,
    _ => _never,
  };

  /// Picture fit (`R` key to move to the next).
  final aspect = ValueNotifier<VideoAspect>(VideoAspect.auto);

  void cycleAspect() => aspect.value =
      VideoAspect.values[(aspect.value.index + 1) % VideoAspect.values.length];

  /// Sleep timer tied to this player.
  late final SleepTimer sleepTimer = SleepTimer(this);

  /// "Are you still watching?" (off until the settings turn it on).
  late final IdleCheck idleCheck = IdleCheck(this);
  Timer? _retry;
  int _failures = 0;
  DateTime? _retryAt;
  DateTime? _failoverAt;

  ChannelNode? _channel;
  ChannelVariant? _variant;
  final _tried = <VariantKey>{};
  PlaybackState _state = PlaybackState.idle;
  String? _message;
  double _volume = 100;

  ChannelNode? _previous;

  ChannelNode? get channel => _channel;

  /// Channel watched before the current one ("last channel").
  ChannelNode? get previous => _previous;
  ChannelVariant? get variant => _variant;

  /// Programme being replayed from the archive (`null` = live).
  String? get replayTitle => _replay?.title;
  _Replay? _replay;

  /// First variant of [channel] that declares catch-up, with its information
  /// (`null` = the channel cannot be replayed).
  static (ChannelVariant, CatchupInfo)? replayVariant(ChannelNode channel) {
    for (final v in channel.variants) {
      final info = catchupOf(v.entry, header: v.playlistDefaults);
      if (info != null) return (v, info);
    }
    return null;
  }

  /// Replays from the archive the programme [title] from [start] to [end] (the
  /// one on air too, "from the beginning"). No failover or retries: if the
  /// archive does not answer it just says so. `false` = the channel has no
  /// catch-up or the gate (PIN) said no.
  Future<bool> playReplay(
    ChannelNode channel, {
    required String title,
    required DateTime start,
    required DateTime end,
    DateTime? now,
  }) async {
    final found = replayVariant(channel);
    if (found == null) return false;
    final (v, info) = found;
    final url = catchupUrl(
      v.entry,
      info,
      start: start,
      end: end,
      now: now ?? DateTime.now(),
    );
    if (url == null) return false;
    final check = gate, request = ++_request;
    if (check != null && _channel?.key != channel.key) {
      if (!await check(channel) || request != _request) return false;
    }
    _cancelRetry();
    if (_channel case final old? when old.key != channel.key) _previous = old;
    _channel = channel;
    _variant = v;
    _tried.clear();
    _failures = 0;
    _failoverAt = null;
    _message = null;
    _replay = (title: title, start: start, end: end);
    _official = null;
    _calm();
    _state = PlaybackState.opening;
    _openSeq++;
    _paused = false;
    notifyListeners();
    final open = ServerLocks.shared.urlFor(url);
    await NetworkOptions.via(
      v.route,
      () => switch (v.drm) {
        final drm? => _openProtected(open, headersOf(v), drm),
        _ => _openClear(open, headersOf(v)),
      },
    );
    return true;
  }

  PlaybackState get state => _state;

  /// Last message for the user (error or failover), without credentials.
  String? get message => _message;
  double get volume => _volume;

  /// When the next automatic attempt will start (`null`: none).
  DateTime? get retryAt => _retryAt;

  /// Failed rounds of attempts in a row on the current channel.
  int get failures => _settle() ? 0 : _failures;

  /// Last switch to another variant of the same channel (`null` if the one
  /// chosen at the start is still being watched).
  DateTime? get failoverAt => _failoverAt;

  /// Check before watching a channel (e.g. parental control PIN): `false` = it
  /// is not watched and the previous one stays.
  Future<bool> Function(ChannelNode channel)? gate;

  /// Asks whether it is all right to use the YouTube or Twitch player, with its
  /// terms (the first time). Without it, those channels do not open: this
  /// happens in tiles and detached windows.
  Future<bool> Function(OfficialVideo video)? askOfficial;

  /// YouTube or Twitch channel being watched: the official player is in charge.
  OfficialVideo? get official => _official;
  OfficialVideo? _official;

  /// The player of protected channels (or of YouTube and Twitch) is in charge,
  /// even if the channel only turned out to be such when opened.
  bool get inOtherPlayer => switch (engine) {
    final ProtectedPlayback p => p.inUse,
    _ => false,
  };

  /// Opens the channel of [official] outside the app.
  Future<void> openOfficialPage() async {
    if (engine case final OfficialPlayback p when _official != null) {
      await p.openOfficialPage();
    }
  }

  /// Watches [channel], from the preferred variant (or from [variant]).
  Future<void> play(ChannelNode channel, {ChannelVariant? variant}) async {
    if (variant == null && (divert?.call(channel) ?? false)) return;
    final check = gate, request = ++_request;
    if (check != null && _channel?.key != channel.key) {
      if (!await check(channel) || request != _request) return;
    }
    _cancelRetry();
    if (_channel case final old? when old.key != channel.key) _previous = old;
    _channel = channel;
    _tried.clear();
    _message = null;
    _failures = 0;
    _failoverAt = null;
    _replay = null;
    _byHand = variant != null;
    await _open(variant ?? _first(channel));
  }

  /// Data saving in force: highest quality in lines, 0 = the lightest, `null` =
  /// off.
  int? Function()? saving;

  /// The variant was asked for by name.
  bool _byHand = false;

  ChannelVariant _first(ChannelNode channel) => switch (saving?.call()) {
    final max? => channel.lightest(max),
    _ => channel.primary,
  };

  /// Data saving has changed: if another version of the channel is due, it moves
  /// to that one.
  void savingChanged() {
    final c = _channel, v = _variant;
    // In pause it would lose its place and start playing: from the next time.
    if (c == null || v == null || _byHand || _paused) return;
    if (_replay != null || _official != null) return;
    if (_state != PlaybackState.playing && _state != PlaybackState.opening) {
      return;
    }
    if (_first(c).key != v.key) unawaited(play(c));
  }

  /// Position of the variant being watched among the channel's (`null` = there
  /// is no choice).
  int? get variantIndex {
    final c = _channel, v = _variant;
    if (c == null || v == null || c.isFlat) return null;
    final i = c.variants.indexWhere((x) => x.key == v.key);
    return i < 0 ? null : i;
  }

  /// Next (+1) or previous (−1) variant of the same channel, going round.
  Future<void> stepVariant(int delta) async {
    final i = variantIndex, c = _channel;
    if (i == null || c == null) return;
    await play(c, variant: c.variants[(i + delta) % c.variants.length]);
  }

  /// A film that ends stops there. Live TV does not end: if the source closes
  /// it reopens at once, or as after an error if it had only just started.
  void _onEnded() {
    final v = _variant;
    if (v == null || _state != PlaybackState.playing) return;
    if (_replay != null || StreamHub.isFile(v)) {
      unawaited(_onFileEnded(v));
    } else if (_settle()) {
      unawaited(_open(v));
    } else {
      _onError(
        tr('end of the stream', 'fine del flusso'),
        reason: tr(
          'The source closed the stream',
          'La sorgente ha chiuso il flusso',
        ),
      );
    }
  }

  /// Where the connection dropped, in which film or replay.
  ({ChannelKey channel, _Replay? replay, Duration at})? _cut;

  /// Once it opens again it has to go back there.
  bool _goBack = false;

  /// A film or a replay: really over, or cut by the network before its end?
  Future<void> _onFileEnded(ChannelVariant v) async {
    final seq = _openSeq;
    final t = await engine.timeline();
    if (seq != _openSeq || _state != PlaybackState.playing) return;
    const much = Duration(seconds: 30);
    final url = v.entry.streamUrl;
    final left = t == null || t.live ? Duration.zero : t.end - t.position;
    if (t == null ||
        left <= much ||
        left <= t.end * 0.05 ||
        // On this computer there is no network to drop: it is cut short.
        _replay == null && (!url.contains('://') || url.startsWith('file:'))) {
      _onWaiting(false);
      _ended = true;
      showInfo();
      notifyListeners();
      return;
    }
    if (MediaLibrary.isMedia(_channel)) {
      // The library resumes its films by itself, or calls [dropped].
      await Future<void>.delayed(const Duration(seconds: 1));
      if (seq == _openSeq && _state == PlaybackState.playing) dropped();
      return;
    }
    final last = _cut;
    _cut = (channel: _channel!.key, replay: _replay, at: t.position);
    _goBack = true;
    if (last != null && (last.at - t.position).abs() < much) {
      dropped();
    } else {
      await _again();
    }
  }

  /// A film or a replay dropped again where it had already been reopened:
  /// [retryNow] starts again from there.
  void dropped() => _fail(
    tr(
      'The connection dropped. “Try again” resumes from here',
      'La connessione è caduta. «Riprova» riparte da qui',
    ),
  );

  void _backToCut() {
    final cut = _cut;
    if (cut == null) return;
    if (cut.channel != _channel?.key || cut.replay != _replay) {
      _cut = null;
    } else if (_goBack) {
      // Something already seen, to pick up the thread.
      final at = cut.at - const Duration(seconds: 3);
      unawaited(engine.seekTo(at.isNegative ? Duration.zero : at));
    }
    _goBack = false;
  }

  /// From the beginning, once it is over.
  Future<void> watchAgain() {
    _cut = null;
    return _again();
  }

  /// The film or the replay that was there, opened anew.
  Future<void> _again() async {
    final channel = _channel;
    if (_replay case (:final title, :final start, :final end)
        when channel != null) {
      await playReplay(channel, title: title, start: start, end: end);
    } else {
      await reopen();
    }
  }

  /// Reopens the current channel without changing variant (e.g. to go through
  /// [relay] when a recording starts).
  Future<void> reopen() async {
    if (_variant case final v? when _replay == null) {
      _tried.clear();
      _cancelRetry();
      await _open(v);
    }
  }

  /// Retries the current channel at once, from the preferred variant; of an
  /// archive, the same programme.
  Future<void> retryNow() async {
    final channel = _channel;
    if (channel == null) return;
    if (_replay != null) return _again();
    _cancelRetry();
    _tried.clear();
    _message = null;
    _failoverAt = null;
    _byHand = false;
    await _open(_first(channel));
  }

  /// What [suspend] stopped, until it plays again.
  _Left? _left;

  /// Stops because nobody can see it: [resume] goes on from here.
  /// [position] `false`: someone else remembers the point reached. [paused]: in
  /// place of the current state.
  Future<void> suspend({bool position = true, bool? paused}) async {
    final channel = _channel, before = _left;
    _Left? left;
    if (channel != null &&
        before?.channel.key == channel.key &&
        _state != PlaybackState.playing) {
      left = before; // it was still coming back from last time
    } else if (channel != null) {
      final variant = _byHand ? _variant : null, previous = _previous;
      final stopped = paused ?? _paused;
      var replay = _replay;
      final line = position ? await engine.timeline() : null;
      var at = line == null || line.live ? null : line.position;
      if (replay != null && at == null && line != null) {
        // This archive cannot be moved along: it is asked from there.
        final from = replay.start.add(line.position);
        if (from.isBefore(replay.end)) {
          replay = (title: replay.title, start: from, end: replay.end);
        }
      }
      left = (
        channel: channel,
        variant: variant,
        previous: previous,
        replay: replay,
        at: at,
        paused: stopped,
      );
    }
    await stop();
    _left = left;
  }

  /// Picks up what [suspend] stopped.
  Future<void> resume() async {
    final left = _left;
    if (left == null || _channel != null) return;
    if (left.replay case (:final title, :final start, :final end)) {
      await playReplay(left.channel, title: title, start: start, end: end);
    } else {
      await play(left.channel, variant: left.variant);
    }
    if (_channel?.key != left.channel.key) return; // the PIN, for instance
    _previous = left.previous;
    // Only a stream that has started can be moved or paused.
    void ready() {
      final mine = identical(_left, left);
      final same =
          mine && _channel?.key == left.channel.key && _replay == left.replay;
      if (same && _state != PlaybackState.playing) return;
      removeListener(ready);
      if (mine) _left = null;
      if (!same) return;
      if (left.at case final at?) unawaited(engine.seekTo(at));
      if (left.paused) unawaited(setPaused(true));
    }

    addListener(ready);
    ready();
  }

  Future<void> stop() async {
    _left = null;
    _cancelRetry();
    _calm();
    _cut = null;
    _request++;
    // A resolution still in progress reopens nothing.
    final seq = ++_openSeq;
    // So ⏯ and "last channel" resume exactly the one that was stopped.
    if (_channel case final c?) _previous = c;
    _failures = 0;
    _failoverAt = null;
    await engine.stop();
    // Another channel was chosen while stopping: that one is in charge now.
    if (seq != _openSeq) return;
    _channel = null;
    _variant = null;
    _official = null;
    _replay = null;
    _state = PlaybackState.idle;
    _message = null;
    _paused = false;
    notifyListeners();
  }

  Future<void> setVolume(double percent) async {
    _volume = percent.clamp(0, 100).toDouble();
    _unmuted = null;
    await engine.setVolume(_volume);
    notifyListeners();
  }

  /// Swaps what is being watched with [other]; the caller has already swapped
  /// the real engines, so the streams are not interrupted. Volume, keys and
  /// preferences stay with each.
  void exchangeWith(PlaybackController other) {
    final tried = {..._tried};
    _tried
      ..clear()
      ..addAll(other._tried);
    other._tried
      ..clear()
      ..addAll(tried);
    final (
      channel,
      variant,
      state,
      message,
      replay,
      paused,
      failures,
      failoverAt,
      playingSince,
      through,
      seen,
      resolvedUrl,
      link,
    ) = (
      _channel,
      _variant,
      _state,
      _message,
      _replay,
      _paused,
      _failures,
      _failoverAt,
      _playingSince,
      _through,
      _seen,
      _resolvedUrl,
      _link,
    );
    final byHand = _byHand;
    _byHand = other._byHand;
    other._byHand = byHand;
    _channel = other._channel;
    other._channel = channel;
    _variant = other._variant;
    other._variant = variant;
    _state = other._state;
    other._state = state;
    _message = other._message;
    other._message = message;
    _replay = other._replay;
    other._replay = replay;
    _paused = other._paused;
    other._paused = paused;
    _failures = other._failures;
    other._failures = failures;
    _failoverAt = other._failoverAt;
    other._failoverAt = failoverAt;
    _playingSince = other._playingSince;
    other._playingSince = playingSince;
    _through = other._through;
    other._through = through;
    _seen = other._seen;
    other._seen = seen;
    _resolvedUrl = other._resolvedUrl;
    other._resolvedUrl = resolvedUrl;
    _link = other._link;
    other._link = link;
    final (ended, waiting, cut, goBack, clear, mine) = (
      _ended,
      _waiting,
      _cut,
      _goBack,
      _clear,
      _mine,
    );
    _ended = other._ended;
    other._ended = ended;
    _waiting = other._waiting;
    other._waiting = waiting;
    _cut = other._cut;
    other._cut = cut;
    _goBack = other._goBack;
    other._goBack = goBack;
    _clear = other._clear;
    other._clear = clear;
    final given = {this: other._mine, other: mine};
    for (final p in [this, other]) {
      // Whatever was halfway was talking to the previous engine.
      p._openSeq++;
      p._request++;
      p._given = given[p]! ? p._openSeq : -1;
      p._stall?.cancel();
      p._stall = null;
      p._start?.cancel();
      p._start = null;
      p._stalled = false;
      p._onWaiting(p._waiting);
      p._cancelRetry();
      unawaited(p.engine.setVolume(p._volume));
      p.notifyListeners();
    }
    for (final p in [this, other]) {
      if (p._state == PlaybackState.opening) {
        if (p._variant case final v? when p._replay == null) {
          unawaited(p._open(v));
        }
      }
    }
  }

  /// Keeps [channel] stopped with [message], without opening it.
  void hold(ChannelNode channel, String message) {
    _openSeq++;
    _request++;
    _cancelRetry();
    _channel = channel;
    _variant = channel.primary;
    _tried.clear();
    _replay = null;
    _official = null;
    unawaited(engine.stop());
    _fail(message);
  }

  /// Volume to restore when unmuting (`null` = audio on).
  double? _unmuted;

  bool get muted => _unmuted != null;

  /// Up/down by [delta] points (wheel, volume keys); it unmutes.
  Future<void> changeVolume(double delta) =>
      setVolume((_unmuted ?? _volume) + delta);

  /// Mute, and back to the previous volume.
  Future<void> toggleMute() async {
    if (_unmuted case final v?) {
      await setVolume(v);
    } else {
      final before = _volume;
      await setVolume(0);
      // Going from mute back to zero volume leads nowhere: start again from 50.
      _unmuted = before > 0 ? before : 50;
      notifyListeners();
    }
  }

  /// From the channel's VPN, if it has one.
  Future<void> _open(ChannelVariant v, {bool own = true, String? link}) =>
      NetworkOptions.via(v.route, () async {
        final seq = _openSeq + 1;
        try {
          await _openRouted(v, own: own, link: link);
        } on Object catch (e) {
          // Whatever it is, the channel must not stay on "opening" for ever.
          if (seq == _openSeq && !_disposed) _onError('$e');
        }
      });

  Future<void> _openClear(String url, Map<String, String> headers) {
    if (NetworkOptions.tunnel case final t? when !t.block) {
      if (EngineNotice.outsideVpn(t, url) case final scheme?) {
        _message = tr(
          '$scheme:// channels cannot go through the VPN: this one uses '
              'the normal network',
          'I canali $scheme:// non possono passare dalla VPN: questo usa la '
              'rete normale',
        );
        notifyListeners();
      }
    }
    _handOver();
    return engine.open(url, headers: headers);
  }

  /// [own]: try first the stream made for this system, if there is one.
  /// [link]: WorldLiveTV link to open in place of the server's address.
  Future<void> _openRouted(
    ChannelVariant v, {
    bool own = true,
    String? link,
  }) async {
    _through = _seen = NetworkOptions.tunnel;
    _calm();
    _variant = v;
    _tried.add(v.key);
    final seq = ++_openSeq;
    _link = link ??= linkFor(v);
    // Opening a stream always unpauses.
    _paused = false;
    _official = null;
    // After a problem, go straight to the source.
    final local = _tried.length == 1 && _channel != null
        ? relay?.call(_channel!)
        : null;
    if (local != null) {
      _state = PlaybackState.opening;
      notifyListeners();
      _handOver();
      await engine.open(local);
      return;
    }
    _resolvedUrl = null;
    var url = link ?? ServerLocks.shared.urlFor(v.entry.streamUrl);
    var headers = link == null ? headersOf(v) : <String, String>{};
    var drm = v.drm;
    if (OfficialVideo.of(url) case final video?) {
      return _openOfficial(video, seq);
    }
    if (url.toLowerCase().startsWith('plugin://')) {
      if (own) {
        if (engine case final ProtectedPlayback p) {
          _state = PlaybackState.opening;
          notifyListeners();
          final session = await p.ownStream(url, title: _channel?.name ?? '');
          if (seq != _openSeq) return; // the channel changed meanwhile
          if (session != null) {
            _resolvedUrl = session.url;
            ProtectionMemory.current.learn(url, protected: true);
            _handOver(clear: false);
            return p.openProtected(
              session.withOtherwise(() {
                if (seq != _openSeq) return;
                unawaited(_open(v, own: false, link: link));
              }),
            );
          }
        }
      }
      // WorldLiveTV/Kodi playlists have no direct addresses.
      final resolver = pluginResolver;
      if (resolver == null || !resolver.handles(url)) {
        _fail(
          resolver == null
              ? tr(
                  'The WorldLiveTV channel component is missing here: run the Palinsestra '
                      'install command again',
                  'Qui manca il componente dei canali WorldLiveTV: rilancia il '
                      'comando d\'installazione di Palinsestra',
                )
              : tr(
                  'plugin:// link not supported (WorldLiveTV only)',
                  'Link plugin:// non supportato (solo WorldLiveTV)',
                ),
        );
        return;
      }
      _state = PlaybackState.opening;
      notifyListeners();
      final ResolvedStream stream;
      try {
        stream = await resolver.resolve(url);
      } on WltvException catch (e) {
        if (seq != _openSeq) return; // the channel changed meanwhile
        _onError(e.message, reason: e.message, retry: e.transient);
        return;
      }
      if (seq != _openSeq) return;
      drm = stream.drm ?? drm;
      url = stream.url;
      if (OfficialVideo.of(url) case final video?) {
        _resolvedUrl = '${video.page}';
        return _openOfficial(video, seq);
      }
      _resolvedUrl = url;
      // The broadcaster's headers are the most specific and win.
      for (final MapEntry(:key, :value) in stream.headers.entries) {
        headers.removeWhere((k, _) => k.toLowerCase() == key.toLowerCase());
        headers[key] = value;
      }
    } else {
      _state = PlaybackState.opening;
      notifyListeners();
    }
    if (drm != null) {
      await _openProtected(url, headers, drm);
    } else {
      await _openClear(url, headers);
    }
  }

  Future<void> _openOfficial(OfficialVideo video, int seq) async {
    final player = engine, ask = askOfficial, name = video.service.label;
    final tunnel = NetworkOptions.tunnel;
    final reason = player is! OfficialPlayback || ask == null
        ? tr(
            '$name channels can only be watched in the main player',
            'I canali di $name si vedono solo nel lettore principale',
          )
        : tunnel != null && tunnel.block
        // The block promises that nothing gets out without the VPN.
        ? tr(
            'The $name player does not go through the VPN, and for this channel '
                'you chose not to go out without it',
            'Il lettore di $name non passa dalla VPN, e per questo canale hai '
                'scelto di non uscire senza',
          )
        : null;
    if (reason != null) {
      _onError(reason, reason: reason, retry: false);
      return;
    }
    if (!await ask!(video)) {
      if (seq != _openSeq) return;
      await engine.stop();
      if (seq == _openSeq) {
        _fail(
          tr(
            'This channel can only be watched with the $name player',
            'Questo canale si guarda solo col lettore di $name',
          ),
        );
      }
      return;
    }
    if (seq != _openSeq) return;
    _official = video;
    _state = PlaybackState.opening;
    if (tunnel != null) {
      _message = tr(
        'The $name player does not go through the VPN: it uses the normal '
            'network',
        'Il lettore di $name non passa dalla VPN: usa la rete normale',
      );
    }
    notifyListeners();
    _handOver(clear: false);
    await (player as OfficialPlayback).openOfficial(
      video,
      title: _channel?.name ?? '',
    );
  }

  /// libmpv does not handle DRM: the other engine is needed, if there is one.
  /// Protection is never circumvented: where it cannot be done, the app says
  /// so.
  Future<void> _openProtected(
    String url,
    Map<String, String> headers,
    DrmInfo drm,
  ) async {
    final player = engine;
    final reason = drm.configs.isEmpty
        ? tr(
            'Channel protected by a DRM the app does not know (${drm.label})',
            'Canale protetto da un DRM che l\'app non conosce (${drm.label})',
          )
        : drm.manifest == 'smooth'
        ? tr(
            'Protected channel in SmoothStreaming format: not supported',
            'Canale protetto in formato SmoothStreaming: non gestito',
          )
        : player is! ProtectedPlayback
        ? tr(
            'DRM-protected channel (${drm.label}): it can only be watched '
                'in the main player',
            'Canale protetto da DRM (${drm.label}): si vede solo nel lettore '
                'principale',
          )
        : null;
    if (reason != null) {
      _onError(reason, reason: reason, retry: false);
      return;
    }
    _handOver(clear: false);
    await (player as ProtectedPlayback).openProtected(
      DrmSession(
        url: url,
        headers: headers,
        drm: drm,
        title: _channel?.name ?? '',
      ),
    );
  }

  /// The user closed the channel's window: neither another variant nor another
  /// attempt opens it again. A reason already shown stays.
  void _onClosed(String message) {
    if (_state == PlaybackState.failed && _retry == null) return;
    _cancelRetry();
    _fail(message);
  }

  /// [reason]: cause to show to the user (otherwise a generic message, because
  /// libmpv errors are technical). [retry] `false`: trying again is pointless
  /// (e.g. DRM), so no automatic attempts.
  void _onError(String error, {String? reason, bool retry = true}) {
    final channel = _channel, current = _variant;
    if (channel == null || current == null) return;
    _settle();
    if (error == EngineNotice.vpnChanged) {
      if (_replay != null) {
        _fail(
          tr(
            'The VPN has changed: start the programme again',
            'La VPN è cambiata: fai ripartire il programma',
          ),
        );
      } else {
        _cancelRetry();
        _tried.clear();
        unawaited(_open(current));
      }
      return;
    }
    final waiting = error == EngineNotice.vpnDown;
    if (waiting) {
      reason = error;
    } else if (error.startsWith(EngineNotice._protocol)) {
      (reason, retry) = (error, false);
    }
    if (_replay != null) {
      // The other variants do not have the same archive: better to say so.
      _fail(
        reason ??
            tr(
              'Catch-up not available: the channel archive does not answer',
              'Replay non disponibile: l\'archivio del canale non risponde',
            ),
      );
      return;
    }
    if (!waiting && reason == null && retry && _official == null) {
      // More errors can arrive for the same opening.
      if (_asked == _openSeq && _asking) return;
      if (_asked != _openSeq &&
          _state == PlaybackState.opening &&
          _link == null &&
          ServerAdmin.parseStream(current.entry.streamUrl) != null) {
        unawaited(_askServer(current, error));
        return;
      }
    }
    // Without the VPN the other variants would do no better.
    final next = waiting ? null : _another;
    if (next == null) {
      if (refusal?.call(current) case final why? when !waiting && retry) {
        _fail(why);
        return;
      }
      if (!retry) {
        _fail(reason ?? tr('Channel not available', 'Canale non disponibile'));
        return;
      }
      _failures++;
      final wait = retryBackoff.after(_failures);
      _retryAt = DateTime.now().add(wait);
      _retry?.cancel();
      _retry = Timer(wait, () {
        _retry = null;
        _retryAt = null;
        unawaited(retryNow());
      });
      _fail(
        tr(
          '${reason ?? 'Channel not available'}. New attempt in ${_seconds(wait)} '
              '(staying on this channel)',
          '${reason ?? 'Canale non disponibile'}. Nuovo tentativo tra '
              '${_seconds(wait)} (resto su questo canale)',
        ),
      );
      // YouTube and Twitch do not go through the VPN: looking for one is
      // pointless.
      if (!waiting && _official == null) unawaited(_askRescue(channel));
      return;
    }
    _failoverAt = DateTime.now();
    _message = tr(
      '${reason ?? 'Variant not available'}, switching to: ${next.source.name}',
      '${reason ?? 'Variante non disponibile'}, passo a: ${next.source.name}',
    );
    unawaited(_open(next));
  }

  /// The server found out on opening that the channel is on YouTube or Twitch:
  /// the official player opens it here. Otherwise the error goes on, with the
  /// server's reason.
  Future<void> _askServer(ChannelVariant v, String error) => NetworkOptions.via(
    v.route,
    () async {
      final seq = _asked = _openSeq;
      _asking = true;
      final ServerRefusal? why;
      try {
        why = await askServer(v.entry.streamUrl);
      } finally {
        if (seq == _openSeq) _asking = false;
      }
      if (seq != _openSeq || _channel == null) return;
      if (why?.official case final video?) {
        _resolvedUrl = '${video.page}';
        return _openOfficial(video, seq);
      }
      if (why != null && why.protected) {
        if (why.link ?? ownLink?.call(v) case final link?) {
          return _open(v, link: link);
        }
      }
      if (why != null && why.locked) {
        final channel = _channel!, ask = askServerPin;
        final ok = ask != null && await ask(channel, v.entry.streamUrl);
        if (seq != _openSeq || _channel == null) return;
        if (ok) return _open(v);
        _onError(error, reason: why.message, retry: false);
        return;
      }
      _onError(error, reason: why?.message, retry: !(why?.protected ?? false));
    },
  );
  bool _asking = false;

  Future<void> _askRescue(ChannelNode channel) async {
    final seq = _openSeq;
    final text = await rescue?.call(channel);
    if (_state != PlaybackState.failed || channel != _channel) return;
    // An attempt already started on the old route may have finished after the
    // right one was found.
    if (NetworkOptions.tunnelFor(_variant?.route ?? const []) != _through) {
      return retryNow();
    }
    if (text == null || seq != _openSeq) return;
    _message = text;
    notifyListeners();
  }

  static String _seconds(Duration d) => d.inSeconds < 60
      ? '${d.inSeconds} s'
      : '${d.inMinutes} min${d.inSeconds % 60 == 0 ? '' : ' ${d.inSeconds % 60} s'}';

  void _cancelRetry() {
    _retry?.cancel();
    _retry = null;
    _retryAt = null;
  }

  void _fail(String message) {
    _calm();
    // Before getting to the engine: the channel from before is still playing.
    if (!_mine && _given >= 0) unawaited(engine.stop());
    _state = PlaybackState.failed;
    _message = message;
    notifyListeners();
  }

  /// Headers for the stream: the source's User-Agent as a base, then those of
  /// the channel in the playlist (`#EXTVLCOPT`, `|` suffix), which are more
  /// specific and win.
  static Map<String, String> headersOf(ChannelVariant v) => v.streamHeaders;

  // Asynchronous operations (stop, volume) can finish after dispose: then
  // nobody is notified any more.
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Whatever was halfway opens nothing more.
    _openSeq++;
    _request++;
    _cancelRetry();
    _stall?.cancel();
    _start?.cancel();
    sleepTimer.dispose();
    idleCheck.dispose();
    showStats.dispose();
    aspect.dispose();
    infoRequests.dispose();
    infoToggles.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
