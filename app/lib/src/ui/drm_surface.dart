// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show Factory, ValueListenable, listEquals;
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, OneSequenceGestureRecognizer;
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart' show OfficialVideo;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../drm_engine.dart';
import '../playback.dart';

/// The video of protected channels: inside the app where the system allows it,
/// otherwise the notice that it is being watched in the browser.
class DrmSurface extends StatelessWidget {
  const DrmSurface({super.key, required this.engine, this.playback});

  final DrmEngine engine;

  /// Who must know that a channel given up is opened again (`null` = nobody).
  final PlaybackController? playback;

  /// "Reopen the window".
  Future<void> _reopen() {
    final p = playback;
    if (p == null || p.state != PlaybackState.failed) {
      return engine.showBrowser();
    }
    engine.leavePage();
    return p.retryNow();
  }

  /// The guide has a frame of its own over the page being watched, which keeps
  /// its web view: a second one would take the channel away from it, and the
  /// official players do not fit there. Only the Windows view moves by itself.
  bool _elsewhere(BuildContext context) =>
      (!Platform.isWindows || engine.official != null) &&
      !(ModalRoute.of(context)?.isFirst ?? true);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: engine.place,
    builder: (context, place, _) => switch (place) {
      DrmPlace.embedded when _elsewhere(context) => const _Behind(),
      _ when engine.official != null => _Official(
        engine: engine,
        video: engine.official!,
        place: place,
        reopen: _reopen,
      ),
      DrmPlace.embedded when Platform.isAndroid => _AndroidView(
        address: '${engine.address}',
      ),
      DrmPlace.embedded when Platform.isMacOS => _MacView(
        address: '${engine.address}',
      ),
      DrmPlace.embedded => _WindowsView(address: '${engine.address}'),
      DrmPlace.browser => ValueListenableBuilder(
        valueListenable: engine.inWindow,
        builder: (context, window, _) => window
            ? _InBrowser(
                engine: engine,
                text: tr(
                  'Protected channel: it plays in the window next to this one, which '
                      'has the official DRM module',
                  'Canale protetto: si guarda nella finestra qui accanto, '
                      'che ha il modulo DRM ufficiale',
                ),
                button: tr('Reopen the window', 'Riapri la finestra'),
                open: _reopen,
              )
            : _InBrowser(engine: engine, open: _reopen),
      ),
      _ => const SizedBox.expand(),
    },
  );
}

/// In place of a second copy of the video.
class _Behind extends StatelessWidget {
  const _Behind();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Text(
        tr(
          'This channel goes on behind this page',
          'Questo canale continua dietro questa pagina',
        ),
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
    ),
  );
}

/// The official YouTube or Twitch player: whole, usable and never covered, as
/// the two services require.
class _Official extends StatefulWidget {
  const _Official({
    required this.engine,
    required this.video,
    required this.place,
    required this.reopen,
  });

  final DrmEngine engine;
  final OfficialVideo video;
  final DrmPlace? place;
  final Future<void> Function() reopen;

  @override
  State<_Official> createState() => _OfficialState();
}

class _OfficialState extends State<_Official> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Only inside the app: in the browser it is a tab like any other.
    void visible(bool on) {
      if (widget.place == DrmPlace.embedded) widget.engine.setVisible(on);
    }

    _lifecycle = AppLifecycleListener(
      onHide: () => visible(false),
      onShow: () => visible(true),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.engine, name = widget.video.service.label;
    switch (widget.place) {
      case DrmPlace.embedded:
        return LayoutBuilder(
          builder: (context, box) {
            final (w, h) = widget.video.service.smallest;
            if (box.maxWidth < w || box.maxHeight < h) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) engine.noRoom();
              });
              return _InBrowser(
                engine: engine,
                text: tr(
                  'The $name player wants more room: enlarge, turn the phone or '
                      'open it on $name',
                  'Il lettore di $name vuole più spazio: ingrandisci, gira '
                      'il telefono o aprilo su $name',
                ),
                button: tr('Open on $name', 'Apri su $name'),
                open: engine.openPage,
              );
            }
            final address = '${engine.address}';
            return Platform.isAndroid
                ? _AndroidView(
                    key: ValueKey(address),
                    address: address,
                    interactive: true,
                  )
                : _WindowsView(address: address, interactive: true);
          },
        );
      case DrmPlace.browser:
        return ValueListenableBuilder(
          valueListenable: engine.inWindow,
          builder: (context, window, _) => _InBrowser(
            engine: engine,
            text: window
                ? tr(
                    'It plays in the window next to this one, with the official $name '
                        'player',
                    'Si guarda nella finestra qui accanto, col lettore ufficiale '
                        'di $name',
                  )
                : tr(
                    'It plays in the browser, with the official $name player',
                    'Si guarda nel browser, col lettore ufficiale di $name',
                  ),
            button: window
                ? tr('Reopen the window', 'Riapri la finestra')
                : tr('Reopen the page', 'Riapri la pagina'),
            open: widget.reopen,
          ),
        );
      case DrmPlace.outside:
        return _InBrowser(
          engine: engine,
          text: tr(
            'It plays on $name, which opened outside Palinsestra',
            'Si guarda su $name, che si è aperto fuori da Palinsestra',
          ),
          button: tr('Reopen $name', 'Riapri $name'),
          open: engine.openPage,
        );
      default:
        return const SizedBox.expand();
    }
  }
}

class _InBrowser extends StatelessWidget {
  const _InBrowser({
    required this.engine,
    required this.open,
    this.text,
    this.button,
  });

  final DrmEngine engine;
  final String? text;
  final String? button;

