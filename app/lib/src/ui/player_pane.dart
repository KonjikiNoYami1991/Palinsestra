// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math' show min;

import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerHoverEvent, PointerScrollEvent;
import 'package:library_core/library_core.dart'
    show ChannelNode, ChannelVariant;
import 'package:material_ui/material_ui.dart';

import '../folders.dart';
import '../local_recorder.dart';
import '../media_library.dart';
import '../pip.dart';
import '../pip_layout.dart';
import '../playback.dart';
import '../settings.dart';
import '../sleep_timer.dart';
import '../stream_stats.dart';
import '../vpn.dart';
import '../window.dart';
import 'context_menu.dart';
import 'drm_surface.dart';
import 'home_page.dart' show ChannelLogo;
import 'official_pane.dart';
import 'pip_view.dart';
import 'record_now.dart';
import 'screenshot.dart';
import 'stream_info_panel.dart';
import 'theme.dart';
import 'touch_gestures.dart';
import 'touch_scope.dart';
import 'tracks_dialog.dart';
import 'transport_bar.dart';
import 'tv_scope.dart';

/// Che cosa sa la guida del canale in visione: nella finestra principale
/// viene dalla libreria, in quelle staccate dalla finestra principale.
class PlayerGuide {
  const PlayerGuide({required this.nowNext, required this.number});

  final NowNext? Function(ChannelNode channel) nowNext;

  /// Numero con cui si richiama il canale, già scritto.
  final String? Function(ChannelNode channel) number;
}

/// Video con la barra del canale (che cosa c'è in onda, comandi), i riquadri
/// con altri canali e le info tecniche. Doppio clic = solo video.
class PlayerPane extends StatefulWidget {
  const PlayerPane({
    super.key,
    required this.guide,
    required this.playback,
    required this.video,
    required this.fullscreen,
    required this.onToggleFullscreen,
    this.settings,
    this.mini = false,
    this.onToggleMini,
    this.onDetach,
    this.onZap,
    this.window,
    this.gestures = true,
    this.touchLock = false,
    this.wheelZaps = false,
    this.recorder,
    this.media,
    this.pip,
    this.onPip,
    this.onTop = false,
    this.onToggleOnTop,
    this.extra = const [],
    this.controls,
    this.onControlsHidden,
    this.leading = const [],
    this.vpn,
    this.onLink,
    this.statsBelow = false,
    this.coverLeft = 0,
    this.menu,
  });

  /// Spazio coperto a sinistra (elenco dal bordo): la barra gli sta accanto.
  final double coverLeft;

  /// Voci del tasto destro sul video, per un menù aperto nel punto dato.
  final ContextItems Function(Offset at)? menu;

  /// Le info tecniche stanno sotto il video, a cura di chi lo contiene.
  final bool statsBelow;

  /// Per dire nelle info tecniche da che VPN passa il canale.
  final VpnController? vpn;

  /// Mostra il link del canale in visione.
  final VoidCallback? onLink;

  /// Contiene il focus dei comandi: serve al telecomando per entrarci.
  final FocusNode? controls;

  /// La barra è sparita col focus ancora dentro (solo con l'interfaccia TV).
  final VoidCallback? onControlsHidden;

  final PlayerGuide guide;

  /// Preferenze (senza: quelle di partenza, e niente scelta dell'audio).
  final AppSettings? settings;

  /// Registrazione su questo computer (senza: niente pulsante).
  final LocalRecorder? recorder;
  final MediaLibrary? media;

  /// Riquadri con altri canali (senza: niente pulsante).
  final PipSession? pip;

  /// Mette il canale in visione in un riquadro.
  final VoidCallback? onPip;

  /// Finestra sempre in primo piano (`null` = pulsante nascosto).
  final bool onTop;
  final VoidCallback? onToggleOnTop;

  /// Pulsanti in più nella barra.
  final List<Widget> extra;

  /// Canale successivo (+1) o precedente (−1).
  final ValueChanged<int>? onZap;

  /// Per la luminosità dello schermo (telefoni e tablet).
  final WindowControl? window;

  /// Gesti col dito sul video.
  final bool gestures;

  /// Pulsante che blocca i tocchi a schermo intero.
  final bool touchLock;

  /// Rotella sul video: zapping invece del volume.
  final bool wheelZaps;

  final PlaybackController playback;
  final WidgetBuilder video;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  /// Mini lettore sempre in primo piano (`null` = pulsante nascosto).
  final bool mini;
  final VoidCallback? onToggleMini;

  /// Apre il canale in una finestra a parte (`null` = pulsante nascosto).
  final VoidCallback? onDetach;

  /// Primi pulsanti della barra, con la TV: guida, canali, menù.
  final List<Widget> leading;

  @override
  State<PlayerPane> createState() => _PlayerPaneState();
}

class _PlayerPaneState extends State<PlayerPane> {
  Timer? _clock;

  // Barra e pulsanti sopra il video. Compaiono dopo un cambio di canale, un
  // tocco, il tasto Info, o col mouse vicino ai bordi; poi si nascondono.
  bool _shown = true;
  bool _hovering = false;
  Timer? _hide;
  String? _channelKey;
  bool _locked = false;

  /// Chiusi apposta: restano chiusi finché il mouse non si allontana e torna,
  /// o non succede qualcosa da leggere.
  bool _dismissed = false;
  bool _armed = true;
  bool _byMouse = false;

  // Puntatore: si vede quando si muove davvero, poi sparisce.
  bool _pointer = true;
  Timer? _pointerHide;
  Offset? _from;
  DateTime _lastMove = DateTime.fromMillisecondsSinceEpoch(0);

  /// Movimento minimo: un colpetto al tavolo non conta.
  static const _slop = 6.0;

  /// Fascia in fondo e in cima al video in cui il mouse chiama la barra: una
  /// striscia vicino al bordo, non attaccata, che non cresce con lo schermo.
  static double _bottomZone(double height) => (height * 0.1).clamp(36, 80);
  static double _topZone(double height) => (height * 0.06).clamp(28, 52);

  /// Altezza dei pulsanti in alto: a barra visibile lì sopra ci si può stare.
  static const _cornerHeight = 60.0;

