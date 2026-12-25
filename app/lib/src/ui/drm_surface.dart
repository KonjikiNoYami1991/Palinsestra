// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show Factory, ValueListenable, listEquals;
import 'package:flutter/gestures.dart' show OneSequenceGestureRecognizer;
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../drm_engine.dart';

/// Il video dei canali protetti: dentro l'app dove il sistema lo permette,
/// altrimenti l'avviso che si sta guardando nel browser.
class DrmSurface extends StatelessWidget {
  const DrmSurface({super.key, required this.engine});

  final DrmEngine engine;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: engine.place,
    builder: (context, place, _) => switch (place) {
      DrmPlace.embedded when Platform.isAndroid => _AndroidView(
        address: '${engine.address}',
      ),
      DrmPlace.embedded => _WindowsView(address: '${engine.address}'),
      DrmPlace.browser => _InBrowser(engine: engine),
      _ => const SizedBox.expand(),
    },
  );
}

class _InBrowser extends StatelessWidget {
  const _InBrowser({required this.engine});

  final DrmEngine engine;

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
                    ? 'Il browser aspetta un tuo clic su "Avvia il video"'
                    : 'Canale protetto: si guarda nel browser, che ha il '
                          'modulo DRM ufficiale',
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
                await engine.showBrowser();
              } on Object {
                messenger?.showSnackBar(
                  const SnackBar(
                    content: Text('Non riesco ad aprire il browser'),
                  ),
                );
              }
            },
            child: const Text('Riapri la pagina'),
          ),
        ],
      ),
    ),
  );
}

/// WebView di sistema. I tocchi restano ai comandi dell'app.
class _AndroidView extends StatelessWidget {
  const _AndroidView({required this.address});

  final String address;
  static const _type = 'palinsestra/drm';

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: PlatformViewLink(
      viewType: _type,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      // Composizione ibrida: il video protetto non si può copiare in una
      // texture, deve restare una vista vera.
      onCreatePlatformView: (params) =>
          PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: _type,
              layoutDirection: TextDirection.ltr,
              creationParams: address,
              creationParamsCodec: const StandardMessageCodec(),
            )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..create(),
    ),
  );
}

/// WebView2 è una finestra di Windows sopra quella di Flutter: qui si tiene
/// il posto, e il runner la sposta dove serve. Con un menù o un dialogo
/// aperto si nasconde, altrimenti lo coprirebbe.
class _WindowsView extends StatefulWidget {
  const _WindowsView({required this.address});

  final String address;

  @override
  State<_WindowsView> createState() => _WindowsViewState();
}

class _WindowsViewState extends State<_WindowsView> {
  /// Chi mostra il video adesso (la guida ha un suo riquadro).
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
    // `willHandlePopInternally`: il cassetto dei gruppi.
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

  /// Dopo ogni fotogramma (senza chiederne di nuovi) controlla la posizione.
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

/// Posto del video sotto ai comandi. Di solito lo riempie tutto; quando il
/// video sta per forza sopra a tutto ([onTop]) si restringe finché i comandi
/// sono visibili, così non li copre.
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

  /// I comandi sono visibili adesso.
  final bool controls;

  /// La barra in basso, da misurare.
  final GlobalKey bar;
  final double top;

  /// Spazio di ciò che sta di lato anche senza comandi (info, riquadri).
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