  /// What the button opens.
  final Future<void> Function() open;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.open_in_browser, size: 40, color: Colors.white70),
          const SizedBox(height: 12),
          ValueListenableBuilder(
            valueListenable: engine.waitingForClick,
            builder: (context, waiting, _) => Semantics(
              liveRegion: true,
              child: Text(
                waiting
                    ? tr(
                        'The page is waiting for you to click “Start the video”',
                        'La pagina aspetta un tuo clic su "Avvia il video"',
                      )
                    : text ??
                          tr(
                            'Protected channel: it plays in the browser, which has the '
                                'official DRM module',
                            'Canale protetto: si guarda nel browser, che ha il modulo '
                                'DRM ufficiale',
                          ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            key: const Key('drm-browser'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              try {
                await open();
              } on Object {
                messenger?.showSnackBar(
                  SnackBar(
                    content: Text(
                      tr(
                        'Could not open the browser',
                        'Non riesco ad aprire il browser',
                      ),
                    ),
                  ),
                );
              }
            },
            child: Text(button ?? tr('Reopen the page', 'Riapri la pagina')),
          ),
        ],
      ),
    ),
  );
}

/// System WebView. Touches stay with the app's controls, unless [interactive]
/// (official players: controls and ads are theirs).
class _AndroidView extends StatelessWidget {
  const _AndroidView({
    super.key,
    required this.address,
    this.interactive = false,
  });

  final String address;
  final bool interactive;
  static const _type = 'palinsestra/drm';

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !interactive,
    child: PlatformViewLink(
      viewType: _type,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: {
          if (interactive)
            const Factory<OneSequenceGestureRecognizer>(
              EagerGestureRecognizer.new,
            ),
        },
        hitTestBehavior: interactive
            ? PlatformViewHitTestBehavior.opaque
            : PlatformViewHitTestBehavior.transparent,
      ),
      // Hybrid composition: protected video cannot be copied into a texture, it
      // must remain a real view.
      onCreatePlatformView: (params) =>
          PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: _type,
              layoutDirection: TextDirection.ltr,
              creationParams: {'address': address, 'interactive': interactive},
              creationParamsCodec: const StandardMessageCodec(),
            )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..create(),
    ),
  );
}

/// The system's web view, with Apple's official module: a real view under the
/// app's controls, which keep the mouse (`macos/Runner/DrmView.swift`).
class _MacView extends StatelessWidget {
  const _MacView({required this.address});

  final String address;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AppKitView(
      key: ValueKey(address),
      viewType: 'palinsestra/drm',
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      creationParams: address,
      creationParamsCodec: const StandardMessageCodec(),
    ),
  );
}

/// WebView2 is a Windows window above Flutter's: its place is held here, and
/// the runner moves it where needed. With a menu or dialog open it hides,
/// otherwise it would cover them.
class _WindowsView extends StatefulWidget {
  const _WindowsView({required this.address, this.interactive = false});

  final String address;

  /// Mouse and keys go to the video, not to the app.
  final bool interactive;

  @override
  State<_WindowsView> createState() => _WindowsViewState();
}

class _WindowsViewState extends State<_WindowsView> {
  /// Who is showing the video now (the guide has a frame of its own).
  static _WindowsViewState? _owner;

  List<Object?>? _sent;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    // `willHandlePopInternally`: the groups drawer.
    _covered =
        route != null && (!route.isCurrent || route.willHandlePopInternally);
  }

  @override
  void dispose() {
    if (identical(_owner, this)) {
      _owner = null;
      _call('hide');
    }
    super.dispose();
  }

  /// After every frame (without requesting new ones) it checks the position.
  void _follow() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    _place();
    _follow();
  });

  void _place() {
    final box = context.findRenderObject();
    if (_covered || box is! RenderBox || !box.hasSize) {
      _sent = null;
      if (identical(_owner, this)) {
        _owner = null;
        _call('hide');
      }
      return;
    }
    final ratio = View.of(context).devicePixelRatio;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final now = [
      widget.address,
      for (final v in [rect.left, rect.top, rect.width, rect.height])
        (v * ratio).round(),
      widget.interactive,
    ];
    if (identical(_owner, this) && listEquals(now, _sent)) return;
    _owner = this;
    _sent = now;
    _call('show', now);
  }

  static void _call(String method, [Object? arguments]) => unawaited(
    DrmHost.channel.invokeMethod<void>(method, arguments).catchError((_) {}),
  );

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// Place of the video under the controls. Usually it fills it all; when the
/// video is necessarily above everything ([onTop]) it shrinks while the
/// controls are visible, so it does not cover them.
class VideoSlot extends StatefulWidget {
  const VideoSlot({
    super.key,
    required this.onTop,
    required this.controls,
    required this.bar,
    required this.child,
    this.top = 0,
    this.left = 0,
    this.right = 0,
  });

  final ValueListenable<bool> onTop;

  /// The controls are visible now.
  final bool controls;

  /// The bottom bar, to be measured.
  final GlobalKey bar;
  final double top;

  /// Space for what stays at the side even without controls (info, tiles).
  final double left;
  final double right;
  final Widget child;

  @override
  State<VideoSlot> createState() => _VideoSlotState();
}

class _VideoSlotState extends State<VideoSlot> {
  double _bar = 0;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.onTop,
    builder: (context, onTop, _) {
      final around = onTop && widget.controls;
      if (around) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final height = widget.bar.currentContext?.size?.height;
          if (mounted && height != null && height != _bar) {
            setState(() => _bar = height);
          }
        });
      }
      return Padding(
        padding: onTop
            ? EdgeInsets.fromLTRB(
                widget.left,
                around ? widget.top : 0,
                widget.right,
                around ? _bar : 0,
              )
            : EdgeInsets.zero,
        child: widget.child,
      );
    },
  );
}