  final _bar = GlobalKey();
  FocusNode? _ownControls;
  FocusNode get _controls =>
      widget.controls ??
      (_ownControls ??= FocusNode(
        debugLabel: 'Comandi del lettore',
        canRequestFocus: false,
        skipTraversal: true,
      ));
  FocusNode? _lastFocus;
  double _barHeight = 0;

  double? _volume;
  bool _volumeShown = false;
  Timer? _volumeHide;
  String? _message;

  PlaybackController get _player => widget.playback;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayback);
    _player.infoRequests.addListener(_poke);
    _player.infoToggles.addListener(_toggleOverlay);
    _player.idleCheck.addListener(_onIdle);
    FocusManager.instance.addListener(_onFocus);
    _channelKey = _player.channel?.key.value;
    _volume = _player.volume;
    _poke();
    // Il programma in onda cambia anche senza eventi: si ridisegna ogni 30 s.
    _clock = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _hide?.cancel();
    _pointerHide?.cancel();
    _volumeHide?.cancel();
    _player.removeListener(_onPlayback);
    _player.infoRequests.removeListener(_poke);
    _player.infoToggles.removeListener(_toggleOverlay);
    _player.idleCheck.removeListener(_onIdle);
    FocusManager.instance.removeListener(_onFocus);
    _ownControls?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PlayerPane old) {
    super.didUpdateWidget(old);
    // Col tasto Indietro si esce sempre: niente schermo bloccato in finestra.
    if (!widget.fullscreen) _locked = false;
  }

  void _onPlayback() {
    final key = _player.channel?.key.value;
    if (key != _channelKey) {
      _channelKey = key;
      _poke();
    }
    // Un errore nuovo si legge anche se la barra era stata chiusa.
    if (_player.message != _message) {
      _message = _player.message;
      if (_message != null) _poke();
    }
    if (_player.volume != _volume) {
      _volume = _player.volume;
      _volumeHide?.cancel();
      _volumeHide = Timer(const Duration(milliseconds: 1200), () {
        if (mounted) setState(() => _volumeShown = false);
      });
      if (mounted) setState(() => _volumeShown = true);
    }
  }

  void _onIdle() {
    if (mounted) setState(() {});
  }

  /// Tab o telecomando dentro la barra: resta visibile.
  void _onFocus() {
    final now = FocusManager.instance.primaryFocus;
    if (now == _lastFocus) return;
    _lastFocus = now;
    if (_controls.hasFocus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional) {
      _poke();
    }
  }

  void _poke() => _show();

  void _show({bool byMouse = false}) {
    _hide?.cancel();
    if (!byMouse || !_shown) _byMouse = byMouse;
    if (mounted && (!_shown || _dismissed)) {
      setState(() {
        _shown = true;
        _dismissed = false;
      });
    }
    final after = _player.infoBarTimeout;
    if (after != null) _hideIn(after);
  }

  /// Col dito non c'è un puntatore fermo sopra la barra: finché la si tocca
  /// resta, e poi il tempo riparte da capo.
  Widget _holding(Widget child) => Listener(
    onPointerDown: (e) {
      if (e.kind != PointerDeviceKind.mouse) _hide?.cancel();
    },
    onPointerUp: (e) {
      if (e.kind != PointerDeviceKind.mouse && _overlayVisible) _show();
    },
    onPointerCancel: (e) {
      if (e.kind != PointerDeviceKind.mouse && _overlayVisible) _show();
    },
    child: child,
  );

  void _hideIn(Duration after) {
    _hide?.cancel();
    _hide = Timer(after, () {
      if (!mounted) return;
      setState(() => _shown = false);
      _leaveControls();
    });
  }

  void _leaveControls() {
    if (!_overlayVisible && _controls.hasFocus) widget.onControlsHidden?.call();
  }

  /// Via subito, senza aspettare.
  void _dismiss() {
    _hide?.cancel();
    setState(() {
      _shown = false;
      _hovering = false;
      _dismissed = true;
      _armed = false;
    });
    _leaveControls();
  }

  void _toggleOverlay() => _overlayVisible ? _dismiss() : _poke();

  /// Quanto resta la barra chiamata dal mouse, quando il mouse se ne va.
  Duration get _afterMouse => widget.settings?.infoBarStays ?? false
      ? _player.infoBarTimeout!
      : const Duration(milliseconds: 600);

  /// Il mouse si muove sul video. Come nei lettori da scrivania, la barra non
  /// compare a ogni movimento: solo vicino ai bordi, dove stanno i comandi.
  void _onHover(PointerHoverEvent e) {
    final now = DateTime.now();
    if (now.difference(_lastMove) > const Duration(milliseconds: 400)) {
      _from = e.localPosition;
    }
    _lastMove = now;
    final moved = (e.localPosition - (_from ??= e.localPosition)).distance;
    if (moved < _slop) return;
    _pointerHide?.cancel();
    if (!_pointer) setState(() => _pointer = true);
    _pointerHide = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _pointer = false);
    });
    final height = context.size?.height ?? 1;
    final y = e.localPosition.dy;
    final near =
        y > height - _bottomZone(height) ||
        y < _topZone(height) ||
        // Già a schermo: finché ci si sta sopra non sparisce.
        _overlayVisible && (y > height - _barHeight || y < _cornerHeight);
    if (near || (widget.settings?.infoBarAnywhere ?? false)) {
      if (_armed) _show(byMouse: true);
      if (!near) _armed = true;
    } else {
      _armed = true;
      // L'aveva chiamata il mouse, e se n'è andato.
      if (_shown && _byMouse && _player.infoBarTimeout != null) {
        _byMouse = false;
        _hideIn(_afterMouse);
      }
    }
  }

  /// Sempre visibili mentre il canale apre o è in errore, col puntatore
  /// sopra, e per chi usa un lettore di schermo (niente controlli che
  /// spariscono sotto le dita). Chiusi apposta, restano chiusi.
  bool get _overlayVisible =>
      _player.idleCheck.asking ||
      !_dismissed &&
          (_shown ||
              _hovering ||
              _player.state != PlaybackState.playing ||
              (MediaQuery.maybeAccessibleNavigationOf(context) ?? false));

  Widget _overlay(Widget child, {bool unlock = false}) {
    final shown = _overlayVisible && _locked == unlock;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: duration,
      child: AnimatedSlide(
        // Solo sulla TV, dove la barra tocca il bordo: entra dal basso.
        offset: shown || !TvScope.of(context)
            ? Offset.zero
            : const Offset(0, 0.12),
        duration: duration,
        curve: Curves.easeOut,
        child: IgnorePointer(ignoring: !shown, child: _holding(child)),
      ),
    );
  }

  /// La barra è alta quanto serve: i riquadri in basso le stanno sopra.
  void _measureBar() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final h = _bar.currentContext?.size?.height ?? 0;
      if (mounted && (h - _barHeight).abs() > 1) {
        setState(() => _barHeight = h);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_player.showStats, ?widget.pip]),
    builder: (context, _) =>
        LayoutBuilder(builder: (context, box) => _pane(context, box.biggest)),
  );

  Widget _pane(BuildContext context, Size size) {
    final p = _player;
    if (p.channel != null && p.official != null) {
      return OfficialPane(
        playback: p,
        video: widget.video,
        pip: widget.pip,
        controls: _controls,
        fullscreen: widget.fullscreen,
        onToggleFullscreen: widget.onToggleFullscreen,
        onLink: widget.onLink,
      );
    }
    final visible = _overlayVisible;
    final compact = size.height < 360 || size.width < 560;
    final window = MediaQuery.sizeOf(context);
    // Miniatura o finestra ridotta: solo l'essenziale. Sul telefono il video è
    // piccolo di suo, ma i comandi servono tutti.
    final tiny =
        !TvScope.of(context) &&
        (widget.mini ||
            !AppFolders.mobile &&
                compact &&
                (window.width < 700 || window.height < 420));
    final pip = widget.pip;
    final tiles = pip?.tiles.length ?? 0;
    final corner = pip?.settings.pipCorner ?? PipCorner.topRight;
    final top = visible ? 60.0 : pipGap;
    final bottom = visible && p.channel != null
        ? min(_barHeight, size.height / 2) + pipGap
        : pipGap;
    final tile = tiles == 0
        ? Size.zero
        : pipTileSize(
            size.width,
            size.height - top - bottom + pipGap * 2,
            tiles,
            pip!.settings.pipSize,
          );
    final stats = p.showStats.value && p.channel != null && !widget.statsBelow;
    final tv = TvScope.of(context);
    // Dal divano, o col telefono di traverso, le righe non starebbero in altezza.
    final columns =
        (tv || size.height < 520) &&
            size.width >= StreamInfoPanel.width * 2 + 24
        ? 2
        : 1;
    _measureBar();
    // Accanto all'elenco la barra ci sta solo se resta abbastanza posto.
    final cover = size.width - widget.coverLeft >= 360 ? widget.coverLeft : 0.0;
    final pane = MouseRegion(
      // Mouse fermo sul video: sparisce anche il puntatore.
      cursor: visible || _pointer || p.channel == null
          ? MouseCursor.defer
          : SystemMouseCursors.none,
      onHover: _onHover,
      onExit: (_) {
        _armed = true;
        if (_shown && _byMouse && p.infoBarTimeout != null) {
          _hideIn(_afterMouse);
        }
      },
      child: Listener(
        // Rotella sul video: volume (in su = più forte).
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent || p.channel == null) return;
          final up = e.scrollDelta.dy < 0;
          if (widget.onZap case final zap? when widget.wheelZaps) {
            zap(up ? -1 : 1);
          } else {
            p.changeVolume(up ? 5 : -5);
          }
        },
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                label: p.channel == null
                    ? null
                    : 'Video: tocca per mostrare o nascondere i controlli',
                child: TouchGestures(
                  playback: p,
                  enabled: widget.gestures && !_locked,
                  window: widget.window,
                  onTap: _toggleOverlay,
                  onDoubleTap: _locked ? _poke : widget.onToggleFullscreen,
                  onZap: widget.onZap,
                  child: p.channel == null
                      ? const SizedBox.expand()
                      : VideoSlot(
                          onTop: p.videoOnTop,
                          controls: visible || _locked && _shown,
                          bar: _bar,
                          top: 60,
                          left:
                              widget.coverLeft +
                              (stats
                                  ? StreamInfoPanel.width * columns + 24
                                  : 0) +
                              (tiles > 0 && corner.left
                                  ? tile.width + pipGap * 2
                                  : 0),
                          right: tiles > 0 && !corner.left
                              ? tile.width + pipGap * 2
                              : 0,
                          child: widget.video(context),
                        ),
                ),
              ),
              if (p.channel == null) _Stopped(playback: p, pip: pip),
              if (p.state == PlaybackState.opening)
                const Center(child: CircularProgressIndicator()),
              if (pip != null && tiles > 0)
                AnimatedPositioned(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  left: corner.left ? pipGap : null,
                  right: corner.left ? null : pipGap,
                  top: corner.top ? top : null,
                  bottom: corner.top ? null : bottom,
                  child: PipView(session: pip, tile: tile, area: size),
                ),
              if (stats)
                Positioned(
                  key: const ValueKey('stats'),
                  top: tv ? TvScope.margin.top : 12,
                  bottom: 12,
                  left: tiles > 0 && corner.left
                      ? tile.width + pipGap * 2
                      : tv
                      ? TvScope.margin.left
                      : 12,
                  child: Align(
                    alignment: Alignment.topLeft,
                    widthFactor: 1,
                    child: StreamInfoPanel(
                      playback: p,
                      vpn: widget.vpn,
                      onLink: widget.onLink,
                      columns: columns,
                    ),
                  ),
                ),
              if (_volumeShown && p.channel != null)
                IgnorePointer(child: _VolumeHint(playback: p)),
              Focus(
                focusNode: _controls,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (p.channel != null)
                      Positioned(
                        left: cover,
                        right: 0,
                        bottom: 0,
                        // Il mouse conta solo a barra visibile: nascosta,
                        // passarci sopra non deve farla comparire.
                        child: _overlay(
                          MouseRegion(
                            onEnter: (_) {
                              if (!_dismissed) setState(() => _hovering = true);
                            },
                            onExit: (_) => setState(() => _hovering = false),
                            child: ConstrainedBox(
                              key: _bar,
                              constraints: BoxConstraints(
                                maxHeight: size.height,
                              ),
                              child: _InfoBar(
                                guide: widget.guide,
                                playback: p,
                                recorder: widget.recorder,
                                media: widget.media,
                                settings: widget.settings,
                                visible: visible,
                                compact: compact || size.width - cover < 560,
                                tiny: tiny,
                                roomy: size.height >= 560,
                                beside: size.width - cover >= 820,
                                vpn: widget.vpn,
                                onZap: widget.onZap,
                                onClose: _dismiss,
                                pip: pip,
                                onPip: widget.onPip,
                                extra: widget.extra,
                                leading: widget.leading,
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Sulla TV la finestra non c'è: niente pulsanti.
                    if (!TvScope.of(context))
                      Positioned(
                        top: 6,
                        right: 6,
                        child: _overlay(_corner(context, p, tiny)),
                      ),
                    if (_locked)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: _overlay(
                          unlock: true,
                          FilledButton.icon(
                            key: const Key('player-unlock'),
                            onPressed: () {
                              setState(() => _locked = false);
                              _poke();
                            },
                            icon: const Icon(Icons.lock),
                            label: const Text('Sblocca i tocchi'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final menu = widget.menu;
    return menu == null || _locked
        ? pane
        : ContextArea(itemsAt: menu, child: pane);
  }

  /// Pulsanti della finestra, in alto a destra.
  Widget _corner(BuildContext context, PlaybackController p, bool tiny) {
    // Fondo scuro: il pulsante resta leggibile su qualsiasi video.
    Widget button(
      String key,
      String tooltip,
      IconData icon,
      VoidCallback onPressed, {
      bool selected = false,
    }) => Padding(
      padding: const EdgeInsets.only(left: 4),
      child: IconButton(
        key: Key(key),
        tooltip: tooltip,
        color: selected ? Colors.black : Colors.white,
        style: IconButton.styleFrom(
          backgroundColor: selected ? Colors.white : _veil,
        ),
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (p.channel != null && !tiny)
          button(
            'player-screenshot',
            'Salva il fotogramma (S)',
            Icons.photo_camera_outlined,
            () => takeScreenshot(context, p),
          ),
        if ((widget.touchLock || TouchScope.of(context)) &&
            widget.fullscreen &&
            p.channel != null)
          button('player-lock', 'Blocca i tocchi', Icons.lock_open, () {
            setState(() => _locked = true);
            _poke();
          }),
        if (widget.onToggleOnTop case final toggle? when !widget.mini && !tiny)
          button(
            'player-on-top',
            widget.onTop
                ? 'Non tenere più la finestra in primo piano (A)'
                : 'Finestra sempre in primo piano (A)',
            widget.onTop ? Icons.push_pin : Icons.push_pin_outlined,
            toggle,
            selected: widget.onTop,
          ),
        if (widget.onDetach case final detach?
            when p.channel != null &&
                !tiny &&
                !widget.mini &&
                !widget.fullscreen)
          button(
            'player-detach',
            'Apri in una finestra a parte (W)',
            Icons.open_in_new,
            detach,
          ),
        if (widget.onToggleMini case final toggle?
            when !widget.fullscreen && (!tiny || widget.mini))
          button(
            'player-mini',
            widget.mini
                ? 'Torna alla finestra normale (Esc)'
                : 'Mini lettore in primo piano (P)',
            widget.mini ? Icons.open_in_full : Icons.branding_watermark,
            toggle,
          ),
        if (!widget.mini)
          button(
            'player-fullscreen',
            widget.fullscreen
                ? 'Esci dallo schermo intero (Esc)'
                : 'Schermo intero (F)',
            widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            widget.onToggleFullscreen,
          ),
      ],
    );
  }
}

/// Niente in riproduzione: si può riprendere ciò che si è fermato.
class _Stopped extends StatelessWidget {
  const _Stopped({required this.playback, required this.pip});

  final PlaybackController playback;
  final PipSession? pip;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          (pip?.tiles.isNotEmpty ?? false)
              ? 'Scegli il canale grande'
              : 'Scegli un canale',
          style: const TextStyle(color: _soft),
        ),
        if (playback.previous case final p?
            when !(pip?.tiles.any((t) => t.channel == p) ?? false)) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const Key('player-resume'),
            onPressed: () => playback.play(p),
            icon: const Icon(Icons.play_arrow),
            label: Text(
              'Riprendi ${p.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Volume, scritto per un attimo: per cambiarlo non serve tutta la barra.
class _VolumeHint extends StatelessWidget {
  const _VolumeHint({required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -0.85),
    child: Container(
      key: const Key('volume-hint'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _veil,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            playback.volume == 0 ? Icons.volume_off : Icons.volume_up,
            color: Colors.white,
            size: 20,
          ),
          const SizedBox(width: 8),
          Text(
            playback.muted ? 'Muto' : '${playback.volume.round()}%',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

/// Fondo dei comandi sul video: lascia vedere l'immagine. Anche sopra il bianco
/// i testi bianchi e [_soft] restano oltre 4,5:1 (WCAG AA): non schiarirlo.
const _veil = Color(0xA8101418);

/// Testi meno importanti.
const _soft = Color(0xDEFFFFFF);

/// Avvisi: un ambra chiaro, che si legge anche su [_veil] sopra il bianco.
const _amber = Color(0xFFFFE57F);

/// Un bordo scuro attorno ai testi, per le immagini chiare e mosse.
const _halo = [Shadow(blurRadius: 3)];

/// La barra del canale.
class _InfoBar extends StatelessWidget {
  const _InfoBar({
    required this.guide,
    required this.playback,
    required this.recorder,
    required this.media,
    required this.settings,
    required this.visible,
    required this.compact,
    required this.tiny,
    required this.roomy,
    required this.beside,
    required this.vpn,
    required this.onZap,
    required this.onClose,
    required this.pip,
    required this.onPip,
    required this.extra,
    required this.leading,
  });

  final PlayerGuide guide;
  final PlaybackController playback;
  final LocalRecorder? recorder;
  final MediaLibrary? media;
  final AppSettings? settings;
  final bool visible;

  /// Poco spazio: solo l'essenziale.
  final bool compact;

  /// Finestra ridotta: una riga sola.
  final bool tiny;

  /// C'è posto anche per la trama del programma.
  final bool roomy;

  /// − e + stanno accanto al nome, non sotto: la barra resta più bassa.
  final bool beside;
  final VpnController? vpn;
  final ValueChanged<int>? onZap;
  final VoidCallback onClose;
  final PipSession? pip;
  final VoidCallback? onPip;
  final List<Widget> extra;
  final List<Widget> leading;

  static final _theme = palinsestraTheme(Brightness.dark);
  static final _touchTheme = touchTheme(_theme);

  Widget _button(
    String key,
    String tooltip,
    IconData icon,
    VoidCallback? onPressed,
  ) => IconButton(
    key: Key(key),
    tooltip: tooltip,
    color: Colors.white,
    disabledColor: Colors.white38,
    onPressed: onPressed,
    icon: Icon(icon),
  );

  @override
  Widget build(BuildContext context) {
    final channel = playback.channel!;
    if (tiny) return _small(context, channel);
    final variant = playback.variant ?? channel.primary;
    final epg = guide.nowNext(channel);
    final theme = TouchScope.of(context) ? _touchTheme : _theme;
    final t = _theme.textTheme;
    final message = playback.message;
    final failoverAt = playback.failoverAt;
    final tv = TvScope.of(context);
    final name = tv ? t.headlineSmall : t.titleLarge;
    final title = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact) ...[
          ExcludeSemantics(
            child: Container(
              width: tv ? 104 : 64,
              height: tv ? 76 : 64,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: ChannelLogo(
                url: channel.primary.entry.attribute('tvg-logo'),
                name: channel.name,
              ),
            ),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (guide.number(channel) case final n?)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(
                        n,
                        style: name?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      channel.name,
                      style: name?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (!compact) ..._about(channel, variant, failoverAt),
              if (!compact || epg?.now == null)
                _Badges(playback: playback, visible: visible, all: !compact),
            ],
          ),
        ),
        if (!tv && beside) _steppers(context, channel),
        // Col telecomando basta Indietro.
        if (tv)
          const TvClock()
        else
          _button('osd-close', 'Nascondi la barra (O)', Icons.close, onClose),
      ],
    );
    final content = SingleChildScrollView(
      // Se non ci sta tutto, si vedono prima i comandi.
      reverse: true,
      padding: tv
          ? const EdgeInsets.only(top: 56)
          : compact
          ? const EdgeInsets.fromLTRB(12, 4, 4, 4)
          : const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white, shadows: _halo),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            title,
            ..._notices(context, channel),
            // Col telecomando si cambia canale con le frecce, e la variante sta
            // tra i pulsanti in basso.
            if (!tv && !beside) _steppers(context, channel),
            if (epg?.now case final now?)
              _Programme(now, current: true, plot: roomy && !compact && !tv),
            if (epg?.next case final next? when !compact)
              _Programme(next, current: false),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: playback.state == PlaybackState.failed
                          ? const Color(0xFFFF8A80)
                          : _amber,
                    ),
                  ),
                ),
              ),
            if (playback.state == PlaybackState.failed &&
                playback.retryAt != null)
              TextButton.icon(
                key: const Key('player-retry'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: playback.retryNow,
                icon: const Icon(Icons.refresh),
                label: const Text('Riprova ora'),
              ),
            TransportBar(
              leading: leading,
              playback: playback,
              visible: visible,
              trailing: _tools(context, channel, epg?.now?.stop),
            ),
          ],
        ),
      ),
    );
    if (tv) {
      return Theme(
        data: theme,
        child: DecoratedBox(
          // Da bordo a bordo, sfumata: un disegno solo, leggero anche sui box
          // più lenti.
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Color(0xF7080D0B), Color(0xE6080D0B), Color(0x00080D0B)],
              stops: [0, 0.72, 1],
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: TvScope.margin.copyWith(top: 0),
              child: content,
            ),
          ),
        ),
      );
    }
    return Theme(
      data: theme,
      child: Padding(
        padding: EdgeInsets.all(compact ? 6 : 14),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Material(
              color: _veil,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(compact ? 14 : 20),
                side: const BorderSide(color: Colors.white12),
              ),
              clipBehavior: Clip.antiAlias,
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  /// Miniatura: pausa, canale prima e dopo, nome, muto. Il resto è nel menù
  /// del tasto destro e sulla tastiera.
  Widget _small(BuildContext context, ChannelNode channel) {
    final episodes = MediaLibrary.isMedia(channel);
    final zap = episodes ? null : onZap;
    final failed = playback.state == PlaybackState.failed;
    final asking = playback.idleCheck.asking;
    final timer = playback.sleepTimer;
    return Theme(
      data: TouchScope.of(context) ? _touchTheme : _theme,
      child: Material(
        key: const Key('osd-small'),
        color: _veil,
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            shadows: _halo,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Ciò che chiede una risposta si vede anche qui.
              if (asking)
                TextButton(
                  key: const Key('still-watching'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: playback.idleCheck.activity,
                  child: const Text('Stai ancora guardando? Sì, continua'),
                ),
              ListenableBuilder(
                listenable: timer,
                builder: (_, _) =>
                    timer.active &&
                        timer.remaining <= const Duration(minutes: 1)
                    ? _SleepStatus(timer: timer)
                    : const SizedBox.shrink(),
              ),
              LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    if (failed)
                      _button(
                        'player-retry',
                        'Riprova ora',
                        Icons.refresh,
                        playback.retryNow,
                      )
                    else
                      _button(
                        'player-pause',
                        playback.paused ? 'Riprendi (K)' : 'Pausa (K)',
                        playback.paused ? Icons.play_arrow : Icons.pause,
                        playback.state == PlaybackState.playing
                            ? () => playback.setPaused(!playback.paused)
                            : null,
                      ),
                    if (media case final m?
                        when episodes && m.neighbour(-1) != null)
                      _button(
                        'player-episode-before',
                        'Episodio precedente',
                        Icons.skip_previous,
                        () => m.playNeighbour(-1),
                      ),
                    if (zap != null && box.maxWidth >= 280)
                      _button(
                        'osd-channel-minus',
                        'Canale precedente (PagSu)',
                        Icons.remove,
                        () => zap(-1),
                      ),
                    Expanded(
                      child: Text(
                        [
                          ?guide.number(channel),
                          channel.name,
                          if (failed) ?playback.message,
                        ].join(' · '),
                        maxLines: failed ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (media case final m?
                        when episodes && m.neighbour(1) != null)
                      _button(
                        'player-episode-after',
                        'Prossimo episodio',
                        Icons.skip_next,
                        () => m.playNeighbour(1),
                      ),
                    if (zap != null && box.maxWidth >= 280)
                      _button(
                        'osd-channel-plus',
                        'Canale successivo (PagGiù)',
                        Icons.add,
                        () => zap(1),
                      ),
                    _button(
                      'player-mute',
                      playback.muted ? 'Riattiva l\'audio (M)' : 'Muto (M)',
                      playback.muted ? Icons.volume_off : Icons.volume_up,
                      playback.toggleMute,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Da dove viene ciò che si guarda: gruppo e playlist, poi la variante.
  List<Widget> _about(
    ChannelNode channel,
    ChannelVariant variant,
    DateTime? failoverAt,
  ) {
    final i = playback.variantIndex;
    // Di un film o di una registrazione la provenienza non dice niente.
    final plain =
        !MediaLibrary.isMedia(channel) &&
        variant.source.id != LocalRecorder.recordingSource;
    final group = variant.entry.group;
    final where = [
      if (plain) ...[
        if (group != null && group.isNotEmpty) group,
        if (variant.source.name.isNotEmpty) variant.source.name,
      ],
      if (variant.geoBlocked && i == null) 'bloccato per Paese',
      if (variant.drm != null) 'protetto (DRM)',
      if (vpn?.profileOf(variant.route) case final p?) 'VPN «${p.name}»',
    ].join(' · ');
    Widget line(String key, String text, Color color) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        key: Key(key),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color, fontSize: 13),
      ),
    );
    return [
      if (i != null)
        line(
          'osd-variant',
          'Variante ${i + 1} di ${channel.variants.length}: ${variant.label}'
              // Scritto, non solo colorato: è un ripiego.
              '${failoverAt == null ? '' : ' · ripiego alle ${_Programme._hm(failoverAt)}'}',
          Colors.white,
        ),
      if (where.isNotEmpty) line('osd-where', where, _soft),
    ];
  }

  /// − e + per il canale e, se ce n'è più d'una, per la variante.
  Widget _steppers(BuildContext context, ChannelNode channel) {
    final zap = MediaLibrary.isMedia(channel) ? null : onZap;
    final variants = _variantStepper();
    if (zap == null && variants == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          if (zap != null)
            _Stepper(
              name: 'channel',
              before: 'Canale precedente (PagSu)',
              after: 'Canale successivo (PagGiù)',
              onStep: zap,
              child: const Text('Canale'),
            ),
          ?variants,
        ],
      ),
    );
  }

  Widget? _variantStepper() {
    final channel = playback.channel;
    final i = playback.variantIndex;
    if (channel == null || i == null) return null;
    return _Stepper(
      name: 'variant',
      before: 'Variante precedente',
      after: 'Variante successiva (Q)',
      onStep: (d) => unawaited(playback.stepVariant(d)),
      child: PopupMenuButton<ChannelVariant>(
        key: const Key('osd-variants'),
        tooltip: 'Scegli la variante',
        onSelected: (v) => unawaited(playback.play(channel, variant: v)),
        itemBuilder: (_) => [
          for (final (n, v) in channel.variants.indexed)
            CheckedPopupMenuItem(
              value: v,
              checked: n == i,
              child: Text('${n + 1}. ${v.label} (${v.source.name})'),
            ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Variante ${i + 1}/${channel.variants.length}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.arrow_drop_down, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }

  /// Avvisi che chiedono qualcosa a chi guarda.
  List<Widget> _notices(BuildContext context, ChannelNode channel) => [
    _SleepStatus(timer: playback.sleepTimer),
    if (playback.replayTitle case final title?)
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          const Icon(Icons.replay, size: 16, color: _soft),
          Text(
            'Replay: ${title.isEmpty ? '(senza titolo)' : title}',
            style: const TextStyle(color: _soft),
          ),
          TextButton(
            key: const Key('replay-live'),
            onPressed: () => playback.play(channel),
            child: const Text('Torna alla diretta'),
          ),
        ],
      ),
    if (playback.idleCheck.asking)
      Semantics(
        liveRegion: true,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            const Icon(Icons.visibility, size: 16, color: _amber),
            const Text(
              'Stai ancora guardando? Senza risposta la riproduzione '
              'si ferma tra un minuto.',
              style: TextStyle(color: _amber),
            ),
            TextButton(
              key: const Key('still-watching'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: playback.idleCheck.activity,
              child: const Text('Sì, continua'),
            ),
          ],
        ),
      ),
  ];

  void _toggleStats() => playback.showStats.value = !playback.showStats.value;

  List<Widget> _tools(
    BuildContext context,
    ChannelNode channel,
    DateTime? programmeEnd,
  ) => [
    if (TvScope.of(context)) ?_variantStepper(),
    if (MediaLibrary.isMedia(channel))
      _EpisodeButtons(media: media)
    else if (recorder case final r? when r.canRecord(channel))
      _RecordButton(recorder: r, channel: channel),
    if (pip != null && onPip != null)
      _button(
        'player-pip',
        'Riduci in un riquadro e guarda altro (Y)',
        Icons.picture_in_picture_alt,
        onPip,
      ),
    if (pip case final s? when s.tiles.isNotEmpty)
      _button(
        'player-pip-swap',
        'Scambia col riquadro (X)',
        Icons.swap_horiz,
        () async {
          final text = await s.swapNext();
          if (context.mounted) showPipMessage(context, text);
        },
      ),
    _button(
      'player-tracks',
      'Audio, sottotitoli e immagine (T)',
      Icons.subtitles_outlined,
      () => showTracksDialog(context, playback, settings: settings),
    ),
    // Sulla TV è già tra i pulsanti scritti; col dito serve l'etichetta, dove
    // non spinge fuori gli altri pulsanti.
    if (TouchScope.of(context) && !TvScope.of(context) && !compact)
      TextButton.icon(
        key: const Key('player-stats'),
        style: TextButton.styleFrom(foregroundColor: Colors.white),
        onPressed: _toggleStats,
        icon: const Icon(Icons.analytics_outlined),
        label: const Text('Info tecniche'),
      )
    else if (!TvScope.of(context))
      _button(
        'player-stats',
        playback.showStats.value
            ? 'Chiudi le info tecniche (I)'
            : 'Info tecniche (I)',
        Icons.analytics_outlined,
        _toggleStats,
      ),
    _SleepButton(timer: playback.sleepTimer, programmeEnd: programmeEnd),
    ...extra,
    // Sulla TV il volume è quello del telecomando.
    if (!TvScope.of(context))
      VolumeButton(playback: playback, slider: !compact),
  ];
}

/// Etichette di ciò che arriva davvero: risoluzione, fotogrammi, codec, audio.
class _Badges extends StatefulWidget {
  const _Badges({
    required this.playback,
    required this.visible,
    required this.all,
  });

  final PlaybackController playback;
  final bool visible;

  /// Tutte, o solo la risoluzione.
  final bool all;

  @override
  State<_Badges> createState() => _BadgesState();
}

class _BadgesState extends State<_Badges> {
  StreamStats? _stats;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(_Badges old) {
    super.didUpdateWidget(old);
    // La barra si ridisegna a ogni cambio di stato: basta chiedere allora.
    unawaited(_read());
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    if (!widget.visible) return;
    if (widget.playback.state != PlaybackState.playing) {
      if (_stats != null) setState(() => _stats = null);
      return;
    }
    try {
      final s = await widget.playback.engine.stats();
      if (!mounted) return;
      if (!listEquals(s.summary, _stats?.summary)) setState(() => _stats = s);
      // Appena partito non si sa ancora tutto, e il bitrate cambia.
      if (!(_again?.isActive ?? false)) {
        _again = Timer(
          Duration(seconds: s.height == null ? 1 : 3),
          () => unawaited(_read()),
        );
      }
    } on Object {
      // Motore chiuso: niente etichette.
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      if (widget.all) ...?_stats?.summary else ?_stats?.qualityLabel,
    ];
    if (labels.isEmpty) return const SizedBox(height: 4);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final text in labels)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF2A3138),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

/// `−  nome  +`: per passare a quello prima o a quello dopo.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.name,
    required this.before,
    required this.after,
    required this.onStep,
    required this.child,
  });

  final String name;
  final String before;
  final String after;
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget button(String key, String tooltip, IconData icon, int delta) =>
        IconButton(
          key: Key('osd-$name-$key'),
          tooltip: tooltip,
          color: Colors.white,
          onPressed: () => onStep(delta),
          icon: Icon(icon),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button('minus', before, Icons.remove, -1),
          Flexible(child: child),
          button('plus', after, Icons.add, 1),
        ],
      ),
    );
  }
}

