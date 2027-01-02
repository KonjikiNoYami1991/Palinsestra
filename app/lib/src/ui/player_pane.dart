// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math' show min;

import 'package:epg_core/epg_core.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerHoverEvent, PointerScrollEvent;
import 'package:library_core/library_core.dart'
    show ChannelNode, ChannelVariant, Protection;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../library_controller.dart' show logosOf;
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

/// What the guide knows about the channel being watched: in the main window it
/// comes from the library, in detached ones from the main window.
class PlayerGuide {
  const PlayerGuide({required this.nowNext, required this.number});

  final NowNext? Function(ChannelNode channel) nowNext;

  /// Number the channel is recalled with, already formatted.
  final String? Function(ChannelNode channel) number;
}

/// Video with the channel bar (what is on air, controls), the tiles with other
/// channels and the technical info. Double click = video only.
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

  /// Space covered on the left (list from the edge): the bar sits beside it.
  final double coverLeft;

  /// Right-click entries on the video, for a menu opened at the given point.
  final ContextItems Function(Offset at)? menu;

  /// The technical info is below the video, handled by whoever contains it.
  final bool statsBelow;

  /// To say in the technical info which VPN the channel goes through.
  final VpnController? vpn;

  /// Shows the link of the channel being watched.
  final VoidCallback? onLink;

  /// Contains the focus of the controls: the remote control needs it to get in.
  final FocusNode? controls;

  /// The bar disappeared with the focus still inside (TV interface only).
  final VoidCallback? onControlsHidden;

  final PlayerGuide guide;

  /// Preferences (without them: the initial ones, and no choice of audio).
  final AppSettings? settings;

  /// Recording on this computer (without it: no button).
  final LocalRecorder? recorder;
  final MediaLibrary? media;

  /// Tiles with other channels (without them: no button).
  final PipSession? pip;

  /// Puts the channel being watched in a tile.
  final VoidCallback? onPip;

  /// Window always on top (`null` = button hidden).
  final bool onTop;
  final VoidCallback? onToggleOnTop;

  /// Extra buttons in the bar.
  final List<Widget> extra;

  /// Next (+1) or previous (−1) channel.
  final ValueChanged<int>? onZap;

  /// For the screen brightness (phones and tablets).
  final WindowControl? window;

  /// Finger gestures on the video.
  final bool gestures;

  /// Button that locks touches in full screen.
  final bool touchLock;

  /// Wheel over the video: zapping instead of volume.
  final bool wheelZaps;

  final PlaybackController playback;
  final WidgetBuilder video;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  /// Mini player always on top (`null` = button hidden).
  final bool mini;
  final VoidCallback? onToggleMini;

  /// Opens the channel in a separate window (`null` = button hidden).
  final VoidCallback? onDetach;

  /// First buttons of the bar, on TV: guide, channels, menu.
  final List<Widget> leading;

  @override
  State<PlayerPane> createState() => _PlayerPaneState();
}

class _PlayerPaneState extends State<PlayerPane> {
  Timer? _clock;

  // Bar and buttons over the video. They appear after a channel change, a
  // touch, the Info key, or with the mouse near the edges; then they hide.
  bool _shown = true;
  bool _hovering = false;
  Timer? _hide;
  String? _channelKey;
  bool _locked = false;

  /// Closed on purpose: they stay closed until the mouse goes away and comes
  /// back, or something worth reading happens.
  bool _dismissed = false;
  bool _armed = true;
  bool _byMouse = false;

  // Pointer: visible when it really moves, then it disappears.
  bool _pointer = true;
  Timer? _pointerHide;
  Offset? _from;
  Duration _lastMove = Duration.zero;

  /// Minimum movement: a bump on the desk does not count.
  static const _slop = 6.0;

  /// Band at the bottom and top of the video where the mouse calls the bar: a
  /// strip near the edge, not attached to it, that does not grow with the
  /// screen.
  static double _bottomZone(double height) => (height * 0.1).clamp(36, 80);
  static double _topZone(double height) => (height * 0.06).clamp(28, 52);

  /// Height of the buttons at the top: with the bar visible the mouse may rest
  /// up there.
  static const _cornerHeight = 60.0;

