// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart'
    show DrmSystem, OfficialKind, OfficialVideo;
import 'package:stream_core/stream_core.dart';

import 'audio_output.dart';
import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// Dove si vede il lettore protetto.
enum DrmPlace {
  /// Dentro l'app (WebView2 su Windows, WebView di sistema su Android).
  embedded,

  /// Nel browser del computer, comandato dall'app.
  browser,

  /// Nell'app o nella pagina ufficiale di YouTube e Twitch.
  outside,

  /// Il sistema non ha un modulo DRM che l'app possa usare.
  nowhere,
}

/// Parti che dipendono dal sistema (finte nei test).
class DrmHost {
  const DrmHost({this.windowProfile});

  /// Cartella del browser usato come finestra senza barre (`null` = mai):
  /// separata da quello di tutti i giorni, così si apre e si chiude da sola.
  final String? windowProfile;

  static Process? _window;
  static Future<void>? _closing;

  /// Browser col modulo Widevine che sanno mostrare una pagina sola, senza
  /// schede né indirizzo. Su Windows serve il riquadro dentro l'app.
  static List<String> windowBrowsers({
    String? os,
    Map<String, String>? environment,
  }) {
    final env = environment ?? Platform.environment;
    switch (os ?? Platform.operatingSystem) {
      case 'macos':
        return [
          for (final name in const [
            'Google Chrome',
            'Microsoft Edge',
            'Vivaldi',
          ])
            for (final root in ['', env['HOME'] ?? ''])
              '$root/Applications/$name.app/Contents/MacOS/$name',
        ];
      case 'linux':
        return [
          for (final name in const [
            'google-chrome-stable',
            'google-chrome',
            'microsoft-edge-stable',
            'vivaldi-stable',
          ])
            for (final dir in (env['PATH'] ?? '').split(':'))
              if (dir.isNotEmpty) '$dir/$name',
        ];
      default:
        return const [];
    }
  }

  static List<String> windowArguments(Uri address, String profile) => [
    '--app=$address',
    '--user-data-dir=$profile',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-features=Translate',
    // La finestra la apre l'app perché l'utente ha scelto un canale.
    '--autoplay-policy=no-user-gesture-required',
    // Qui non si salva nessuna password: niente richieste del portachiavi.
    if (Platform.isMacOS) '--use-mock-keychain' else '--password-store=basic',
  ];

  /// Apre [address] in una finestra sua. Falso se non c'è un browser adatto.
  Future<bool> openWindow(Uri address) async {
    final profile = windowProfile;
    if (profile == null) return false;
    for (final program in windowBrowsers()) {
      if (!File(program).existsSync()) continue;
      await closeWindow();
      try {
        final p = await Process.start(
          program,
          windowArguments(address, profile),
        );
        unawaited(p.stdout.drain<void>());
        unawaited(p.stderr.drain<void>());
        _window = p;
        return true;
      } on ProcessException {
        continue;
      }
    }
    return false;
  }

