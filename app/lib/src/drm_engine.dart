// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart'
    show DrmSystem, OfficialKind, OfficialVideo;
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

import 'audio_output.dart';
import 'playback.dart';
import 'stream_stats.dart';
import 'tracks.dart';

/// Where the protected player is shown.
enum DrmPlace {
  /// Inside the app (WebView2 on Windows, system WebView on Android).
  embedded,

  /// In the computer's browser, controlled by the app.
  browser,

  /// In the YouTube or Twitch app, or on its official page.
  outside,

  /// The system has no DRM module the app can use.
  nowhere,
}

/// Parts that depend on the system (fakes in the tests).
class DrmHost {
  const DrmHost({this.windowProfile, this.notes, this.browsers});

  /// File with the steps of Apple's protected channels, to understand why one
  /// does not start (`null` = none). Never addresses, keys or credentials.
  final String? notes;

  void note(String line, {bool first = false}) {
    final path = notes;
    if (path == null) return;
    try {
      final file = File(path);
      final again = first && file.existsSync() && file.lengthSync() > 100000;
      file.writeAsStringSync(
        '${DateTime.now().toIso8601String()} $line\n',
        mode: again ? FileMode.write : FileMode.append,
      );
    } on FileSystemException {
      // The notes are only a help.
    }
  }

  /// Folder of the browser used as a window without bars (`null` = never):
  /// separate from the everyday one, so it opens and closes on its own.
  final String? windowProfile;

  /// Programs that can show the window (`null` = [windowBrowsers]).
  final List<String>? browsers;

  /// The window, also while it is starting (`null` inside = it did not start).
  static Future<Process?>? _window;
  static Future<void>? _closing;

  /// Grows at every opening and closing: a window no longer wanted does not
  /// start.
  static int _requests = 0;