  final _bar = GlobalKey();
  FocusNode? _ownControls;
  FocusNode get _controls =>
      widget.controls ??
      (_ownControls ??= FocusNode(
        debugLabel: tr('Player controls', 'Comandi del lettore'),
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
    // The programme on air changes even without events: redraw every 30 s.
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
    // The Back key always gets you out: no locked screen in a window.
    if (!widget.fullscreen) _locked = false;
  }

  void _onPlayback() {
    final key = _player.channel?.key.value;
    if (key != _channelKey) {
      _channelKey = key;
      _poke();
    }
    // A new error is shown even if the bar had been closed.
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

  /// Tab or remote control inside the bar: it stays visible.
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

  /// With a finger there is no pointer resting on the bar: as long as it is
  /// touched it stays, and then the time starts again from zero.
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

  /// Gone at once, without waiting.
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

  /// How long the bar called by the mouse stays once the mouse leaves.
  Duration get _afterMouse => widget.settings?.infoBarStays ?? false
      ? _player.infoBarTimeout!
      : const Duration(milliseconds: 600);

  /// The mouse moves over the video. As in desktop players, the bar does not
  /// appear at every movement: only near the edges, where the controls are.
  void _onHover(PointerHoverEvent e) {
    if (e.timeStamp - _lastMove > const Duration(milliseconds: 400)) {
      _from = e.localPosition;
    }
    _lastMove = e.timeStamp;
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
        // Already on screen: as long as the mouse is over it, it does not
        // disappear.
        _overlayVisible && (y > height - _barHeight || y < _cornerHeight);
    if (near || (widget.settings?.infoBarAnywhere ?? false)) {
      if (_armed) _show(byMouse: true);
      if (!near) _armed = true;
    } else {
      _armed = true;
      // The mouse had called it, and has left.
      if (_shown && _byMouse && _player.infoBarTimeout != null) {
        _byMouse = false;
        _hideIn(_afterMouse);
      }
    }
  }

  /// Always visible while the channel is opening or in error, with the pointer
  /// over them, and for those using a screen reader (no controls vanishing
  /// under one's fingers). Closed on purpose, they stay closed.
  bool get _overlayVisible =>
      _player.idleCheck.asking ||
      !_dismissed &&
          (_shown ||
              _hovering ||
              _player.state != PlaybackState.playing ||
              _player.ended ||
              // There the picture covers the notice in the middle.
              _player.stalled && _player.videoOnTop.value ||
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
        // Only on TV, where the bar touches the edge: it comes in from below.
        offset: shown || !TvScope.of(context)
            ? Offset.zero
            : const Offset(0, 0.12),
        duration: duration,
        curve: Curves.easeOut,
        child: IgnorePointer(ignoring: !shown, child: _holding(child)),
      ),
    );
  }