  /// Chiude la finestra aperta da [openWindow], e solo quella.
  Future<void> closeWindow() {
    final p = _window;
    _window = null;
    if (p == null) return _closing ?? Future.value();
    p.kill();
    return _closing = p.exitCode
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            p.kill(ProcessSignal.sigkill);
            return 0;
          },
        )
        .then((_) {});
  }

  /// Canale scritto nel runner di Windows (`windows/runner/drm_view.cpp`).
  static const channel = MethodChannel('palinsestra/drm');

  /// [failed]: il riquadro dentro l'app non è partito.
  void listen(void Function() failed) {
    if (!Platform.isWindows) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'failed') failed();
    });
  }

  Future<DrmPlace> place() async {
    if (Platform.isAndroid) return DrmPlace.embedded;
    if (Platform.isIOS) return DrmPlace.nowhere;
    if (Platform.isWindows) {
      try {
        if (await channel.invokeMethod<bool>('available') ?? false) {
          return DrmPlace.embedded;
        }
      } on PlatformException {
        // Si passa al browser.
      } on MissingPluginException {
        // Idem.
      }
    }
    return DrmPlace.browser;
  }

  /// Apre [address] nel browser predefinito.
  /// (su Android nell'app che lo gestisce, per esempio quella di YouTube).
  Future<void> openBrowser(Uri address) async {
    if (Platform.isAndroid) {
      if (await channel.invokeMethod<bool>('open', '$address') ?? false) return;
      throw StateError('nessuna app lo apre');
    }
    final (command, args) = Platform.isWindows
        ? ('rundll32', ['url.dll,FileProtocolHandler', '$address'])
        : (Platform.isMacOS ? 'open' : 'xdg-open', ['$address']);
    final p = await Process.start(command, args);
    // Le uscite vanno lette, altrimenti il processo si può bloccare.
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
  }

  Future<List<int>> asset(String name) async {
    final data = await rootBundle.load('assets/drm/$name');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// Canale che non si può vedere, con il motivo per l'utente.
final class DrmFailure {
  const DrmFailure(this.message, {this.retry = false});

  final String message;

  /// Riprovare più tardi può servire (rete, server occupato).
  final bool retry;
}

/// Motore dei canali protetti: una pagina locale con il lettore Shaka, che
/// usa il modulo DRM **ufficiale** del browser. L'app non vede mai né chiavi
/// né immagini decifrate, quindi niente istantanee e niente registrazioni.
///
/// La stessa strada serve per YouTube e Twitch: una pagina locale con il loro
/// lettore ufficiale, che si fa comandare solo pausa e volume.
final class DrmEngine implements PlaybackEngine {
  DrmEngine({this.host = const DrmHost()});

  final DrmHost host;

  /// Dove sta il video del canale attuale (`null` = nessun canale protetto).
  final place = ValueNotifier<DrmPlace?>(null);

  /// Vero quando il video è una finestra di Windows sopra quella dell'app.
  final onTop = ValueNotifier<bool>(false);

  /// La pagina aspetta un clic dell'utente (succede nei browser).
  final waitingForClick = ValueNotifier<bool>(false);

  /// YouTube e Twitch si aprono nella loro app o pagina: con l'interfaccia per
  /// la TV, perché i loro lettori incorporati non seguono il telecomando.
  bool Function()? preferOutside;

  DrmGateway? _gateway;
  Future<DrmGateway>? _starting;
  DrmSession? _session;
  OfficialVideo? _official;
  String _title = '';
  bool _paused = false;

  bool get _open => _session != null || _official != null;

  /// Canale di YouTube o Twitch aperto adesso.
  OfficialVideo? get official => _official;
  var _opened = 0;
  Timer? _patience;
  Map<String, Object?> _status = const {};
  Map<String, Object?> _tracks = const {};
  bool _reported = false;

  double _volume = 100;
  Duration _buffer = Duration.zero;
  bool _low = false;
  List<String> _audio = const [];
  List<String> _subtitle = const [];
  VideoAspect _aspect = VideoAspect.auto;

  final _errors = StreamController<String>.broadcast();
  final _failures = StreamController<DrmFailure>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _ended = StreamController<void>.broadcast();

  /// Indirizzo della pagina, per chi la mostra dentro l'app.
  Uri? get address =>
      _official == null ? _gateway?.address : _gateway?.officialAddress;

  Stream<DrmFailure> get failures => _failures.stream;

  @override
  Stream<String> get errors => _errors.stream;
  @override
  Stream<bool> get buffering => _buffering.stream;
  @override
  Stream<void> get ended => _ended.stream;

  /// Un indirizzo in chiaro non passa mai di qui.
  @override
  Future<void> open(String url, {Map<String, String> headers = const {}}) =>
      throw UnsupportedError('Solo canali protetti');

  Future<void> openProtected(DrmSession session) async {
    final turn = ++_opened;
    _official = null;
    _session = session;
    _reported = false;
    var where = await host.place();
    if (where == DrmPlace.embedded && !_embeddedWorks) where = DrmPlace.browser;
    if (turn != _opened) return;
    if (where == DrmPlace.nowhere) {
      return _fail(
        'Canale protetto da ${session.drm.label}: su questo sistema non si '
        'può vedere',
      );
    }
    await _show(where, turn);
  }

  /// Il lettore ufficiale del servizio, o la sua app se qui non si può.
  Future<void> openOfficial(OfficialVideo video, {String title = ''}) async {
    final turn = ++_opened;
    _session = null;
    _official = video;
    _title = title;
    _reported = false;
    _paused = false;
    var where = await host.place();
    if (where == DrmPlace.embedded && !_embeddedWorks) where = DrmPlace.browser;
    if (turn != _opened) return;
    if (!video.embeddable || (preferOutside?.call() ?? false)) {
      where = DrmPlace.outside;
    }
    if (where == DrmPlace.nowhere) {
      return _fail(
        'I canali di ${video.service.label} su questo sistema non si possono '
        'aprire da qui: l\'indirizzo è in «Mostra link»',
      );
    }
    if (where != DrmPlace.outside) return _show(where, turn);
    _patience?.cancel();
    _gateway?.stop();
    place.value = where;
    onTop.value = false;
    try {
      await host.openBrowser(video.page);
      if (turn == _opened) _buffering.add(false);
    } on Object {
      if (turn != _opened) return;
      // Una TV senza l'app né un browser: resta il lettore dentro Palinsestra.
      if (video.embeddable && await host.place() == DrmPlace.embedded) {
        if (turn == _opened) await _show(DrmPlace.embedded, turn);
        return;
      }
      _fail('Non riesco ad aprire ${video.service.label}');
    }
  }

  /// Apre la pagina (o l'app) ufficiale del canale; qui si mette in pausa.
  Future<void> openPage() async {
    final video = _official;
    if (video == null) return;
    await host.openBrowser(video.page);
    if (place.value != DrmPlace.outside) _command('pause', true);
  }

  bool _noRoom = false;

  /// Non c'è lo spazio minimo che il servizio chiede: il lettore non si mostra
  /// e non è un errore.
  void noRoom() {
    _noRoom = true;
    _patience?.cancel();
    _buffering.add(false);
  }

  /// App in secondo piano: i lettori ufficiali non devono suonare di nascosto.
  void setVisible(bool visible) {
    if (_official != null && !_paused) _command('pause', !visible);
  }

  Future<void> _show(DrmPlace where, int turn) async {
    final session = _session, video = _official;
    _reported = false;
    _status = const {};
    _tracks = const {};
    waitingForClick.value = false;
    final DrmGateway gateway;
    try {
      gateway = await (_starting ??= _start());
    } on Object {
      _starting = null;
      if (turn == _opened) _fail('Il lettore ${_kind()} non parte');
      return;
    }
    if (turn != _opened) return;
    // Le due pagine hanno indirizzi diversi: chi le mostra deve accorgersene.
    if (_shownOfficial != (video != null)) place.value = null;
    _shownOfficial = video != null;
    if (video != null) {
      gateway.openOfficial(
        video,
        title: _title,
        options: {'volume': _volume, 'paused': _paused},
      );
    } else {
      gateway.open(
        session!,
        options: {
          'volume': _volume,
          'audio': _audio,
          'subtitle': _subtitle,
          'buffer': _buffer.inSeconds,
          'low': _low,
          'aspect': _aspect.name,
        },
      );
    }
    final browser = where == DrmPlace.browser;
    // Il browser già aperto si riusa: niente pagine nuove a ogni canale.
    final launch = browser && !(place.value == where && gateway.connected);
    place.value = where;
    // I lettori ufficiali non vanno coperti, nemmeno dai comandi.
    onTop.value =
        where == DrmPlace.embedded && (Platform.isWindows || video != null);
    _patience?.cancel();
    if (launch) {
      try {
        await showBrowser();
      } on Object {
        if (turn == _opened) {
          _fail('Non riesco ad aprire il browser, che serve per questo canale');
        }
        return;
      }
      if (turn != _opened) return;
    }
    _patience = Timer(Duration(seconds: browser ? 60 : 25), () {
      if (turn == _opened && !gateway.connected) {
        _fail(
          browser
              ? 'La pagina del canale non si è aperta'
              : 'Il lettore ${_kind()} non risponde',
          retry: true,
        );
      }
    });
  }

  bool _shownOfficial = false;

  String _kind() => switch (_official) {
    final v? => 'di ${v.service.label}',
    _ => 'dei canali protetti',
  };

  Future<DrmGateway> _start() async {
    final g = await DrmGateway.start(host.asset);
    g.events.listen(_onEvent);
    host.listen(_onNoView);
    return _gateway = g;
  }

  /// WebView2 c'è ma non parte: resta il browser.
  void _onNoView() {
    _embeddedWorks = false;
    if (_open && place.value == DrmPlace.embedded) {
      unawaited(_show(DrmPlace.browser, _opened));
    }
  }

  bool _embeddedWorks = true;

  /// La pagina sta in una finestra sua, non in una scheda del browser.
  final inWindow = ValueNotifier<bool>(false);
  bool _windowWorks = true;

  /// Si sta aprendo la pagina: se intanto si chiude quella di prima, va bene.
  bool _launching = false;

  /// (Ri)apre la pagina: in una finestra sua, o nel browser predefinito.
  Future<void> showBrowser() async {
    final page = address!.replace(query: 'browser');
    _launching = true;
    try {
      inWindow.value = _windowWorks && await host.openWindow(page);
      if (!inWindow.value) await host.openBrowser(page);
    } on Object {
      _launching = false;
      rethrow;
    }
  }

  void _onEvent(Map<String, Object?> e) {
    if (!_open) return;
    switch (e['ev']) {
      case 'connected':
        _launching = false;
        _noRoom = false;
        _patience?.cancel();
      case 'disconnected':
        // Riquadro tolto apposta: torna quando c'è di nuovo spazio.
        if (_official != null && _noRoom) return;
        if (_launching) return;
        if (place.value == DrmPlace.browser) {
          // Sul Mac chiudere la finestra non chiude il programma.
          unawaited(host.closeWindow());
          _fail(
            inWindow.value
                ? 'La finestra del canale è stata chiusa'
                : 'La pagina del canale nel browser è stata chiusa',
          );
        } else if (place.value == DrmPlace.embedded) {
          // Il riquadro si toglie: al prossimo tentativo se ne crea uno nuovo.
          place.value = null;
          onTop.value = false;
          _fail('Il lettore ${_kind()} si è chiuso', retry: true);
        }
      // Il lettore ufficiale c'è: da qui in poi parla lui (pubblicità, avvisi).
      case 'ready':
        _buffering.add(false);
      case 'failed':
        _fail(_officialProblem('${e['why']}'), retry: e['why'] == 'network');
      case 'playing':
        waitingForClick.value = false;
        _buffering.add(false);
      case 'buffering':
        if (e['on'] == true) _buffering.add(true);
      case 'blocked':
        waitingForClick.value = true;
      case 'ended':
        _ended.add(null);
      case 'status':
        _status = e;
      case 'tracks':
        _tracks = e;
      case 'refused':
        _fail(
          'La playlist porta chiavi che chi trasmette non ha pubblicato: '
          'questo canale va visto con una licenza regolare',
        );
      case 'error':
        _onError((e['code'] as num?)?.toInt() ?? 0, e['status']);
    }
  }

  String _officialProblem(String why) {
    final v = _official!, name = v.service.label;
    return switch (why) {
      'offline' => 'Il canale $name adesso non trasmette',
      'ended' => 'La trasmissione su $name è finita',
      'missing' => 'Il video su $name non c\'è più, o è privato',
      'embedding' =>
        'Chi trasmette non lo lascia vedere fuori da $name: aprilo lì',
      'network' => '$name non risponde',
      _ =>
        v.kind == OfficialKind.live
            ? 'Il canale $name non parte: forse adesso non trasmette'
            : 'Il lettore di $name non riesce ad aprirlo',
    };
  }

  void _onError(int code, Object? status) {
    if (_reported) return;
    final session = _session;
    if (session == null) return;
    // 6000/6001/6020: nel riquadro manca il modulo che la sorgente chiede. Su
    // Windows il browser può averlo (Widevine sta in Edge, Chrome e Firefox).
    if (const {6000, 6001, 6020}.contains(code)) {
      if (place.value == DrmPlace.embedded && Platform.isWindows) {
        unawaited(_show(DrmPlace.browser, _opened));
        return;
      }
      if (place.value == DrmPlace.browser && inWindow.value) {
        // Il browser predefinito può avere il modulo che qui manca.
        _windowWorks = false;
        _launching = true;
        place.value = null;
        final turn = _opened;
        unawaited(
          host.closeWindow().then((_) async {
            if (turn == _opened) await _show(DrmPlace.browser, turn);
          }),
        );
        return;
      }
      return _fail(
        'Manca il modulo ${session.drm.label} ufficiale'
        '${place.value == DrmPlace.browser ? ': prova con Chrome, Edge o Firefox come browser predefinito' : ' su questo dispositivo'}',
      );
    }
    _fail(
      describeDrmError(code, status is num ? status.toInt() : null),
      retry: code < 4000 && !(status is num && status >= 400 && status < 500),
    );
  }

  void _fail(String message, {bool retry = false}) {
    if (_reported) return;
    _reported = true;
    _patience?.cancel();
    _failures.add(DrmFailure(message, retry: retry));
  }

  @override
  Future<void> stop() async {
    _opened++;
    _session = null;
    _official = null;
    _patience?.cancel();
    place.value = null;
    onTop.value = false;
    waitingForClick.value = false;
    _launching = false;
    _gateway?.stop();
    unawaited(host.closeWindow());
  }

  void _command(String name, Object? value) {
    if (_open) _gateway?.command(name, value);
  }

  @override
  Future<void> setVolume(double percent) async {
    _volume = percent;
    _command('volume', percent);
  }

  @override
  Future<void> setPaused(bool paused) async {
    _paused = paused;
    _command('pause', paused);
  }

  void setAspect(VideoAspect aspect) {
    _aspect = aspect;
    _command('aspect', aspect.name);
  }

  @override
  Future<void> setBuffer(Duration ahead) async => _buffer = ahead;

  @override
  Future<void> setLowQuality(bool low) async {
    _low = low;
    _command('low', low);
  }

  @override
  Future<void> setPreferredLanguages({
    required List<String> audio,
    required List<String> subtitle,
  }) async {
    _audio = audio;
    _subtitle = subtitle;
    _command('languages', {'audio': audio, 'subtitle': subtitle});
  }

  // Decidono il browser e il modulo DRM.
  @override
  Future<void> setHardwareDecoding(bool enabled) async {}
  @override
  Future<void> setDeinterlace(bool enabled) async {}
  @override
  Future<void> setVolumeNormalization(bool enabled) async {}
  @override
  Future<void> setAudioOutput(
    AudioOutput output, {
    bool passthrough = false,
  }) async {}
  @override
  Future<void> setTimeshift(int megabytes) async {}

  /// Il video protetto non si copia, nemmeno un fotogramma.
  @override
  Future<Uint8List?> screenshot() async => null;

  static Duration _time(Object? seconds) => Duration(
    milliseconds: seconds is num && seconds.isFinite
        ? (seconds * 1000).round()
        : 0,
  );

  @override
  Future<Timeline?> timeline() async {
    final s = _status;
    final t = Timeline(
      position: _time(s['position']),
      start: _time(s['start']),
      end: _time(s['end']),
      live: s['live'] == true,
    );
    return t.end - t.start < const Duration(seconds: 1) ? null : t;
  }

  @override
  Future<void> seekTo(Duration position) async =>
      _command('seek', position.inMilliseconds / 1000);

  @override
  Future<void> seekBy(Duration delta) async =>
      seekTo(_time(_status['position']) + delta);

  @override
  Future<StreamStats> stats() async {
    final s = _status;
    int? whole(String key) => (s[key] as num?)?.toInt();
    double? real(String key) => (s[key] as num?)?.toDouble();
    return StreamStats(
      width: whole('width'),
      height: whole('height'),
      fps: real('fps'),
      videoCodec: s['videoCodec'] as String?,
      audioCodec: s['audioCodec'] as String?,
      audioChannels: whole('channels'),
      videoBitrate: real('videoBitrate'),
      audioBitrate: real('audioBitrate'),
      buffer: s.isEmpty ? null : _time(s['buffer']),
      drm: switch (s['system']) {
        final String id => DrmSystem.parse(id)?.label ?? id,
        _ => null,
      },
    );
  }

  @override
  Future<List<MediaTrack>> tracks() async => [
    for (final (key, kind) in const [
      ('video', TrackKind.video),
      ('audio', TrackKind.audio),
      ('text', TrackKind.subtitle),
    ])
      for (final t in _tracks[key] as List<Object?>? ?? const [])
        if (t is Map)
          MediaTrack(
            kind: kind,
            id: '${t['id']}',
            title: t['title'] as String?,
            language: t['language'] as String?,
            codec: t['codec'] as String?,
            height: (t['height'] as num?)?.toInt(),
            bitrate: (t['bitrate'] as num?)?.toInt(),
            selected: t['on'] == true,
          ),
  ];

  @override
  Future<void> selectTrack(TrackKind kind, String? id) async =>
      _command('track', {
        'kind': switch (kind) {
          TrackKind.subtitle => 'text',
          _ => kind.name,
        },
        'track': id,
      });

  @override
  Future<void> dispose() async {
    await stop();
    await host.closeWindow();
    await _gateway?.close();
  }
}

/// Codici di Shaka Player in parole semplici.
String describeDrmError(int code, int? status) => switch (code) {
  6007 when status == 401 || status == 403 =>
    'Licenza negata: il servizio dice che non hai accesso a questo canale',
  6007 => 'Il server delle licenze non risponde${_code(status)}',
  6008 => 'Il server delle licenze ha mandato una risposta non valida',
  6012 => 'Manca l\'indirizzo della licenza per il DRM usato da questo canale',
  6014 => 'La licenza di questo canale è scaduta',
  6015 => 'Il servizio vuole un certificato che la playlist non contiene',
  4012 =>
    'Qualità non permessa dal modulo DRM di questo dispositivo o dallo schermo',
  >= 6000 && < 7000 =>
    'Il modulo DRM non è riuscito ad aprire il canale (codice $code)',
  >= 4000 && < 5000 => 'Formato del canale protetto non gestito (codice $code)',
  >= 3000 && < 4000 => 'Il video protetto non è leggibile (codice $code)',
  1001 when status == 401 || status == 403 =>
    'La sorgente non dà accesso a questo canale',
  >= 1000 && < 2000 => 'La sorgente del canale non risponde${_code(status)}',
  _ => 'Canale protetto non disponibile (codice $code)',
};

String _code(int? status) =>
    status == null || status == 0 ? '' : ' (codice $status)';
