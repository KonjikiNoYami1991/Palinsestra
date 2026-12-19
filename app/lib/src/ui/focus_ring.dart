// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Anello di focus comune a tutta l'app, disegnato sopra ogni schermata
/// (dialoghi compresi) attorno all'elemento che ha il focus.
///
/// L'evidenziazione standard di Material è una velatura leggera, poco
/// visibile da divano col telecomando; qui c'è un bordo spesso nel colore
/// primario (contrasto ≥ 3:1 sullo sfondo, WCAG 1.4.11 e 2.4.7) con un filo
/// interno di colore opposto, che resta visibile anche sopra il video.
/// Compare solo per chi usa tastiera o telecomando (non al tocco o al clic).
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<FocusRing> createState() => FocusRingState();
}

class FocusRingState extends State<FocusRing> {
  final _rect = ValueNotifier<Rect?>(null);
  final _box = GlobalKey();

  /// Riquadro attualmente evidenziato (coordinate locali), se c'è.
  @visibleForTesting
  Rect? get rect => _rect.value;

  @override
  void initState() {
    super.initState();
    // Dopo ogni fotogramma: il focus può spostarsi anche senza notifiche
    // (scorrimento, ridimensionamento).
    SchedulerBinding.instance.addPostFrameCallback(_afterFrame);
    FocusManager.instance.addListener(_schedule);
    FocusManager.instance.addHighlightModeListener(_onMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_schedule);
    FocusManager.instance.removeHighlightModeListener(_onMode);
    _rect.dispose();
    super.dispose();
  }

  void _onMode(FocusHighlightMode _) => _schedule();

  void _schedule() {
    if (mounted) SchedulerBinding.instance.scheduleFrame();
  }

  void _afterFrame(Duration _) {
    if (!mounted) return;
    // Dopo il fotogramma: il ridisegno dell'anello ne chiede un altro.
    _rect.value = _compute();
    SchedulerBinding.instance.addPostFrameCallback(_afterFrame);
  }

  Rect? _compute() {
    final fm = FocusManager.instance;
    if (fm.highlightMode != FocusHighlightMode.traditional) return null;
    final node = fm.primaryFocus;
    final box = _box.currentContext?.findRenderObject() as RenderBox?;
    if (node == null || node.context == null || box == null) return null;
    if (!box.hasSize || !node.context!.mounted) return null;
    final r = node.rect;
    if (r.isEmpty) return null;
    final local = Rect.fromPoints(
      box.globalToLocal(r.topLeft),
      box.globalToLocal(r.bottomRight),
    );
    // Contenitori grandi (pagina intera, pannelli) non vanno incorniciati:
    // il focus vero arriva al primo tasto freccia.
    final area = box.size.width * box.size.height;
    if (local.width * local.height > area * 0.4) return null;
    return local;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      key: _box,
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          child: CustomPaint(
            painter: _RingPainter(
              _rect,
              outer: scheme.primary,
              inner: scheme.surface,
            ),
          ),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.rect, {required this.outer, required this.inner})
    : super(repaint: rect);

  final ValueNotifier<Rect?> rect;
  final Color outer;
  final Color inner;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect.value;
    if (r == null) return;
    // Il bordo resta dentro lo schermo anche per elementi a filo.
    final bounds = (Offset.zero & size).deflate(2);
    final ring = r.inflate(1).intersect(bounds);
    if (ring.isEmpty) return;
    final rr = RRect.fromRectAndRadius(ring, const Radius.circular(8));
    canvas
      ..drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = outer,
      )
      ..drawRRect(
        rr.deflate(2.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = inner,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.outer != outer || old.inner != inner || old.rect != rect;
}