/// Episodio prima e dopo (niente, per un film).
class _EpisodeButtons extends StatelessWidget {
  const _EpisodeButtons({required this.media});

  final MediaLibrary? media;

  @override
  Widget build(BuildContext context) {
    final m = media;
    if (m == null) return const SizedBox.shrink();
    final before = m.neighbour(-1), after = m.neighbour(1);
    return Wrap(
      children: [
        if (before != null)
          IconButton(
            key: const Key('player-episode-before'),
            tooltip: 'Episodio precedente',
            color: Colors.white,
            onPressed: () => m.playNeighbour(-1),
            icon: const Icon(Icons.skip_previous),
          ),
        if (after case final e?)
          TextButton.icon(
            key: const Key('player-episode-after'),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => m.playNeighbour(1),
            icon: const Icon(Icons.skip_next),
            label: Text('Prossimo: S${e.season} E${e.number}'),
          ),
      ],
    );
  }
}

/// Registra il canale in visione, o ferma la registrazione.
class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.recorder, required this.channel});

  final LocalRecorder recorder;
  final ChannelNode channel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: recorder,
    builder: (context, _) {
      final on = recorder.recordingOf(channel) != null;
      return TextButton.icon(
        key: const Key('player-record'),
        style: TextButton.styleFrom(foregroundColor: Colors.white),
        onPressed: () => toggleRecording(context, recorder, channel),
        icon: Icon(
          on ? Icons.stop : Icons.fiber_manual_record,
          color: Colors.redAccent,
        ),
        label: Text(on ? 'Ferma la registrazione' : 'Registra'),
      );
    },
  );
}