  /// The bar is as tall as it needs: the tiles at the bottom sit above it.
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
    // Thumbnail or reduced window: only the essentials. On phones the video is
    // small by nature, but all the controls are needed.
    final tiny =
        !TvScope.of(context) &&
        (widget.mini ||
            !AppFolders.mobile &&
                compact &&
                (window.width < 700 || window.height < 420));
    final pip = widget.pip;
    final tiles = pip?.tiles.length ?? 0;
    final corner = pip?.settings.pipCorner ?? PipCorner.topRight;
    // In full screen the video goes under the notch, the controls do not (on TV
    // the bar already has its margins).
    final notch = TvScope.of(context)
        ? EdgeInsets.zero
        : MediaQuery.paddingOf(context);
    final top = notch.top + (visible ? 60.0 : pipGap);
    final bottom =
        notch.bottom +
        (visible && p.channel != null
            ? min(_barHeight, size.height / 2) + pipGap
            : pipGap);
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
    // From the couch, or with the phone sideways, the rows would not fit in
    // height.
    final columns =
        (tv || size.height < 520) &&
            size.width >= StreamInfoPanel.width * 2 + 24
        ? 2
        : 1;
    _measureBar();
    // Next to the list the bar only fits if enough room is left.
    final cover = size.width - widget.coverLeft >= 360 ? widget.coverLeft : 0.0;
    final pane = MouseRegion(
      // Mouse still over the video: the pointer disappears too.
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
        // Wheel over the video: volume (up = louder).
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
                    : tr(
                        'Video: tap to show or hide the controls',
                        'Video: tocca per mostrare o nascondere i controlli',
                      ),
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
              if (p.stalled) const IgnorePointer(child: _StalledHint()),
              if (pip != null && tiles > 0)
                AnimatedPositioned(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  left: corner.left ? notch.left + pipGap : null,
                  right: corner.left ? null : notch.right + pipGap,
                  top: corner.top ? top : null,
                  bottom: corner.top ? null : bottom,
                  child: PipView(session: pip, tile: tile, area: size),
                ),
              if (stats)
                Positioned(
                  key: const ValueKey('stats'),
                  top: tv ? TvScope.margin.top : notch.top + 12,
                  bottom: notch.bottom + 12,
                  left: tiles > 0 && corner.left
                      ? notch.left + tile.width + pipGap * 2
                      : tv
                      ? TvScope.margin.left
                      : notch.left + 12,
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
                        left: cover > 0 ? cover : notch.left,
                        right: notch.right,
                        bottom: notch.bottom,
                        // The mouse only counts with the bar visible: when
                        // hidden, passing over it must not make it appear.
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
                    // On TV there is no window: no buttons.
                    if (!TvScope.of(context))
                      Positioned(
                        top: notch.top + 6,
                        right: notch.right + 6,
                        child: _overlay(_corner(context, p, tiny)),
                      ),
                    if (_locked)
                      Positioned(
                        top: notch.top + 4,
                        right: notch.right + 4,
                        child: _overlay(
                          unlock: true,
                          FilledButton.icon(
                            key: const Key('player-unlock'),
                            onPressed: () {
                              setState(() => _locked = false);
                              _poke();
                            },
                            icon: const Icon(Icons.lock),
                            label: Text(tr('Unlock touch', 'Sblocca i tocchi')),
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

  /// Window buttons, at the top right.
  Widget _corner(BuildContext context, PlaybackController p, bool tiny) {
    // Dark background: the button stays readable on any video.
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
            tr('Save the frame (S)', 'Salva il fotogramma (S)'),
            Icons.photo_camera_outlined,
            () => takeScreenshot(context, p),
          ),
        if ((widget.touchLock || TouchScope.of(context)) &&
            widget.fullscreen &&
            p.channel != null)
          button(
            'player-lock',
            tr('Lock touch', 'Blocca i tocchi'),
            Icons.lock_open,
            () {
              setState(() => _locked = true);
              _poke();
            },
          ),
        if (widget.onToggleOnTop case final toggle? when !widget.mini && !tiny)
          button(
            'player-on-top',
            widget.onTop
                ? tr(
                    'Stop keeping the window on top (A)',
                    'Non tenere più la finestra in primo piano (A)',
                  )
                : tr(
                    'Window always on top (A)',
                    'Finestra sempre in primo piano (A)',
                  ),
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
            tr(
              'Open in a separate window (W)',
              'Apri in una finestra a parte (W)',
            ),
            Icons.open_in_new,
            detach,
          ),
        if (widget.onToggleMini case final toggle?
            when !widget.fullscreen && (!tiny || widget.mini))
          button(
            'player-mini',
            widget.mini
                ? tr(
                    'Back to the normal window (Esc)',
                    'Torna alla finestra normale (Esc)',
                  )
                : tr(
                    'Mini player on top (P)',
                    'Mini lettore in primo piano (P)',
                  ),
            widget.mini ? Icons.open_in_full : Icons.branding_watermark,
            toggle,
          ),
        if (!widget.mini)
          button(
            'player-fullscreen',
            widget.fullscreen
                ? tr(
                    'Leave full screen (Esc)',
                    'Esci dallo schermo intero (Esc)',
                  )
                : tr('Full screen (F)', 'Schermo intero (F)'),
            widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            widget.onToggleFullscreen,
          ),
      ],
    );
  }
}

/// Nothing playing: what was stopped can be resumed.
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
              ? tr('Choose the main channel', 'Scegli il canale grande')
              : tr('Choose a channel', 'Scegli un canale'),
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
              tr('Resume ${p.name}', 'Riprendi ${p.name}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Volume, written for a moment: changing it does not need the whole bar.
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
            playback.muted ? tr('Mute', 'Muto') : '${playback.volume.round()}%',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

String get _stalledText =>
    tr('Waiting for the source', 'In attesa della sorgente');

/// The picture is still because nothing arrives.
class _StalledHint extends StatelessWidget {
  const _StalledHint();

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 12),
        Container(
          key: const Key('stalled-hint'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _veil,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _stalledText,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Background of the controls over the video: it lets the picture through. Even
/// over white, white texts and [_soft] stay above 4.5:1 (WCAG AA): do not
/// lighten it.
const _veil = Color(0xA8101418);

/// Less important texts.
const _soft = Color(0xDEFFFFFF);

/// Notices: a light amber, readable even on [_veil] over white.
const _amber = Color(0xFFFFE57F);

/// A dark edge around the texts, for light and busy pictures.
const _halo = [Shadow(blurRadius: 3)];

/// The channel bar.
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

  /// Little space: only the essentials.
  final bool compact;

  /// Reduced window: a single row.
  final bool tiny;

  /// There is room for the programme's plot too.
  final bool roomy;

  /// − and + are beside the name, not below: the bar stays lower.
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
    final message =
        playback.message ??
        (playback.stalled && playback.videoOnTop.value ? _stalledText : null);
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
                urls: logosOf(channel.primary),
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
        // With the remote control Back is enough.
        if (tv)
          const TvClock()
        else
          _button(
            'osd-close',
            tr('Hide the bar (O)', 'Nascondi la barra (O)'),
            Icons.close,
            onClose,
          ),
      ],
    );
    final content = SingleChildScrollView(
      // If not everything fits, the controls come first.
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
            // With the remote control you change channel with the arrows, and
            // the variant is among the buttons at the bottom.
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
            if (playback.state == PlaybackState.failed)
              TextButton.icon(
                key: const Key('player-retry'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: playback.retryNow,
                icon: const Icon(Icons.refresh),
                label: Text(
                  playback.retryAt == null
                      ? tr('Try again', 'Riprova')
                      : tr('Try again now', 'Riprova ora'),
                ),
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
          // Edge to edge, fading: a single drawing, light even on the slowest
          // boxes.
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

  /// Thumbnail: pause, previous and next channel, name, mute. The rest is in
  /// the right-click menu and on the keyboard.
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
              // Whatever asks for an answer is visible here too.
              if (asking)
                TextButton(
                  key: const Key('still-watching'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: playback.idleCheck.activity,
                  child: Text(
                    tr(
                      'Are you still watching? Yes, go on',
                      'Stai ancora guardando? Sì, continua',
                    ),
                  ),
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
                        tr('Try again now', 'Riprova ora'),
                        Icons.refresh,
                        playback.retryNow,
                      )
                    else if (playback.ended)
                      _button(
                        'player-again',
                        tr('Watch again (K)', 'Riguarda (K)'),
                        Icons.replay,
                        playback.watchAgain,
                      )
                    else
                      _button(
                        'player-pause',
                        playback.paused
                            ? tr('Resume (K)', 'Riprendi (K)')
                            : tr('Pause (K)', 'Pausa (K)'),
                        playback.paused ? Icons.play_arrow : Icons.pause,
                        playback.state == PlaybackState.playing
                            ? () => playback.setPaused(!playback.paused)
                            : null,
                      ),
                    if (media case final m?
                        when episodes && m.neighbour(-1) != null)
                      _button(
                        'player-episode-before',
                        tr('Previous episode', 'Episodio precedente'),
                        Icons.skip_previous,
                        () => m.playNeighbour(-1),
                      ),
                    if (zap != null && box.maxWidth >= 280)
                      _button(
                        'osd-channel-minus',
                        tr(
                          'Previous channel (PgUp)',
                          'Canale precedente (PagSu)',
                        ),
                        Icons.remove,
                        () => zap(-1),
                      ),
                    Expanded(
                      child: Text(
                        [
                          ?guide.number(channel),
                          channel.name,
                          if (failed) ?playback.message,
                          if (playback.ended) tr('Finished', 'Finito'),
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
                        tr('Next episode', 'Prossimo episodio'),
                        Icons.skip_next,
                        () => m.playNeighbour(1),
                      ),
                    if (zap != null && box.maxWidth >= 280)
                      _button(
                        'osd-channel-plus',
                        tr('Next channel (PgDn)', 'Canale successivo (PagGiù)'),
                        Icons.add,
                        () => zap(1),
                      ),
                    _button(
                      'player-mute',
                      playback.muted
                          ? tr(
                              'Turn the audio back on (M)',
                              'Riattiva l\'audio (M)',
                            )
                          : tr('Mute (M)', 'Muto (M)'),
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

  /// Where what is being watched comes from: group and playlist, then the
  /// variant.
  List<Widget> _about(
    ChannelNode channel,
    ChannelVariant variant,
    DateTime? failoverAt,
  ) {
    final i = playback.variantIndex;
    // For a film or a recording the origin says nothing.
    final plain = !MediaLibrary.isMedia(channel) && !isRecording(channel);
    final group = variant.entry.group;
    final where = [
      if (plain) ...[
        if (group != null && group.isNotEmpty) group,
        if (variant.source.name.isNotEmpty) variant.source.name,
      ],
      if (variant.geoBlocked && i == null)
        tr('blocked by country', 'bloccato per Paese'),
      if (variant.protection == Protection.protected)
        tr('protected (DRM)', 'protetto (DRM)'),
      if (vpn?.profileOf(variant.route) case final p?)
        tr('VPN “${p.name}”', 'VPN «${p.name}»'),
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
          tr(
            'Variant ${i + 1} of ${channel.variants.length}: ${variant.label}${failoverAt == null ? '' : ' · fallback at ${_Programme._hm(failoverAt)}'}',
            'Variante ${i + 1} di ${channel.variants.length}: ${variant.label}'
                // Written, not only coloured: it is a fallback.
                '${failoverAt == null ? '' : ' · ripiego alle ${_Programme._hm(failoverAt)}'}',
          ),
          Colors.white,
        ),
      if (where.isNotEmpty) line('osd-where', where, _soft),
    ];
  }

  /// − and + for the channel and, if there is more than one, for the variant.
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
              before: tr(
                'Previous channel (PgUp)',
                'Canale precedente (PagSu)',
              ),
              after: tr('Next channel (PgDn)', 'Canale successivo (PagGiù)'),
              onStep: zap,
              child: Text(tr('Channel', 'Canale')),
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
      before: tr('Previous variant', 'Variante precedente'),
      after: tr('Next variant (Q)', 'Variante successiva (Q)'),
      onStep: (d) => unawaited(playback.stepVariant(d)),
      child: PopupMenuButton<ChannelVariant>(
        key: const Key('osd-variants'),
        tooltip: tr('Choose the variant', 'Scegli la variante'),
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
                  tr(
                    'Variant ${i + 1}/${channel.variants.length}',
                    'Variante ${i + 1}/${channel.variants.length}',
                  ),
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

  /// Notices that ask something of the viewer.
  List<Widget> _notices(BuildContext context, ChannelNode channel) => [
    _SleepStatus(timer: playback.sleepTimer),
    if (playback.replayTitle case final title?)
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          const Icon(Icons.replay, size: 16, color: _soft),
          Text(
            tr(
              'Catch-up: ${title.isEmpty ? '(untitled)' : title}',
              'Replay: ${title.isEmpty ? '(senza titolo)' : title}',
            ),
            style: const TextStyle(color: _soft),
          ),
          TextButton(
            key: const Key('replay-live'),
            onPressed: () => playback.play(channel),
            child: Text(tr('Back to live', 'Torna alla diretta')),
          ),
        ],
      ),
    if (playback.idleCheck.asking) _StillWatching(playback.idleCheck),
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
        tr(
          'Shrink into a tile and watch something else (Y)',
          'Riduci in un riquadro e guarda altro (Y)',
        ),
        Icons.picture_in_picture_alt,
        onPip,
      ),
    if (pip case final s? when s.tiles.isNotEmpty)
      _button(
        'player-pip-swap',
        tr('Swap with the tile (X)', 'Scambia col riquadro (X)'),
        Icons.swap_horiz,
        () async {
          final text = await s.swapNext();
          if (context.mounted) showPipMessage(context, text);
        },
      ),
    _button(
      'player-tracks',
      tr(
        'Audio, subtitles and picture (T)',
        'Audio, sottotitoli e immagine (T)',
      ),
      Icons.subtitles_outlined,
      () => showTracksDialog(context, playback, settings: settings),
    ),
    // On TV it is already among the written buttons; for a finger the label is
    // needed, where it does not push the other buttons out.
    if (TouchScope.of(context) && !TvScope.of(context) && !compact)
      TextButton.icon(
        key: const Key('player-stats'),
        style: TextButton.styleFrom(foregroundColor: Colors.white),
        onPressed: _toggleStats,
        icon: const Icon(Icons.analytics_outlined),
        label: Text(tr('Technical info', 'Info tecniche')),
      )
    else if (!TvScope.of(context))
      _button(
        'player-stats',
        playback.showStats.value
            ? tr('Close the technical info (I)', 'Chiudi le info tecniche (I)')
            : tr('Technical info (I)', 'Info tecniche (I)'),
        Icons.analytics_outlined,
        _toggleStats,
      ),
    _SleepButton(timer: playback.sleepTimer, programmeEnd: programmeEnd),
    ...extra,
    // On TV the volume is the remote control's.
    if (!TvScope.of(context))
      VolumeButton(playback: playback, slider: !compact),
  ];
}

/// Labels of what really arrives: resolution, frames, codec, audio.
class _Badges extends StatefulWidget {
  const _Badges({
    required this.playback,
    required this.visible,
    required this.all,
  });

  final PlaybackController playback;
  final bool visible;

  /// All of them, or only the resolution.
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
    // The bar redraws at every state change: asking then is enough.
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
      // Right after starting not everything is known yet, and the bitrate
      // changes.
      if (!(_again?.isActive ?? false)) {
        _again = Timer(
          Duration(seconds: s.height == null ? 1 : 3),
          () => unawaited(_read()),
        );
      }
    } on Object {
      // Engine closed: no labels.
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

/// `−  name  +`: to move to the previous or the next one.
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

/// Previous and next episode (nothing, for a film).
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
            tooltip: tr('Previous episode', 'Episodio precedente'),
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
            label: Text(
              tr(
                'Next: S${e.season} E${e.number}',
                'Prossimo: S${e.season} E${e.number}',
              ),
            ),
          ),
      ],
    );
  }
}

/// Records the channel being watched, or stops the recording.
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
        label: Text(
          on
              ? tr('Stop the recording', 'Ferma la registrazione')
              : tr('Record', 'Registra'),
        ),
      );
    },
  );
}

