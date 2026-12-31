// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:storage_core/storage_core.dart';

import 'audio_output.dart';
import 'device_class.dart';
import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// [PlaybackEngine] su libmpv (media_kit), con decodifica hardware
/// automatica (vedi [hardwareDecoder]).
final class MediaKitEngine implements PlaybackEngine {
  MediaKitEngine()
    : player = Player(
        configuration: const PlayerConfiguration(
          title: 'Palinsestra',
          // Quelli di media_kit più `httpproxy`: senza, i segmenti https di un
          // canale HLS non passano da un proxy, quindi nemmeno dalla VPN.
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
    // Quando un canale non si apre mpv ci riproverebbe con yt-dlp, se è nel
    // computer: un altro programma, che non sa nulla della VPN.
    unawaited(_set('ytdl', 'no'));
    // media_kit tiene la memoria del flusso su disco, in un file che cresce
    // finché non si cambia canale: con la TV accesa per ore sono decine di GB.
    unawaited(_set('cache-on-disk', 'no'));
    // Le mpv recenti rifiutano i certificati non riconosciuti: molte sorgenti
    // IPTV li hanno scaduti, e fin qui si vedevano.
    unawaited(_set('tls-verify', 'no'));
    unawaited(_set('demuxer-seekable-cache', 'yes'));
    // Mai un limite in secondi: con la diretta in pausa deve continuare ad
    // accumulare (il limite è la memoria, vedi [setTimeshift]).
    unawaited(_set('cache-secs', '36000'));
    _log = player.stream.error.listen(_onLog);
    _buffer = player.stream.buffering.listen(_onBuffering);
    _audio = player.stream.audioParams.listen((_) => _fitAudio());
    // Collegate o staccate delle casse.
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
    _opened++;
    _reported = false;
    final media = Media(url, httpHeaders: headers);
    _uri = media.uri;
    _remote = _leaves(url);
    _targets = NetworkOptions.targets;
    _through = NetworkOptions.tunnel?.proxy;
    if (_blocked(url) case final why?) {
      _reported = true;
      _remote = false;
      await player.stop();
      if (!_errors.isClosed) _errors.add(why);
      return;
    }
    final opened = _opened;
    await _applyNetwork(url);
    // La qualità scelta a mano vale per il canale di prima: in questo quella
    // traccia può non esserci.
    if (_videoPicked) {
      _videoPicked = false;
      await _set('vid', 'auto');
      await _set('aid', 'auto');
    }
    // Nel frattempo si è cambiato canale, o si è accesa la VPN.
    if (opened != _opened) return;
    return player.open(media);
  }

  /// Il flusso aperto adesso arriva da fuori dal computer.
  bool _remote = false;

  /// Per conto di chi si è aperto, e il proxy della VPN che gli spettava.
  List<String> _targets = const [];
  String? _through;

  /// Vero se [url] fa uscire traffico dal computer. Una lettera sola è il
  /// disco di un percorso Windows.
  static bool _leaves(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url.contains('://');
    if (uri.scheme.length < 2 || uri.isScheme('file')) {
      return uri.path.toLowerCase().contains('.m3u');
    }
    return uri.host != 'localhost' &&
        !(InternetAddress.tryParse(uri.host)?.isLoopback ?? false);
  }

  /// Perché [url] non si può aprire quando la VPN blocca (`null` = si può).
  static String? _blocked(String url) {
    final tunnel = NetworkOptions.tunnel;
    if (tunnel == null || !tunnel.block || !_leaves(url)) return null;
    if (tunnel.proxy == null) return EngineNotice.vpnDown;
    return switch (EngineNotice.outsideVpn(tunnel, url)) {
      final scheme? => EngineNotice.notOverVpn(scheme),
      _ => null,
    };
  }

  /// La strada di questo canale è cambiata (VPN accesa, spenta, ripartita o
  /// un'altra regola): il collegamento di prima va lasciato subito. A riaprire
  /// il canale ci pensa chi ascolta gli errori.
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

  /// Preferenze di rete, indirizzo per indirizzo: quello che sta in casa (o
  /// nell'app stessa) non passa dal proxy.
  Future<void> _applyNetwork(String url) async {
    final n = NetworkOptions.current;
    final uri = Uri.tryParse(url);
    // Con la VPN sempre dal suo proxy, anche verso casa: una playlist HLS sul
    // NAS può portare a segmenti altrove. Decide lui che cosa è di casa.
    final proxy = switch (NetworkOptions.tunnel) {
      final t? => _leaves(url) ? t.proxy : null,
      _ => uri == null ? null : n.proxyFor(uri),
    };
    if (proxy != _proxy) {
      _proxy = proxy;
      // Le mpv recenti scaricano con libcurl, che regge meglio i server che
      // non rispondono (Rai 4). Ma anche con un proxy chiede al DNS di casa il
      // nome del sito: con la VPN si torna alla rete di FFmpeg. Le mpv di prima
      // non conoscono l'opzione e la ignorano.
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
  Duration _timeout = NetworkOptions.defaultTimeout;

  @override
  Future<void> stop() {
    _opened++;
    _remote = false;
    return player.stop();
  }

  late final StreamSubscription<String> _log;
  late final StreamSubscription<bool> _buffer;
  final _buffering = StreamController<bool>.broadcast();
  String? _uri;
  final _errors = StreamController<String>.broadcast();
  var _opened = 0;
  var _reported = false;

  /// media_kit annuncia "pronto" già all'apertura, prima di aver ricevuto
  /// qualcosa: un canale morto sembrerebbe partito. Qui è pronto solo quando
  /// il flusso nuovo ha davvero cominciato a scorrere.
  Future<void> _onBuffering(bool on) async {
    final opened = _opened;
    if (!on) {
      while (await _prop('path') != _uri || await _prop('time-pos') == null) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (opened != _opened || _reported || _buffering.isClosed) return;
        if (player.state.buffering) return; // arriverà un altro "pronto"
      }
    }
    if (opened == _opened && !_buffering.isClosed) _buffering.add(on);
  }

  /// media_kit chiama "errore" ogni riga d'errore del registro di mpv, anche
  /// quelle innocue: un fotogramma rovinato all'inizio di una diretta, il
  /// computer senza casse. Un errore conta solo se mpv ha smesso di suonare.
  Future<void> _onLog(String text) async {
    final opened = _opened;
    void report() {
      if (_reported || opened != _opened || _errors.isClosed) return;
      _reported = true;
      _errors.add(text);
    }

    // Il formato video non è supportato: resterebbe solo l'audio.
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
      // Vale dal prossimo flusso aperto (mpv può anche cambiarlo al volo).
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
    // Una diretta non si può leggere in anticipo: per avere un margine si
    // aspetta di averlo accumulato prima di cominciare.
    await _set('demuxer-readahead-secs', '$secs');
    await _set('cache-pause-initial', secs > 1 ? 'yes' : 'no');
    await _set('cache-pause-wait', '$secs');
  }

  @override
  Stream<void> get ended => player.stream.completed.where((done) => done);

  @override
  Future<void> setPaused(bool paused) =>
      paused ? player.pause() : player.play();

  @override
  Future<void> setTimeshift(int megabytes) async {
    // Metà per ciò che si è già visto, metà per ciò che arriva in pausa.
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
  Future<void> seekTo(Duration position) =>
      _command(['seek', '${position.inMilliseconds / 1000}', 'absolute+exact']);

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
    // Nel frattempo si è aperto altro: questi numeri sono di prima.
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

  // Opzione del demuxer di libavformat per HLS: vale dall'apertura. Per il
  // canale già aperto si passa alla traccia giusta.
  @override
  Future<void> setLowQuality(bool low) async {
    if (low == _low) return;
    _low = low;
    await _set('hls-bitrate', low ? 'min' : 'max');
    if (_uri == null) return;
    final video = [
      for (final t in await tracks())
        if (t.kind == TrackKind.video && t.bitrate != null) t,
    ]..sort((a, b) => a.bitrate! - b.bitrate!);
    if (video.length < 2) return;
    await selectTrack(TrackKind.video, (low ? video.first : video.last).id);
    await _followAudio((low ? video.first : video.last).bitrate!);
  }

  /// In HLS ogni qualità ha il suo audio: tenendo quello di prima si
  /// scaricherebbero tutte e due.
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

  bool _low = false;
  bool _videoPicked = false;

  @override
  Future<void> setDeinterlace(bool enabled) =>
      _set('deinterlace', enabled ? 'yes' : 'no');

  // Normalizzazione dinamica di ffmpeg: lavora in tempo reale, adatta al
  // live (loudnorm vorrebbe tutto il brano).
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
      // Prima via il filtro: l'uscita si riaprirebbe su misura di quello.
      _fitting++;
      _filters = '';
      await _set('af', '');
      await _set('audio-channels', output.mpvChannels);
    }
    if (passthrough != _passthrough) {
      _passthrough = passthrough;
      await _set('audio-spdif', passthrough ? passthroughCodecs : '');
      // Il decodificatore già aperto non se ne accorge: si riparte da capo.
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

  /// Sceglie i filtri per l'audio che arriva e le casse che ci sono. Si rifà
  /// quando cambia uno dei due.
  Future<void> _fitAudio() async {
    final turn = ++_fitting;
    String? upmix;
    if (_output.upmixes && _uri != null) {
      // Cambiando canale (o casse) mpv riapre l'uscita: fino ad allora
      // dichiara quella di prima.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (turn != _fitting) return;
      // L'uscita si apre un attimo dopo il primo suono.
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
        // In automatico solo WASAPI dice quante casse ci sono davvero. Su Linux
        // PulseAudio e PipeWire riempiono da sé le casse in più.
        if (_output == AudioOutput.auto) {
          final driver = await _prop('current-ao');
          if (turn != _fitting) return;
          if (driver != null && driver != 'wasapi') break;
        }
        if (output != null) {
          // Compresso: ci pensa il sintoamplificatore.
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

  /// La libmpv per telefoni e TV, e quella di qualche Linux, non ha tutti i
  /// filtri di ffmpeg. mpv rifiuta un filtro che non conosce se lo si chiama per nome:
  /// così lo si scopre.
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
    // `auto` e `no` sono scelte del motore, non tracce del flusso.
    bool real(String id) => id != 'auto' && id != 'no';
    final video = all.video.where((t) => real(t.id)).toList();
    // Con "auto" il motore non dice quale sta usando: lo si chiede a mpv.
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
      return null; // proprietà non disponibile per questo flusso
    }
  }

  /// Banda dichiarata della [i]-esima traccia video (varianti HLS).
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

  @override
  Future<StreamStats> stats() async {
    final s = player.state;
    return StreamStats(
      width: s.videoParams.w ?? s.width,
      height: s.videoParams.h ?? s.height,
      fps: double.tryParse(
        await _prop('estimated-vf-fps') ?? await _prop('container-fps') ?? '',
      ),
      // Solo nelle libmpv recenti; altrove resta sconosciuto.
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
    );
  }

  @override
  Future<void> dispose() async {
    await _audio.cancel();
    await _devices.cancel();
    await _log.cancel();
    await _buffer.cancel();
    await _routes.cancel();
    await _errors.close();
    await _buffering.close();
    await player.dispose();
  }
}

/// Riconosce le dirette dai numeri di mpv, per un flusso aperto.
///
/// Le FFmpeg recenti dichiarano "spostabili" anche le dirette HLS, con una
/// durata: quella di ciò che il sito tiene in linea (per Rai 1 tre ore). Lì
/// però la durata cresce insieme a ciò che si scarica, mentre in un video
/// finito è già tutta nota dall'inizio.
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
      // Appena aperto non si può ancora dire.
      if (end is! num) return null;
      final first = _first ??= duration;
      live = cache['eof-cached'] != true && end >= duration - 1;
      // Da qui in poi resta una diretta, anche tornando indietro oltre ciò che
      // è in memoria.
      if (live && duration > first + 0.5) _live = true;
    }
    // Con una durata vera (file, replay) si va ovunque; in una diretta solo
    // dentro ciò che è rimasto in memoria.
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
