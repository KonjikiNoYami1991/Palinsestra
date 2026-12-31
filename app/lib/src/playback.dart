// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io' show InternetAddress;

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart'
    show NetworkOptions, NetworkTunnel;
import 'package:stream_core/stream_core.dart' show DrmSession, StreamHub;

import 'audio_output.dart';
import 'drm_engine.dart' show DrmFailure;
import 'sleep_timer.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// Motore di riproduzione. L'implementazione vera usa libmpv (media_kit);
/// i test ne usano una finta.
abstract interface class PlaybackEngine {
  Future<void> open(String url, {Map<String, String> headers});
  Future<void> stop();
  Future<void> setVolume(double percent);

  /// Errori di apertura o di flusso (messaggi di libmpv).
  Stream<String> get errors;
  Stream<bool> get buffering;

  /// Statistiche del flusso attuale (riquadro di diagnosi).
  Future<StreamStats> stats();

  /// Decodifica hardware automatica (predefinita) o solo software, per i
  /// sistemi in cui il decoder hardware dà problemi.
  Future<void> setHardwareDecoding(bool enabled);

  /// Deinterlacciamento (per i canali trasmessi a semiquadri, 576i/1080i).
  Future<void> setDeinterlace(bool enabled);

  /// Volume livellato: niente sbalzi tra pubblicità e programmi.
  Future<void> setVolumeNormalization(bool enabled);

  /// Su quante casse far uscire l'audio, e se mandarlo ancora compresso al
  /// sintoamplificatore.
  Future<void> setAudioOutput(AudioOutput output, {bool passthrough});

  /// Quanto flusso tenere pronto davanti alla riproduzione (più alto =
  /// meno scatti con reti ballerine, ma cambio canale un po' più lento).
  Future<void> setBuffer(Duration ahead);

  /// Variante preferita nei flussi a più qualità (HLS): massima o minima.
  Future<void> setLowQuality(bool low);

  /// Il flusso è finito (film arrivato in fondo, diretta chiusa dalla
  /// sorgente).
  Stream<void> get ended;

  Future<void> setPaused(bool paused);

  /// Memoria per mettere in pausa e riavvolgere la diretta.
  Future<void> setTimeshift(int megabytes);
  Future<void> seekBy(Duration delta);
  Future<void> seekTo(Duration position);

  /// Dove siamo e fin dove si può andare (`null` = non si può spostarsi).
  Future<Timeline?> timeline();

  /// Fotogramma attuale in PNG (`null` se non c'è video).
  Future<Uint8List?> screenshot();

  /// Tracce audio e sottotitoli del flusso attuale.
  Future<List<MediaTrack>> tracks();

  /// Sceglie una traccia; [id] `null` = automatica per l'audio, nessuna
  /// per i sottotitoli.
  Future<void> selectTrack(TrackKind kind, String? id);

  /// Lingue preferite (codici ISO 639, in ordine): valgono per ogni flusso
  /// aperto dopo. Liste vuote = scelta del flusso.
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  });
  Future<void> dispose();
}

/// Motore che sa aprire anche i canali protetti, con il modulo DRM ufficiale
/// del sistema.
abstract interface class ProtectedPlayback {
  Future<void> openProtected(DrmSession session);
  Stream<DrmFailure> get failures;

  /// Il video sta sopra a tutto il resto (finestra di sistema su Windows): i
  /// comandi vanno messi attorno.
  ValueListenable<bool> get videoOnTop;
}

/// Motore che sa mostrare i canali di YouTube e Twitch col loro lettore
/// ufficiale. Il flusso resta loro: niente registrazione, riquadri, VPN
/// dell'app o elaborazione dell'audio. Gli errori arrivano da
/// [ProtectedPlayback.failures].
abstract interface class OfficialPlayback {
  Future<void> openOfficial(OfficialVideo video, {String title});

  /// La pagina o l'app del servizio, fuori da Palinsestra.
  Future<void> openOfficialPage();
}

/// Errori del motore dovuti alla VPN, che si trattano a parte.
abstract final class EngineNotice {
  /// La VPN è accesa ma non c'è ancora: il canale aspetta.
  static const vpnDown = 'La VPN non è pronta: il canale aspetta';

  /// La VPN è cambiata mentre si guardava: il flusso si è fermato.
  static const vpnChanged = 'La VPN è cambiata';