class _Programme extends StatelessWidget {
  const _Programme(this.p, {required this.current, this.plot = false});

  /// Also what it is about.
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
      // With greatly enlarged text it would take room away from the title.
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
                  current
                      ? p.title
                      : tr('Next: ${p.title}', 'Dopo: ${p.title}'),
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
                left == null
                    ? time
                    : tr('$time · $left min left', '$time · ancora $left min'),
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
                semanticsLabel: tr(
                  'Progress of the programme',
                  'Avanzamento del programma',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Minutes offered by the sleep timer.
const sleepChoices = [15, 30, 60, 90];

/// Sleep timer with the minutes typed by the user.
Future<void> askSleepMinutes(BuildContext context, SleepTimer timer) async {
  final minutes = await showDialog<int>(
    context: context,
    builder: (_) => const _MinutesDialog(),
  );
  if (minutes != null) timer.start(Duration(minutes: minutes));
}

/// Sleep timer menu.
class _SleepButton extends StatelessWidget {
  const _SleepButton({required this.timer, required this.programmeEnd});

  final SleepTimer timer;

  /// End of the programme on air, if the guide knows it.
  final DateTime? programmeEnd;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timer,
    builder: (context, _) {
      final end = programmeEnd;
      return PopupMenuButton<String>(
        key: const Key('sleep-timer'),
        tooltip: timer.active
            ? tr(
                'Sleep timer: ${formatRemaining(timer.remaining)}',
                'Timer di spegnimento: ${formatRemaining(timer.remaining)}',
              )
            : tr('Sleep timer', 'Timer di spegnimento'),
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
            PopupMenuItem(
              value: '$m',
              child: Text(tr('In $m minutes', 'Tra $m minuti')),
            ),
          if (end != null && end.isAfter(DateTime.now().toUtc()))
            PopupMenuItem(
              value: 'end',
              child: Text(
                tr(
                  'At the end of the programme (${_Programme._hm(end)})',
                  'A fine programma (${_Programme._hm(end)})',
                ),
              ),
            ),
          PopupMenuItem(
            value: 'custom',
            child: Text(tr('You choose…', 'Scegli tu…')),
          ),
          const PopupMenuDivider(),
          if (SleepTimer.canCloseApp)
            CheckedPopupMenuItem(
              value: 'close',
              checked: timer.action == SleepAction.closeApp,
              child: Text(
                tr('At the end close the app', "Alla fine chiudi l'app"),
              ),
            ),
          if (timer.active)
            PopupMenuItem(
              value: 'cancel',
              child: Text(tr('Cancel the timer', 'Annulla il timer')),
            ),
        ],
      );
    },
  );
}

