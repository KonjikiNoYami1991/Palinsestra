// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerExitEvent, PointerHoverEvent;
import 'package:material_ui/material_ui.dart';

import 'home_page.dart' show UnlessTyping;

/// Un pannello che entra da sinistra quando il mouse va verso quel bordo, e se
/// ne va quando il mouse torna a destra.
///
/// Le due soglie sono diverse apposta: si apre a [enter] dal bordo, si chiude
/// solo [leave] oltre il pannello. Così sul confine non va e viene.
class EdgePanel extends StatefulWidget {
  const EdgePanel({
    super.key,
    required this.enabled,
    required this.width,
    required this.panel,
    required this.child,
    this.onOpen,
  });

  static const enter = 28.0;
  static const leave = 56.0;

  /// Attese: chi passa di lì per caso non lo apre, chi sbanda non lo chiude.
  static const openAfter = Duration(milliseconds: 120);
  static const closeAfter = Duration(milliseconds: 250);

  final bool enabled;
  final double width;
  final WidgetBuilder panel;
  final Widget child;

  /// Si è aperto o chiuso.
  final ValueChanged<bool>? onOpen;

  @override
  State<EdgePanel> createState() => EdgePanelState();
}

class EdgePanelState extends State<EdgePanel>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  final _inside = FocusNode(
    debugLabel: 'Pannello dal bordo',
    canRequestFocus: false,
    skipTraversal: true,
  );
  Timer? _wait;
  bool _open = false;

  /// Il mouse ci è entrato: aperto da tastiera, aspetta che succeda.
  bool _visited = false;

  bool get isOpen => _open;

  @override
  void didUpdateWidget(EdgePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && (_open || _slide.value > 0)) {
      _wait?.cancel();
      _open = false;
      _slide.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onOpen?.call(false);
      });
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _slide.dispose();
    _inside.dispose();
    super.dispose();
  }

  void toggle() => _set(!_open);

  void _set(bool on, {bool byMouse = false}) {
    _cancel();
    if (!mounted || on == _open || on && !widget.enabled) return;
    setState(() => _open = on);
    _visited = byMouse;
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = on ? 1 : 0;
    } else {
      unawaited(
        (on ? _slide.forward() : _slide.reverse()).orCancel.then<void>(
          (_) {},
          onError: (_) {},
        ),
      );
    }
    // La tastiera torna alla pagina: i tasti del video devono funzionare.
    if (!on && _inside.hasFocus) {
      FocusManager.instance.primaryFocus?.unfocus(
        disposition: UnfocusDisposition.previouslyFocusedChild,
      );
    }
    widget.onOpen?.call(on);
  }

  void _cancel() {
    _wait?.cancel();
    _wait = null;
  }

  void _after(Duration time, bool on) =>
      _wait ??= Timer(time, () => _set(on, byMouse: true));

  void _hover(PointerHoverEvent e) {
    if (e.kind != PointerDeviceKind.mouse || !widget.enabled) return;
    final x = e.localPosition.dx;
    if (!_open) {
      x <= EdgePanel.enter ? _after(EdgePanel.openAfter, true) : _cancel();
      return;
    }
    if (x <= widget.width) _visited = true;
    _maybeClose(x);
  }

  void _maybeClose(double x) {
    // Mentre si scrive nella ricerca resta: lo chiude un clic sul video.
    if (x > widget.width + EdgePanel.leave && _visited && !_searching) {
      _after(EdgePanel.closeAfter, false);
    } else {
      _cancel();
    }
  }

  bool get _searching => _inside.hasFocus && UnlessTyping.typing;

  /// Uscito dalla finestra o finito sopra un menù. Se era sul pannello, resta.
  void _exit(PointerExitEvent e) =>
      _open ? _maybeClose(e.localPosition.dx) : _cancel();

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: _hover,
    onExit: _exit,
    child: Listener(
      onPointerDown: (e) {
        if (_open && e.localPosition.dx > widget.width) _set(false);
      },
      // Sempre lo stesso Stack: il video non si ricrea.
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: widget.width,
            child: AnimatedBuilder(
              animation: _slide,
              builder: (context, _) => _slide.value == 0
                  ? const SizedBox.shrink()
                  : FractionalTranslation(
                      translation: Offset(
                        Curves.easeOut.transform(_slide.value) - 1,
                        0,
                      ),
                      child: Focus(
                        focusNode: _inside,
                        child: Material(
                          key: const Key('edge-panel'),
                          elevation: 12,
                          // Si intravede il video; i testi restano leggibili.
                          color: Theme.of(context).colorScheme.surface
                              .withValues(alpha: 0.82),
                          child: widget.panel(context),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    ),
  );
}