class _Programme extends StatelessWidget {
  const _Programme(this.p, {required this.current, this.plot = false});

  /// Anche di che cosa parla.
  final bool plot;

  final EpgProgramme p;
  final bool current;

  static String _hm(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final stop = p.stop;
    double? progress;
    int? left;
    if (current && stop != null) {
      final total = stop.difference(p.start).inSeconds;
      final done = DateTime.now().toUtc().difference(p.start).inSeconds;
      if (total > 0) progress = (done / total).clamp(0, 1).toDouble();
      // Col testo molto ingrandito toglierebbe posto al titolo.
      if (done < total &&
          (TvScope.of(context) ||
              MediaQuery.textScalerOf(context).scale(10) <= 13)) {
        left = ((total - done) / 60).ceil();
      }
    }
    final about = !plot
        ? ''
        : [
            ?p.subTitles.firstOrNull?.value.trim(),
            ?p.descriptions.firstOrNull?.value.trim(),
          ].where((x) => x.isNotEmpty).join(' · ');
    final time = stop == null ? _hm(p.start) : '${_hm(p.start)}–${_hm(stop)}';
    return Padding(
      padding: EdgeInsets.only(top: current ? 10 : 6, right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  current ? p.title : 'Dopo: ${p.title}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: current ? 16 : 14,
                    fontWeight: current ? FontWeight.w600 : FontWeight.normal,
                    color: current ? Colors.white : _soft,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                left == null ? time : '$time · ancora $left min',
                style: const TextStyle(
                  color: _soft,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (about.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                about,
                key: const Key('osd-plot'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _soft, fontSize: 13),
              ),
            ),
          if (progress != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
                backgroundColor: Colors.white24,
                semanticsLabel: 'Avanzamento del programma',
              ),
            ),
        ],
      ),
    );
  }
}