/// Timer row in the bar: time left and, in the last minute, "Postpone" and
/// "Cancel" (discreet notice, no popup on the video).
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
          ? tr('the app closes', "l'app si chiude")
          : tr('playback stops', 'la riproduzione si ferma');
      final text = timer.atProgrammeEnd
          ? tr(
              'At the end of the programme $what (in $left)',
              'A fine programma $what (tra $left)',
            )
          : tr('In $left $what', 'Tra $left $what');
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
                child: Text(tr('Postpone 15 min', 'Rimanda di 15 min')),
              ),
              TextButton(
                key: const Key('sleep-cancel'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: timer.cancel,
                child: Text(tr('Cancel', 'Annulla')),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// "Are you still watching?", with its answer.
class _StillWatching extends StatelessWidget {
  const _StillWatching(this.check);

  final IdleCheck check;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        const Icon(Icons.visibility, size: 16, color: _amber),
        Text(
          tr(
            'Are you still watching? Without an answer playback stops in one '
                'minute.',
            'Stai ancora guardando? Senza risposta la riproduzione '
                'si ferma tra un minuto.',
          ),
          style: const TextStyle(color: _amber),
        ),
        TextButton(
          key: const Key('still-watching'),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: check.activity,
          child: Text(tr('Yes, go on', 'Sì, continua')),
        ),
      ],
    ),
  );
}