  /// Protocollo di [url] se [tunnel] non lo può portare (`null` = può, o è in
  /// casa). libmpv passa da un proxy solo con HTTP.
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

  static const _protocol = 'Non può passare dalla VPN: usa ';
  static String notOverVpn(String scheme) => '$_protocol$scheme://';
}

/// Tratto in cui ci si può spostare: tutto il film, o la parte di diretta
/// ancora in memoria.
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

  /// Ritardo rispetto alla diretta.
  Duration get behind => end - position;

  /// In diretta c'è sempre qualche secondo già in memoria: fin lì si è "in
  /// diretta".
  static const edge = Duration(seconds: 12);
  bool get atLive => live && behind <= edge;
}

/// Stato del player per l'interfaccia.
enum PlaybackState { idle, opening, playing, failed }

/// Gestisce cosa si sta guardando e il **failover sicuro**: se una variante
/// non va, passa solo alle varianti dello stesso canale
/// (`ChannelNode.failoverCandidates`), mai a un canale diverso.
///
/// Se cadono tutte, resta sul canale e riprova da solo con un'attesa
/// crescente ([retryBackoff]), ripartendo dalla variante preferita: **mai
/// zapping automatico**. [retryNow] riprova subito.
class PlaybackController extends ChangeNotifier {
  PlaybackController(
    this.engine, {
    this.retryBackoff = const RetryBackoff(
      base: Duration(seconds: 5),
      max: Duration(minutes: 2),
    ),
    this.pluginResolver,
  }) {
    _subs = [
      engine.errors.listen(_onError),
      engine.ended.listen((_) => _onEnded()),
      if (engine case final ProtectedPlayback p)
        p.failures.listen(
          (f) => _onError(f.message, reason: f.message, retry: f.retry),
        ),
      NetworkOptions.routesChanges.listen((_) {
        // Tornata (o spenta): chi aspettava riparte subito.
        final tunnel = NetworkOptions.tunnelFor(_variant?.route ?? const []);
        if (tunnel == _seen) return; // è cambiata la strada di altri
        _seen = tunnel;
        final ready = tunnel == null || tunnel.proxy != null;
        if (ready && _state == PlaybackState.failed && _replay == null) {
          unawaited(retryNow());
        }
      }),
      engine.buffering.listen((b) {
        if (_state == PlaybackState.opening && !b) {
          _state = PlaybackState.playing;
          _playingSince = DateTime.now();
          _failures = 0; // funziona: i tentativi ripartono da capo
          // Se cade più tardi, si riprovano anche le varianti già scartate.
          if (_variant case final v?) {
            _tried
              ..clear()
              ..add(v.key);
          }
          notifyListeners();
        }
      }),
    ];
  }

  final PlaybackEngine engine;

  /// Indirizzo locale del canale quando l'app lo sta già ricevendo per
  /// registrarlo: un solo collegamento alla sorgente (`null` = nessuno).
  String? Function(ChannelNode channel)? relay;

  /// Che fare quando un canale non si apre in nessun modo (cercare una VPN):
  /// restituisce un messaggio per l'utente, o `null`.
  Future<String?> Function(ChannelNode channel)? rescue;

  /// Da dove passava l'ultima apertura.
  NetworkTunnel? _through;

  /// L'ultima strada di questo canale annunciata dalla rete.
  NetworkTunnel? _seen;

  DateTime? _playingSince;
  bool _paused = false;

  /// In pausa (la diretta intanto si accumula in memoria).
  bool get paused => _paused;

  Future<void> setPaused(bool on) async {
    if (_channel == null || on == _paused) return;
    _paused = on;
    notifyListeners();
    await engine.setPaused(on);
  }

  /// Si sposta di [delta], senza uscire da ciò che è disponibile.
  Future<void> seekBy(Duration delta) async {
    final t = await engine.timeline();
    if (t == null) return;
    if (t.live && t.position + delta >= t.end - const Duration(seconds: 2)) {
      await goLive();
    } else if (t.position + delta <= t.start) {
      await engine.seekTo(t.start);
    } else {
      await engine.seekBy(delta);
    }
  }

  /// Torna in diretta (e toglie la pausa).
  Future<void> goLive() async {
    await setPaused(false);
    final t = await engine.timeline();
    if (t == null || !t.live || t.atLive) return;
    // Un pezzo di diretta HLS dura spesso 10 secondi: più vicino al bordo
    // resterebbe fermo ad aspettare il prossimo.
    final target = t.end - const Duration(seconds: 10);
    await engine.seekTo(target < t.start ? t.start : target);
  }