/// Minuti proposti dal timer di spegnimento.
const sleepChoices = [15, 30, 60, 90];

/// Timer di spegnimento con i minuti scritti dall'utente.
Future<void> askSleepMinutes(BuildContext context, SleepTimer timer) async {
  final minutes = await showDialog<int>(
    context: context,
    builder: (_) => const _MinutesDialog(),
  );
  if (minutes != null) timer.start(Duration(minutes: minutes));
}

/// Menù del timer di spegnimento.
class _SleepButton extends StatelessWidget {
  const _SleepButton({required this.timer, required this.programmeEnd});

  final SleepTimer timer;

  /// Fine del programma in onda, se la guida la conosce.
  final DateTime? programmeEnd;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timer,
    builder: (context, _) {
      final end = programmeEnd;
      return PopupMenuButton<String>(
        key: const Key('sleep-timer'),
        tooltip: timer.active
            ? 'Timer di spegnimento: ${formatRemaining(timer.remaining)}'
            : 'Timer di spegnimento',
        icon: Icon(
          timer.active ? Icons.bedtime : Icons.bedtime_outlined,
          color: Colors.white,
        ),
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        onSelected: (v) {
          switch (v) {
            case 'end':
              if (end != null) timer.startAt(end);
            case 'custom':
              unawaited(askSleepMinutes(context, timer));
            case 'cancel':
              timer.cancel();
            case 'close':
              timer.action = timer.action == SleepAction.closeApp
                  ? SleepAction.stopPlayback
                  : SleepAction.closeApp;
            default:
              timer.start(Duration(minutes: int.parse(v)));
          }
        },
        itemBuilder: (_) => [
          for (final m in sleepChoices)
            PopupMenuItem(value: '$m', child: Text('Tra $m minuti')),
          if (end != null && end.isAfter(DateTime.now().toUtc()))
            PopupMenuItem(
              value: 'end',
              child: Text('A fine programma (${_Programme._hm(end)})'),
            ),
          const PopupMenuItem(value: 'custom', child: Text('Scegli tu…')),
          const PopupMenuDivider(),
          CheckedPopupMenuItem(
            value: 'close',
            checked: timer.action == SleepAction.closeApp,
            child: const Text("Alla fine chiudi l'app"),
          ),
          if (timer.active)
            const PopupMenuItem(
              value: 'cancel',
              child: Text('Annulla il timer'),
            ),
        ],
      );
    },
  );
}