/// The notices that playback is about to stop, where there is no video bar
/// (multiview). Nothing the rest of the time.
class StopNotices extends StatelessWidget {
  const StopNotices({super.key, required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    final timer = playback.sleepTimer, check = playback.idleCheck;
    return ListenableBuilder(
      listenable: Listenable.merge([timer, check]),
      builder: (_, _) => timer.warning || check.asking
          ? Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (timer.warning) _SleepStatus(timer: timer),
                  if (check.asking) _StillWatching(check),
                ],
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Custom duration in minutes (1–720).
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
    title: Text(tr('Sleep timer', 'Timer di spegnimento')),
    content: TextField(
      key: const Key('sleep-minutes'),
      controller: _field,
      autofocus: true,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: tr('Minutes', 'Minuti'),
        helperText: tr('From 1 to 720', 'Da 1 a 720'),
        errorText: _value == null
            ? tr('Type a number from 1 to 720', 'Scrivi un numero da 1 a 720')
            : null,
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (_value != null) Navigator.pop(context, _value);
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        onPressed: _value == null ? null : () => Navigator.pop(context, _value),
        child: Text(tr('Start', 'Avvia')),
      ),
    ],
  );
}

class VolumeButton extends StatelessWidget {
  const VolumeButton({super.key, required this.playback, this.slider = true});

  /// The slider too, not only mute.
  final bool slider;

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        key: const Key('player-mute'),
        tooltip: playback.muted
            ? tr('Unmute (M)', 'Togli il muto (M)')
            : tr('Mute (M)', 'Muto (M)'),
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
