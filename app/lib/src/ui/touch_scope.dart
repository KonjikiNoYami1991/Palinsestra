// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../folders.dart';
import '../settings.dart';

/// Sizes and layout suited to fingers on computers with a touch screen: larger
/// and more widely spaced controls, on-screen keypad, buttons for what can
/// otherwise only be done from the keyboard.
///
/// With [TouchUi.auto] it follows the last kind of input. The change happens
/// when the finger is lifted: if the controls moved during the touch, the one
/// next to it would be pressed.
class TouchScope extends StatefulWidget {
  const TouchScope({super.key, required this.mode, required this.child});

  final TouchUi mode;
  final Widget child;

  /// `true` = the interface must suit fingers.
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

  /// Mouse movement that counts: not a bump on the desk.
  static const _slop = 24.0;

  /// After a touch some systems also send a fake mouse movement.
  static const _echo = Duration(milliseconds: 700);

  bool get _active => switch (widget.mode) {
    TouchUi.always => true,
    TouchUi.never => false,
    // Phones and tablets already have their own interface.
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
      // Always a Theme: removing it would recreate the page from scratch.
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

/// [base] with larger controls: 56 dp instead of 48.
ThemeData touchTheme(ThemeData base) => base.copyWith(
  visualDensity: const VisualDensity(horizontal: 2, vertical: 2),
  // Icon-only buttons do not follow the density.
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

/// Height of the rows of a list: taller for fingers. When it changes, the
/// position stays on the same rows.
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