/// Riga del timer nella barra: tempo che manca e, nell'ultimo minuto,
/// "Rimanda" e "Annulla" (avviso discreto, nessun popup sul video).
class _SleepStatus extends StatelessWidget {
  const _SleepStatus({required this.timer});

  final SleepTimer timer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timer,
    builder: (context, _) {
      if (!timer.active) return const SizedBox.shrink();
      final left = formatRemaining(timer.remaining);
      final what = timer.action == SleepAction.closeApp
          ? "l'app si chiude"
          : 'la riproduzione si ferma';
      final text = timer.atProgrammeEnd
          ? 'A fine programma $what (tra $left)'
          : 'Tra $left $what';
      return Semantics(
        liveRegion: timer.warning,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Icon(
              Icons.bedtime,
              size: 16,
              color: timer.warning ? _amber : _soft,
            ),
            Text(
              text,
              style: TextStyle(color: timer.warning ? _amber : Colors.white),
            ),
            if (timer.warning) ...[
              TextButton(
                key: const Key('sleep-snooze'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: timer.snooze,
                child: const Text('Rimanda di 15 min'),
              ),
              TextButton(
                key: const Key('sleep-cancel'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: timer.cancel,
                child: const Text('Annulla'),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// Durata personalizzata in minuti (1–720).
class _MinutesDialog extends StatefulWidget {
  const _MinutesDialog();

  @override
  State<_MinutesDialog> createState() => _MinutesDialogState();
}

class _MinutesDialogState extends State<_MinutesDialog> {
  final _field = TextEditingController(text: '45');

  int? get _value {
    final v = int.tryParse(_field.text.trim());
    return v != null && v >= 1 && v <= 720 ? v : null;
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Timer di spegnimento'),
    content: TextField(
      key: const Key('sleep-minutes'),
      controller: _field,
      autofocus: true,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: 'Minuti',
        helperText: 'Da 1 a 720',
        errorText: _value == null ? 'Scrivi un numero da 1 a 720' : null,
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (_value != null) Navigator.pop(context, _value);
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _value == null ? null : () => Navigator.pop(context, _value),
        child: const Text('Avvia'),
      ),
    ],
  );
}

class VolumeButton extends StatelessWidget {
  const VolumeButton({super.key, required this.playback, this.slider = true});

  /// Anche il cursore, non solo il muto.
  final bool slider;

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        key: const Key('player-mute'),
        tooltip: playback.muted ? 'Togli il muto (M)' : 'Muto (M)',
        color: Colors.white,
        onPressed: playback.toggleMute,
        icon: Icon(
          playback.muted || playback.volume == 0
              ? Icons.volume_off
              : Icons.volume_up,
        ),
      ),
      if (slider)
        SizedBox(
          width: 110,
          child: Semantics(
            label: 'Volume',
            child: Slider(
              value: playback.volume,
              max: 100,
              divisions: 20,
              semanticFormatterCallback: (v) => '${v.round()}%',
              onChanged: playback.setVolume,
            ),
          ),
        ),
    ],
  );
}
