// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../folders.dart';
import '../settings.dart';

/// Misura e disposizione adatte alle dita sui computer con lo schermo
/// tattile: comandi più grandi e distanziati, tastierino a schermo, pulsanti
/// per ciò che altrimenti si fa solo da tastiera.
///
/// Con [TouchUi.auto] segue l'ultimo tipo di input. Il cambio avviene quando
/// il dito si alza: se i comandi si spostassero mentre si tocca, si
/// premerebbe quello accanto.
class TouchScope extends StatefulWidget {
  const TouchScope({super.key, required this.mode, required this.child});

  final TouchUi mode;
  final Widget child;

  /// `true` = l'interfaccia deve essere adatta alle dita.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Touch>()?.active ?? false;

  @override
  State<TouchScope> createState() => _TouchScopeState();
}

class _TouchScopeState extends State<TouchScope> {
  bool _fingers = false;
  final _down = <int>{};
  double _moved = 0;
  final _sinceTouch = Stopwatch();

  /// Movimento del mouse che conta: non un colpetto al tavolo.
  static const _slop = 24.0;

  /// Dopo un tocco alcuni sistemi mandano anche un finto movimento del mouse.
  static const _echo = Duration(milliseconds: 700);

  bool get _active => switch (widget.mode) {
    TouchUi.always => true,
    TouchUi.never => false,
    // Telefoni e tablet hanno già la loro interfaccia.
    TouchUi.auto => _fingers && !AppFolders.mobile,
  };

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    super.dispose();
  }

  void _use({required bool fingers}) {
    _moved = 0;
    if (_fingers == fingers) return;
    if (widget.mode == TouchUi.auto) {
      setState(() => _fingers = fingers);
    } else {
      _fingers = fingers;
    }
  }

  void _onPointer(PointerEvent e) {
    final finger = switch (e.kind) {
      PointerDeviceKind.touch ||
      PointerDeviceKind.stylus ||
      PointerDeviceKind.invertedStylus => true,
      _ => false,
    };
    if (finger) {
      switch (e) {
        case PointerDownEvent():
          _down.add(e.pointer);
        case PointerUpEvent():
          _down.remove(e.pointer);
          if (_down.isEmpty) _use(fingers: true);
        case PointerCancelEvent():
          _down.remove(e.pointer);
        default:
      }
      _sinceTouch
        ..reset()
        ..start();
      return;
    }
    if (!_fingers ||
        _down.isNotEmpty ||
        _sinceTouch.isRunning && _sinceTouch.elapsed < _echo) {
      return;
    }
    switch (e) {
      case PointerHoverEvent():
        _moved += e.delta.distance;
        if (_moved > _slop) _use(fingers: false);
      case PointerUpEvent() || PointerSignalEvent() || PointerPanZoomEndEvent():
        _use(fingers: false);
      default:
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Touch(
      active: _active,
      // Sempre un Theme: togliendolo la pagina si ricreerebbe da capo.
      child: Theme(
        data: _active ? touchTheme(theme) : theme,
        child: widget.child,
      ),
    );
  }
}

class _Touch extends InheritedWidget {
  const _Touch({required this.active, required super.child});

  final bool active;

  @override
  bool updateShouldNotify(_Touch old) => old.active != active;
}

/// [base] con comandi più grandi: 56 dp invece di 48.
ThemeData touchTheme(ThemeData base) => base.copyWith(
  visualDensity: const VisualDensity(horizontal: 2, vertical: 2),
  // I pulsanti con la sola icona non seguono la densità.
  iconButtonTheme: IconButtonThemeData(
    style: const ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.square(56)),
      iconSize: WidgetStatePropertyAll(28),
    ).merge(base.iconButtonTheme.style),
  ),
  sliderTheme: base.sliderTheme.copyWith(
    trackHeight: 8,
    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 14),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 28),
  ),
);

/// Altezza delle righe di un elenco: più alte col dito. Quando cambia, la
/// posizione resta sulle stesse righe.
mixin TouchRows<T extends StatefulWidget> on State<T> {
  double get mouseRow;
  double get touchRow;
  ScrollController get rows;

  double? _row;
  double get row => _row ?? mouseRow;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final before = _row;
    final now = _row = TouchScope.of(context) ? touchRow : mouseRow;
    if (before == null || before == now) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && rows.hasClients) {
        final p = rows.position;
        p.jumpTo((p.pixels / before * now).clamp(0, p.maxScrollExtent));
      }
    });
  }
}