  /// Risolve i link `plugin://` (sidecar WorldLiveTV); `null` = non
  /// disponibile, e quei canali lo dicono invece di provare ad aprirsi.
  final PluginResolver? pluginResolver;

  /// Cresce a ogni apertura: una risoluzione lenta arrivata dopo un cambio
  /// di canale viene scartata.
  int _openSeq = 0;

  /// Attesa tra un giro di tentativi e il successivo.
  final RetryBackoff retryBackoff;
  late final List<StreamSubscription<Object?>> _subs;

  /// Riquadro delle statistiche del flusso acceso o spento (tasto `I`).
  final showStats = ValueNotifier<bool>(false);

  /// Indirizzo vero di un canale `plugin://` già risolto (`null` = nessuno).
  /// Può contenere segreti: si mostra solo in `channel_link_dialog.dart`.
  String? get resolvedUrl => _resolvedUrl;
  String? _resolvedUrl;

  /// Per quanto resta visibile la barra informazioni dopo un cambio di
  /// canale o un movimento del mouse (`null` = sempre visibile).
  Duration? infoBarTimeout = const Duration(seconds: 5);

  /// Richieste di mostrare la barra informazioni (tasto Info).
  final infoRequests = ValueNotifier<int>(0);

  void showInfo() => infoRequests.value++;

  /// Richieste di mostrarla o nasconderla (tasto O).
  final infoToggles = ValueNotifier<int>(0);

  void toggleInfo() => infoToggles.value++;

  /// Se c'è, può soddisfare da sé la richiesta di un canale (è già aperto in
  /// un riquadro): `true` = fatto.
  bool Function(ChannelNode channel)? divert;

  /// Messaggio quando un canale non si apre e riprovare farebbe danni (la
  /// sorgente non dà altri collegamenti); `null` = si riprova come sempre.
  String? Function(ChannelVariant variant)? refusal;

  /// Ferma anche ciò che gira accanto (riquadri): per il timer di spegnimento
  /// e le altre fermate automatiche.
  Future<void> Function()? stopOthers;

  Future<void> stopAll() async {
    await stopOthers?.call();
    await stop();
  }

  static final _never = ValueNotifier<bool>(false);

  /// Vedi [ProtectedPlayback.videoOnTop].
  ValueListenable<bool> get videoOnTop => switch (engine) {
    final ProtectedPlayback p => p.videoOnTop,
    _ => _never,
  };

  /// Adattamento dell'immagine (tasto `R` per passare al successivo).
  final aspect = ValueNotifier<VideoAspect>(VideoAspect.auto);

  void cycleAspect() => aspect.value =
      VideoAspect.values[(aspect.value.index + 1) % VideoAspect.values.length];

  /// Timer di spegnimento legato a questo player.
  late final SleepTimer sleepTimer = SleepTimer(this);

  /// "Stai ancora guardando?" (spento finché le impostazioni non lo
  /// accendono).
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

  /// Canale guardato prima di quello attuale ("ultimo canale").
  ChannelNode? get previous => _previous;
  ChannelVariant? get variant => _variant;

  /// Programma che si sta rivedendo dall'archivio (`null` = diretta).
  String? get replayTitle => _replay;
  String? _replay;

  /// Prima variante di [channel] che dichiara il catch-up, con le sue
  /// informazioni (`null` = il canale non si può rivedere).
  static (ChannelVariant, CatchupInfo)? replayVariant(ChannelNode channel) {
    for (final v in channel.variants) {
      final info = catchupOf(v.entry, header: v.playlistDefaults);
      if (info != null) return (v, info);
    }
    return null;
  }