  /// Browsers with the Widevine module that can show a single page, with no
  /// tabs or address. On Windows the in-app frame does the job.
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
    // The app opens the window because the user chose a channel.
    '--autoplay-policy=no-user-gesture-required',
    // No password is saved here: no keychain prompts.
    if (Platform.isMacOS) '--use-mock-keychain' else '--password-store=basic',
  ];

  /// Opens [address] in a window of its own. False if there is no suitable
  /// browser; true also if meanwhile it was closed, or another one was asked
  /// for.
  Future<bool> openWindow(Uri address) async {
    final profile = windowProfile;
    if (profile == null) return false;
    final programs = (browsers ?? windowBrowsers())
        .where((program) => File(program).existsSync())
        .toList();
    if (programs.isEmpty) return false;
    final closing = closeWindow();
    final request = _requests;
    Future<Process?> start() async {
      await closing;
      for (final program in programs) {
        if (request != _requests) return null;
        try {
          final p = await Process.start(
            program,
            windowArguments(address, profile),
          );
          unawaited(p.stdout.drain<void>());
          unawaited(p.stderr.drain<void>());
          return p;
        } on ProcessException {
          continue;
        }
      }
      return null;
    }

    return await (_window = start()) != null || request != _requests;
  }

  /// Closes the window opened by [openWindow], and only that one: also if it is
  /// still starting.
  Future<void> closeWindow() {
    _requests++;
    final window = _window;
    _window = null;
    if (window == null) return _closing ?? Future.value();
    return _closing = window.then((p) async {
      if (p == null) return;
      p.kill();
      await p.exitCode.timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          p.kill(ProcessSignal.sigkill);
          return 0;
        },
      );
    });
  }

  /// Channel written in the Windows runner (`windows/runner/drm_view.cpp`).
  static const channel = MethodChannel('palinsestra/drm');

  /// [failed]: the in-app frame did not start.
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
        // Falls back to the browser.
      } on MissingPluginException {
        // Same here.
      }
    }
    return DrmPlace.browser;
  }

  /// The app can show Apple's protection (FairPlay) inside itself: the
  /// system's web view has that module, and no Widevine.
  bool get apple => Platform.isMacOS;

  static final _appleStreams = AppleStreams();

  Future<DrmSession?> appleStream(String url, String title) =>
      _appleStreams.find(url, title: title);

  /// Opens [address] in the default browser (on Android in the app that handles
  /// it, for example YouTube's).
  Future<void> openBrowser(Uri address) async {
    if (Platform.isAndroid) {
      if (await channel.invokeMethod<bool>('open', '$address') ?? false) return;
      throw StateError(tr('no app opens it', 'nessuna app lo apre'));
    }
    final (command, args) = Platform.isWindows
        ? ('rundll32', ['url.dll,FileProtocolHandler', '$address'])
        : (Platform.isMacOS ? 'open' : 'xdg-open', ['$address']);
    final p = await Process.start(command, args);
    // The outputs must be read, otherwise the process may block.
    unawaited(p.stdout.drain<void>());
    unawaited(p.stderr.drain<void>());
  }

  Future<List<int>> asset(String name) async {
    final data = await rootBundle.load('assets/drm/$name');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// Channel that cannot be watched, with the reason for the user.
final class DrmFailure {
  const DrmFailure(this.message, {this.retry = false, this.closed = false});

  final String message;

  /// Trying again later may help (network, busy server).
  final bool retry;

  /// The user closed the window or the page: nothing else opens by itself.
  final bool closed;
}

/// Engine for protected channels: a local page with the Shaka player, which
/// uses the browser's **official** DRM module. The app never sees keys or
/// decrypted pictures, hence no screenshots and no recordings.
///
/// The same route serves YouTube and Twitch: a local page with their official
/// player, which only lets itself be paused and have its volume set.
final class DrmEngine implements PlaybackEngine {
  DrmEngine({
    this.host = const DrmHost(),
    this.stallLimit = const Duration(seconds: 30),
  });

  final DrmHost host;

  /// How long a live channel may stay still before it counts as broken: the
  /// page would go on asking for it without end.
  final Duration stallLimit;

  /// Where the current channel's video is (`null` = no protected channel).
  final place = ValueNotifier<DrmPlace?>(null);

  /// True when the video is a Windows window above the app's.
  final onTop = ValueNotifier<bool>(false);

  /// The page is waiting for a click from the user (it happens in browsers).
  final waitingForClick = ValueNotifier<bool>(false);

  /// YouTube and Twitch open in their own app or page: with the TV interface,
  /// because their embedded players do not follow the remote control.
  bool Function()? preferOutside;

  DrmGateway? _gateway;
  Future<DrmGateway>? _starting;
  DrmSession? _session;
  OfficialVideo? _official;
  String _title = '';
  bool _paused = false;

  bool get _open => _session != null || _official != null;

  /// YouTube or Twitch channel open right now.
  OfficialVideo? get official => _official;
  var _opened = 0;
  Timer? _patience;
  Map<String, Object?> _status = const {};
  Map<String, Object?> _tracks = const {};
  bool _reported = false;

  Timer? _stall;

  /// Why the page is waiting, if the source gave it an error.
  Map<String, Object?>? _hitch;

  double _volume = 100;
  Duration _buffer = Duration.zero;
  int? _limit;
  List<String> _audio = const [];
  List<String> _subtitle = const [];
  VideoAspect _aspect = VideoAspect.auto;

  final _errors = StreamController<String>.broadcast();
  final _failures = StreamController<DrmFailure>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _ended = StreamController<void>.broadcast();
  final _pauses = StreamController<bool>.broadcast();

  /// Address of the page, for whoever shows it inside the app.
  Uri? get address =>
      _official == null ? _gateway?.address : _gateway?.officialAddress;

  Stream<DrmFailure> get failures => _failures.stream;

  /// Paused or resumed from the page's own controls too.
  Stream<bool> get pauses => _pauses.stream;

  @override
  Stream<String> get errors => _errors.stream;
  @override
  Stream<bool> get buffering => _buffering.stream;
  @override
  Stream<void> get ended => _ended.stream;

  /// A clear address never goes through here.
  @override
  Future<void> open(String url, {Map<String, String> headers = const {}}) =>
      throw UnsupportedError(
        tr('Protected channels only', 'Solo canali protetti'),
      );

  /// Apple's protection, with the system's web view inside the app.
  bool _apple = false;
  bool _played = false;

  Future<DrmSession?> ownStream(String url, {String title = ''}) async {
    if (!host.apple || !_embeddedWorks || !AppleStreams.knows(url)) return null;
    final session = await host.appleStream(url, title);
    if (session == null) host.note('$title: no stream for Apple from its site');
    return session;
  }

  Future<void> openProtected(DrmSession session) async {
    final turn = ++_opened;
    _official = null;
    _session = session;
    _reported = false;
    _played = false;
    _paused = false;
    _apple = session.forApple && host.apple && _embeddedWorks;
    if (_apple) host.note('open ${session.title}', first: true);
    var where = _apple ? DrmPlace.embedded : await host.place();
    if (where == DrmPlace.embedded && !_embeddedWorks) where = DrmPlace.browser;
    if (turn != _opened) return;
    if (where == DrmPlace.nowhere) {
      return _fail(
        tr(
          'Channel protected by ${session.drm.label}: it cannot be watched '
              'on this system',
          'Canale protetto da ${session.drm.label}: su questo sistema non si '
              'può vedere',
        ),
      );
    }
    await _show(where, turn);
  }

  /// The service's official player, or its app if that is not possible here.
  Future<void> openOfficial(OfficialVideo video, {String title = ''}) async {
    final turn = ++_opened;
    _session = null;
    _apple = false;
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
        tr(
          '${video.service.label} channels cannot be opened from here on '
              'this system: the address is under “Show link”',
          'I canali di ${video.service.label} su questo sistema non si possono '
              'aprire da qui: l\'indirizzo è in «Mostra link»',
        ),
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
      // A TV with neither the app nor a browser: the player inside Palinsestra
      // remains.
      if (video.embeddable && await host.place() == DrmPlace.embedded) {
        if (turn == _opened) await _show(DrmPlace.embedded, turn);
        return;
      }
      _fail(
        tr(
          'Could not open ${video.service.label}',
          'Non riesco ad aprire ${video.service.label}',
        ),
      );
    }
  }

  /// Opens the channel's official page (or app); here playback pauses.
  Future<void> openPage() async {
    final video = _official;
    if (video == null) return;
    await host.openBrowser(video.page);
    if (place.value != DrmPlace.outside) _command('pause', true);
  }

  bool _noRoom = false;

  /// There is less than the minimum space the service requires: the player is
  /// not shown, and it is not an error.
  void noRoom() {
    _noRoom = true;
    _patience?.cancel();
    _buffering.add(false);
  }

  /// App in the background: the official players must not play unseen.
  void setVisible(bool visible) {
    if (_official != null && !_paused) _command('pause', !visible);
  }

  Future<void> _show(DrmPlace where, int turn) async {
    final session = _session, video = _official;
    _reported = false;
    _status = const {};
    _tracks = const {};
    _waiting(false);
    waitingForClick.value = false;
    final DrmGateway gateway;
    try {
      gateway = await (_starting ??= _start());
    } on Object {
      _starting = null;
      if (turn == _opened) {
        _fail(
          tr(
            'The ${_kind()} player does not start',
            'Il lettore ${_kind()} non parte',
          ),
        );
      }
      return;
    }
    if (turn != _opened) return;
    // The two pages have different addresses: whoever shows them must notice.
    if (_shownOfficial != (video != null)) {
      place.value = null;
      leavePage();
    }
    _shownOfficial = video != null;
    final browser = where == DrmPlace.browser;
    // A browser that is already open is reused: no new page for every channel.
    // A tab is still there after a clear channel too, a window of its own is
    // not.
    final tab = _inBrowser && !inWindow.value;
    final launch =
        browser &&
        !(gateway.connected && (tab || place.value == where)) &&
        !(tab && _tabLoading);
    // The page being left must not receive the channel meant for the next one.
    if (launch || !browser && _inBrowser) leavePage();
    if (!browser && _inBrowser) {
      _inBrowser = false;
      unawaited(host.closeWindow());
    }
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
          'limit': _limit,
          'aspect': _aspect.name,
        },
      );
    }
    // A new web view: the page of the previous one may still be closing.
    if (_apple) _launching = place.value != where;
    place.value = where;
    // The official players must not be covered, not even by the controls.
    onTop.value =
        where == DrmPlace.embedded && (Platform.isWindows || video != null);
    _patience?.cancel();
    if (launch) {
      try {
        await showBrowser();
      } on Object {
        if (turn == _opened) {
          _fail(
            tr(
              'Could not open the browser, which this channel needs',
              'Non riesco ad aprire il browser, che serve per questo canale',
            ),
          );
        }
        return;
      }
      if (turn != _opened) return;
    }
    final seconds = browser ? 60 : (_apple ? 18 : 25);
    _patience = Timer(Duration(seconds: seconds), () {
      if (turn == _opened && _apple && !_played && !_paused) {
        if (_otherwise()) return;
      }
      if (turn == _opened && !gateway.connected) {
        _fail(
          browser
              ? tr(
                  'The channel page did not open',
                  'La pagina del canale non si è aperta',
                )
              : tr(
                  'The ${_kind()} player does not answer',
                  'Il lettore ${_kind()} non risponde',
                ),
          retry: true,
        );
      }
    });
  }

  bool _shownOfficial = false;

  String _kind() => switch (_official) {
    final v? => tr('for ${v.service.label}', 'di ${v.service.label}'),
    _ => tr('for protected channels', 'dei canali protetti'),
  };

  Future<DrmGateway> _start() async {
    final g = await DrmGateway.start(host.asset);
    g.events.listen(_onEvent);
    host.listen(_onNoView);
    return _gateway = g;
  }

  /// Apple's stream does not start: the other way of opening the channel, if
  /// there is one. Once it has been seen it is a hitch like any other.
  bool _otherwise() {
    final other = _session?.otherwise;
    if (!_apple || _played || other == null) return false;
    host.note('no pictures: the other way');
    _opened++;
    _apple = false;
    _session = null;
    _patience?.cancel();
    _launching = false;
    place.value = null;
    // The web view must not receive a stream it has no module for.
    _gateway
      ?..stop()
      ..release();
    other();
    return true;
  }

  /// WebView2 is there but does not start: the browser remains.
  void _onNoView() {
    _embeddedWorks = false;
    if (_open && place.value == DrmPlace.embedded) {
      unawaited(_show(DrmPlace.browser, _opened));
    }
  }

  bool _embeddedWorks = true;

  /// The page is in a window of its own, not in a browser tab.
  final inWindow = ValueNotifier<bool>(false);
  bool _windowWorks = true;

  /// The page is opening: if the previous one closes meanwhile, that is fine.
  bool _launching = false;

  /// The last page opened is in the browser, not inside the app.
  bool _inBrowser = false;

  /// When a tab was asked for that has not connected yet.
  DateTime? _tabAsked;
  bool get _tabLoading =>
      _tabAsked != null &&
      DateTime.now().difference(_tabAsked!) < const Duration(seconds: 10);

  /// (Re)opens the page: in a window of its own, or in the default browser.
  Future<void> showBrowser() async {
    final page = address!.replace(query: 'browser');
    _launching = true;
    _inBrowser = true;
    try {
      inWindow.value = _windowWorks && await host.openWindow(page);
      if (!inWindow.value) {
        _tabAsked = DateTime.now();
        await host.openBrowser(page);
      }
    } on Object {
      _launching = false;
      _tabAsked = null;
      rethrow;
    }
  }

  /// The next opening takes a new page, even if this one is still there.
  void leavePage() {
    _tabAsked = null;
    _gateway?.release();
  }

  /// A live channel that stays still for [stallLimit] is reported. Paused, or
  /// with a film (the page reports those by itself), it goes on waiting.
  void _waiting(bool on) {
    if (on) {
      _stall ??= Timer(stallLimit, _stalled);
      return;
    }
    _stall?.cancel();
    _stall = null;
    _hitch = null;
  }

  void _stalled() {
    final hitch = _hitch;
    final live = _status['live'] == true || hitch?['live'] == true;
    if (_paused || waitingForClick.value || !live) {
      _stall = Timer(stallLimit, _stalled);
      return;
    }
    // Left alone the page could start playing again under the error.
    _gateway?.stop();
    _fail(
      describeDrmError(
        (hitch?['code'] as num?)?.toInt() ?? 1002,
        (hitch?['status'] as num?)?.toInt(),
      ),
      retry: true,
    );
  }

  void _onEvent(Map<String, Object?> e) {
    if (e['ev'] == 'connected') _tabAsked = null;
    if (!_open) return;
    if (_apple) {
      switch (e['ev']) {
        case 'trace':
          host.note('  ${e['what']}');
        case 'error':
          host.note('  failed: ${e['code']} ${e['status'] ?? ''}');
        case 'connected' || 'disconnected' || 'playing' || 'blocked':
          host.note('  ${e['ev']}');
      }
    }
    switch (e['ev']) {
      case 'connected':
        _launching = false;
        _noRoom = false;
        // Apple's stream has another way to fall back on: wait for pictures.
        if (!_apple || _session?.otherwise == null) _patience?.cancel();
      case 'disconnected':
        // Frame removed on purpose: it comes back when there is room again.
        if (_official != null && _noRoom) return;
        if (_launching) return;
        if (place.value == DrmPlace.browser) {
          // On a Mac closing the window does not close the program.
          unawaited(host.closeWindow());
          // Even after an error, or the next attempt would reopen it.
          _reported = false;
          _fail(
            closed: true,
            inWindow.value
                ? tr(
                    'The channel window was closed',
                    'La finestra del canale è stata chiusa',
                  )
                : tr(
                    'The channel page in the browser was closed',
                    'La pagina del canale nel browser è stata chiusa',
                  ),
          );
        } else if (place.value == DrmPlace.embedded) {
          // The frame is removed: the next attempt creates a new one.
          place.value = null;
          onTop.value = false;
          if (_otherwise()) return;
          _fail(
            tr(
              'The ${_kind()} player closed',
              'Il lettore ${_kind()} si è chiuso',
            ),
            retry: true,
          );
        }
      // The official player is there: from here on it does the talking (ads,
      // notices).
      case 'ready':
        _buffering.add(false);
      case 'failed':
        _fail(_officialProblem('${e['why']}'), retry: e['why'] == 'network');
      case 'playing':
        waitingForClick.value = false;
        _played = true;
        _launching = false;
        _patience?.cancel();
        _waiting(false);
        _buffering.add(false);
      case 'buffering':
        final on = e['on'] == true;
        _waiting(on);
        // Before the first picture "no longer waiting" is not "playing" yet.
        if (on || _played) _buffering.add(on);
      case 'hitch':
        if (_stall != null) _hitch = e;
      case 'paused':
        _paused = e['on'] == true;
        _pauses.add(_paused);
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
          tr(
            'The playlist carries keys the broadcaster has not published: '
                'this channel must be watched with a proper licence',
            'La playlist porta chiavi che chi trasmette non ha pubblicato: '
                'questo canale va visto con una licenza regolare',
          ),
        );
      case 'error':
        _onError((e['code'] as num?)?.toInt() ?? 0, e['status']);
    }
  }

  String _officialProblem(String why) {
    final v = _official!, name = v.service.label;
    return switch (why) {
      'offline' => tr(
        'The $name channel is not broadcasting right now',
        'Il canale $name adesso non trasmette',
      ),
      'ended' => tr(
        'The broadcast on $name is over',
        'La trasmissione su $name è finita',
      ),
      'missing' => tr(
        'The video on $name is no longer there, or is private',
        'Il video su $name non c\'è più, o è privato',
      ),
      'embedding' => tr(
        'The broadcaster does not allow watching it outside $name: open '
            'it there',
        'Chi trasmette non lo lascia vedere fuori da $name: aprilo lì',
      ),
      'network' => tr('$name does not answer', '$name non risponde'),
      _ =>
        v.kind == OfficialKind.live
            ? tr(
                'The $name channel does not start: perhaps it is not broadcasting '
                    'right now',
                'Il canale $name non parte: forse adesso non trasmette',
              )
            : tr(
                'The $name player cannot open it',
                'Il lettore di $name non riesce ad aprirlo',
              ),
    };
  }

  void _onError(int code, Object? status) {
    if (_reported) return;
    final session = _session;
    if (session == null) return;
    if (_apple) {
      // This Mac cannot do it (a virtual one, for instance): do not insist.
      if (!_played && const {6000, 6001, 6006, 6020}.contains(code)) {
        _embeddedWorks = false;
      }
      if (_otherwise()) return;
      // The licence lasts a day, and its access token one hour: opening again
      // gets new ones.
      if (_played) {
        return _fail(
          describeDrmError(code, status is num ? status.toInt() : null),
          retry: true,
        );
      }
    }
    // 6000/6001/6020: the frame lacks the module the source asks for. On
    // Windows the browser may have it (Widevine is in Edge, Chrome and
    // Firefox).
    if (const {6000, 6001, 6020}.contains(code)) {
      if (place.value == DrmPlace.embedded && Platform.isWindows) {
        unawaited(_show(DrmPlace.browser, _opened));
        return;
      }
      if (place.value == DrmPlace.browser && inWindow.value) {
        // The default browser may have the module that is missing here.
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
        tr(
          'The official ${session.drm.label} module is missing${place.value == DrmPlace.browser ? ': try with Chrome, Edge or Firefox as the default browser' : ' on this device'}',
          'Manca il modulo ${session.drm.label} ufficiale'
              '${place.value == DrmPlace.browser ? ': prova con Chrome, Edge o Firefox come browser predefinito' : ' su questo dispositivo'}',
        ),
      );
    }
    _fail(
      describeDrmError(code, status is num ? status.toInt() : null),
      retry: code < 4000 && !(status is num && status >= 400 && status < 500),
    );
  }

  void _fail(String message, {bool retry = false, bool closed = false}) {
    if (_reported) return;
    _reported = true;
    _patience?.cancel();
    _waiting(false);
    _failures.add(DrmFailure(message, retry: retry, closed: closed));
  }

  @override
  Future<void> stop() async {
    _opened++;
    _session = null;
    _apple = false;
    _official = null;
    _patience?.cancel();
    _waiting(false);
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
  Future<void> setQualityLimit(int? max) async {
    if (max == _limit) return;
    _limit = max;
    _command('limit', max);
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

  // The browser and the DRM module decide.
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

  /// Protected video cannot be copied, not even a single frame.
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
      limit: _limit,
      qualities: switch (_tracks['video']) {
        final List<Object?> all when all.isNotEmpty => all.length,
        _ => null,
      },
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

/// Shaka Player codes in plain words.
String describeDrmError(int code, int? status) => switch (code) {
  6007 when status == 401 || status == 403 => tr(
    'Licence denied: the service says you do not have access to this '
        'channel',
    'Licenza negata: il servizio dice che non hai accesso a questo canale',
  ),
  6007 => tr(
    'The licence server does not answer${_code(status)}',
    'Il server delle licenze non risponde${_code(status)}',
  ),
  6008 => tr(
    'The licence server sent an invalid response',
    'Il server delle licenze ha mandato una risposta non valida',
  ),
  6012 => tr(
    'The licence address for the DRM used by this channel is missing',
    'Manca l\'indirizzo della licenza per il DRM usato da questo canale',
  ),
  6014 => tr(
    'The licence of this channel has expired',
    'La licenza di questo canale è scaduta',
  ),
  6015 => tr(
    'The service wants a certificate the playlist does not contain',
    'Il servizio vuole un certificato che la playlist non contiene',
  ),
  4012 => tr(
    'Quality not allowed by the DRM module of this device or by the screen',
    'Qualità non permessa dal modulo DRM di questo dispositivo o dallo schermo',
  ),
  >= 6000 && < 7000 => tr(
    'The DRM module could not open the channel (code $code)',
    'Il modulo DRM non è riuscito ad aprire il canale (codice $code)',
  ),
  >= 4000 && < 5000 => tr(
    'Protected channel format not supported (code $code)',
    'Formato del canale protetto non gestito (codice $code)',
  ),
  >= 3000 && < 4000 => tr(
    'The protected video cannot be read (code $code)',
    'Il video protetto non è leggibile (codice $code)',
  ),
  1001 when status == 401 || status == 403 => tr(
    'The source does not give access to this channel',
    'La sorgente non dà accesso a questo canale',
  ),
  >= 1000 && < 2000 => tr(
    'The channel source does not answer${_code(status)}',
    'La sorgente del canale non risponde${_code(status)}',
  ),
  _ => tr(
    'Protected channel not available (code $code)',
    'Canale protetto non disponibile (codice $code)',
  ),
};

String _code(int? status) => status == null || status == 0
    ? ''
    : tr(' (code $status)', ' (codice $status)');