  /// Rivede dall'archivio il programma [title] da [start] a [end] (anche
  /// quello in onda, "dall'inizio"). Niente failover né nuovi tentativi:
  /// se l'archivio non risponde lo si dice e basta. `false` = il canale
  /// non ha catch-up o il controllo (PIN) ha detto di no.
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
    final check = gate;
    if (check != null && _channel?.key != channel.key) {
      if (!await check(channel)) return false;
    }
    _cancelRetry();
    if (_channel case final old? when old.key != channel.key) _previous = old;
    _channel = channel;
    _variant = v;
    _tried.clear();
    _failures = 0;
    _failoverAt = null;
    _message = null;
    _replay = title;
    _official = null;
    _state = PlaybackState.opening;
    _openSeq++;
    _paused = false;
    notifyListeners();
    await NetworkOptions.via(
      v.route,
      () => switch (v.drm) {
        final drm? => _openProtected(url, headersOf(v), drm),
        _ => _openClear(url, headersOf(v)),
      },
    );
    return true;
  }

  PlaybackState get state => _state;

  /// Ultimo messaggio per l'utente (errore o failover), senza credenziali.
  String? get message => _message;
  double get volume => _volume;

  /// Quando partirà il prossimo tentativo automatico (`null`: nessuno).
  DateTime? get retryAt => _retryAt;

  /// Giri di tentativi falliti di fila sul canale attuale.
  int get failures => _failures;

  /// Ultimo passaggio a un'altra variante dello stesso canale (`null` se
  /// si guarda ancora quella scelta all'inizio).
  DateTime? get failoverAt => _failoverAt;

  /// Controllo prima di guardare un canale (es. PIN del controllo
  /// parentale): `false` = non si guarda e resta quello di prima.
  Future<bool> Function(ChannelNode channel)? gate;

  /// Chiede se va bene usare il lettore di YouTube o Twitch, con le sue
  /// condizioni (la prima volta). Senza, quei canali non si aprono: succede
  /// nei riquadri e nelle finestre staccate.
  Future<bool> Function(OfficialVideo video)? askOfficial;

  /// Canale di YouTube o Twitch in visione: comanda il lettore ufficiale.
  OfficialVideo? get official => _official;
  OfficialVideo? _official;

  /// Apre fuori da qui il canale di [official].
  Future<void> openOfficialPage() async {
    if (engine case final OfficialPlayback p when _official != null) {
      await p.openOfficialPage();
    }
  }

  /// Guarda [channel], dalla variante preferita (o da [variant]).
  Future<void> play(ChannelNode channel, {ChannelVariant? variant}) async {
    if (variant == null && (divert?.call(channel) ?? false)) return;
    final check = gate;
    if (check != null && _channel?.key != channel.key) {
      if (!await check(channel)) return;
    }
    _cancelRetry();
    if (_channel case final old? when old.key != channel.key) _previous = old;
    _channel = channel;
    _tried.clear();
    _message = null;
    _failures = 0;
    _failoverAt = null;
    _replay = null;
    await _open(variant ?? channel.primary);
  }

  /// Posizione della variante in visione tra quelle del canale (`null` = non
  /// c'è scelta).
  int? get variantIndex {
    final c = _channel, v = _variant;
    if (c == null || v == null || c.isFlat) return null;
    final i = c.variants.indexWhere((x) => x.key == v.key);
    return i < 0 ? null : i;
  }

  /// Variante successiva (+1) o precedente (−1) dello stesso canale, in tondo.
  Future<void> stepVariant(int delta) async {
    final i = variantIndex, c = _channel;
    if (i == null || c == null) return;
    await play(c, variant: c.variants[(i + delta) % c.variants.length]);
  }

  /// Un film che finisce si ferma lì. Una diretta non finisce: se la sorgente
  /// chiude si riapre subito, o come per un errore se era appena partita.
  void _onEnded() {
    final v = _variant, since = _playingSince;
    if (v == null || _replay != null || _state != PlaybackState.playing) return;
    if (StreamHub.isFile(v)) return;
    if (since != null &&
        DateTime.now().difference(since) > const Duration(seconds: 20)) {
      unawaited(_open(v));
    } else {
      _onError('fine del flusso', reason: 'La sorgente ha chiuso il flusso');
    }
  }

  /// Riapre il canale attuale senza cambiare variante (es. per passare da
  /// [relay] quando comincia una registrazione).
  Future<void> reopen() async {
    if (_variant case final v? when _replay == null) {
      _cancelRetry();
      await _open(v);
    }
  }

  /// Riprova subito il canale attuale, dalla variante preferita.
  Future<void> retryNow() async {
    final channel = _channel;
    if (channel == null) return;
    _cancelRetry();
    _tried.clear();
    _message = null;
    _failoverAt = null;
    _replay = null;
    await _open(channel.primary);
  }

  Future<void> stop() async {
    _cancelRetry();
    // Una risoluzione ancora in corso non riapre nulla.
    final seq = ++_openSeq;
    // Così ⏯ e "ultimo canale" riprendono proprio quello fermato.
    if (_channel case final c?) _previous = c;
    _failures = 0;
    _failoverAt = null;
    await engine.stop();
    // Mentre si fermava si è scelto un altro canale: ormai comanda quello.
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

  /// Scambia ciò che si guarda con [other]; i motori veri li ha già scambiati
  /// chi chiama, quindi i flussi non si interrompono. Volume, tasti e
  /// preferenze restano a ciascuno.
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
    );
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
    for (final p in [this, other]) {
      // Ciò che era a metà parlava col motore di prima.
      p._openSeq++;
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

  /// Tiene [channel] fermo con [message], senza aprirlo.
  void hold(ChannelNode channel, String message) {
    _openSeq++;
    _cancelRetry();
    _channel = channel;
    _variant = channel.primary;
    _tried.clear();
    _replay = null;
    _official = null;
    unawaited(engine.stop());
    _fail(message);
  }

  /// Volume da ripristinare togliendo il muto (`null` = audio acceso).
  double? _unmuted;

  bool get muted => _unmuted != null;

  /// Su/giù di [delta] punti (rotella, tasti volume); toglie il muto.
  Future<void> changeVolume(double delta) =>
      setVolume((_unmuted ?? _volume) + delta);

  /// Muto e ritorno al volume di prima.
  Future<void> toggleMute() async {
    if (_unmuted case final v?) {
      await setVolume(v);
    } else {
      final before = _volume;
      await setVolume(0);
      // Da muto a volume zero non si torna a niente: si riparte da 50.
      _unmuted = before > 0 ? before : 50;
      notifyListeners();
    }
  }

  /// Dalla VPN del canale, se ne ha una.
  Future<void> _open(ChannelVariant v) =>
      NetworkOptions.via(v.route, () => _openRouted(v));

  Future<void> _openClear(String url, Map<String, String> headers) {
    if (NetworkOptions.tunnel case final t? when !t.block) {
      if (EngineNotice.outsideVpn(t, url) case final scheme?) {
        _message =
            'I canali $scheme:// non possono passare dalla VPN: questo usa la '
            'rete normale';
        notifyListeners();
      }
    }
    return engine.open(url, headers: headers);
  }

  Future<void> _openRouted(ChannelVariant v) async {
    _through = _seen = NetworkOptions.tunnel;
    _variant = v;
    _tried.add(v.key);
    final seq = ++_openSeq;
    // Aprire un flusso toglie sempre la pausa.
    _paused = false;
    _official = null;
    // Dopo un problema si va diretti alla sorgente.
    final local = _tried.length == 1 && _channel != null
        ? relay?.call(_channel!)
        : null;
    if (local != null) {
      _state = PlaybackState.opening;
      notifyListeners();
      await engine.open(local);
      return;
    }
    _resolvedUrl = null;
    var url = v.entry.streamUrl;
    var headers = headersOf(v);
    var drm = v.drm;
    if (OfficialVideo.of(url) case final video?) {
      return _openOfficial(video, seq);
    }
    if (url.toLowerCase().startsWith('plugin://')) {
      // Le playlist WorldLiveTV/Kodi non hanno indirizzi diretti.
      final resolver = pluginResolver;
      if (resolver == null || !resolver.handles(url)) {
        _fail(
          resolver == null
              ? 'Qui manca il componente dei canali WorldLiveTV: rilancia il '
                    'comando d\'installazione di Palinsestra'
              : 'Link plugin:// non supportato (solo WorldLiveTV)',
        );
        return;
      }
      _state = PlaybackState.opening;
      notifyListeners();
      final ResolvedStream stream;
      try {
        stream = await resolver.resolve(url);
      } on WltvException catch (e) {
        if (seq != _openSeq) return; // nel frattempo si è cambiato canale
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
      // Gli header del broadcaster sono i più specifici e vincono.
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
        ? 'I canali di $name si vedono solo nel lettore principale'
        : tunnel != null && tunnel.block
        // Il blocco promette che niente esce senza VPN.
        ? 'Il lettore di $name non passa dalla VPN, e per questo canale hai '
              'scelto di non uscire senza'
        : null;
    if (reason != null) {
      _onError(reason, reason: reason, retry: false);
      return;
    }
    if (!await ask!(video)) {
      if (seq != _openSeq) return;
      await engine.stop();
      if (seq == _openSeq) {
        _fail('Questo canale si guarda solo col lettore di $name');
      }
      return;
    }
    if (seq != _openSeq) return;
    _official = video;
    _state = PlaybackState.opening;
    if (tunnel != null) {
      _message = 'Il lettore di $name non passa dalla VPN: usa la rete normale';
    }
    notifyListeners();
    await (player as OfficialPlayback).openOfficial(
      video,
      title: _channel?.name ?? '',
    );
  }

  /// libmpv non gestisce i DRM: serve l'altro motore, se c'è. La protezione
  /// non si aggira mai: dove non si può, lo si dice.
  Future<void> _openProtected(
    String url,
    Map<String, String> headers,
    DrmInfo drm,
  ) async {
    final player = engine;
    final reason = drm.configs.isEmpty
        ? 'Canale protetto da un DRM che l\'app non conosce (${drm.label})'
        : drm.manifest == 'smooth'
        ? 'Canale protetto in formato SmoothStreaming: non gestito'
        : player is! ProtectedPlayback
        ? 'Canale protetto da DRM (${drm.label}): si vede solo nel lettore '
              'principale'
        : null;
    if (reason != null) {
      _onError(reason, reason: reason, retry: false);
      return;
    }
    await (player as ProtectedPlayback).openProtected(
      DrmSession(
        url: url,
        headers: headers,
        drm: drm,
        title: _channel?.name ?? '',
      ),
    );
  }

  /// [reason]: causa da mostrare all'utente (altrimenti un messaggio
  /// generico, perché gli errori di libmpv sono tecnici). [retry] `false`:
  /// riprovare non serve (es. DRM), quindi niente tentativi automatici.
  void _onError(String error, {String? reason, bool retry = true}) {
    final channel = _channel, current = _variant;
    if (channel == null || current == null) return;
    if (error == EngineNotice.vpnChanged) {
      if (_replay != null) {
        _fail('La VPN è cambiata: fai ripartire il programma');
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
      // Le altre varianti non hanno lo stesso archivio: meglio dirlo.
      _fail(
        reason ?? 'Replay non disponibile: l\'archivio del canale non risponde',
      );
      return;
    }
    // Senza VPN le altre varianti non andrebbero meglio.
    final next = waiting
        ? null
        : channel
              .failoverCandidates(current)
              .where((c) => !_tried.contains(c.key))
              .firstOrNull;
    if (next == null) {
      if (refusal?.call(current) case final why? when !waiting && retry) {
        _fail(why);
        return;
      }
      if (!retry) {
        _fail(reason ?? 'Canale non disponibile');
        return;
      }
      _failures++;
      final wait = retryBackoff.after(_failures);
      _retryAt = DateTime.now().add(wait);
      _retry = Timer(wait, () {
        _retry = null;
        _retryAt = null;
        unawaited(retryNow());
      });
      _fail(
        '${reason ?? 'Canale non disponibile'}. Nuovo tentativo tra '
        '${_seconds(wait)} (resto su questo canale)',
      );
      // YouTube e Twitch non passano dalla VPN: cercarne una non serve.
      if (!waiting && _official == null) unawaited(_askRescue(channel));
      return;
    }
    _failoverAt = DateTime.now();
    _message =
        '${reason ?? 'Variante non disponibile'}, passo a: ${next.source.name}';
    unawaited(_open(next));
  }

  Future<void> _askRescue(ChannelNode channel) async {
    final seq = _openSeq;
    final text = await rescue?.call(channel);
    if (_state != PlaybackState.failed || channel != _channel) return;
    // Un tentativo già partito dalla vecchia strada può essere finito dopo la
    // scoperta di quella giusta.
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
    _state = PlaybackState.failed;
    _message = message;
    notifyListeners();
  }

  /// Intestazioni per lo stream: lo User-Agent della sorgente come base,
  /// poi quelle del canale nella playlist (`#EXTVLCOPT`, suffisso `|`), che
  /// sono più specifiche e vincono.
  static Map<String, String> headersOf(ChannelVariant v) => v.streamHeaders;

  // Le operazioni asincrone (stop, volume) possono finire dopo dispose:
  // allora non si avvisa più nessuno.
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRetry();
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
