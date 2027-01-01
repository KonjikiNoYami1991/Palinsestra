// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../device_class.dart';
import '../key_bindings.dart';
import '../settings.dart';

/// Couch interface, for those with only a remote control in hand.
///
/// When it is active: text of the same size on every TV and box, arrows that
/// never get stuck, long press of OK as a shortcut. The ☰ key always opens the
/// options of the highlighted entry, with a keyboard too.
class TvScope extends StatefulWidget {
  const TvScope({super.key, required this.mode, required this.child});

  final TvUi mode;
  final Widget child;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Tv>()?.active ?? false;

  /// How long OK is held for the shortcut.
  static const hold = Duration(milliseconds: 500);

  /// Reference width: that of a Full HD or 4K TV with Android TV.
  static const width = 960.0;

  /// Margin from the edges, which some TVs crop (about 3%).
  static const margin = EdgeInsets.symmetric(horizontal: 28, vertical: 16);

  @override
  State<TvScope> createState() => _TvScopeState();
}

class _TvScopeState extends State<TvScope> {
  /// The content moves, it is not recreated, when the mode changes.
  final _content = GlobalKey();

  bool get _active => switch (widget.mode) {
    TvUi.always => true,
    TvUi.never => false,
    TvUi.auto => isTvDevice,
  };

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _timer?.cancel();
    super.dispose();
  }

  // OK held down. A clock, and not the key's repeats: some remote controls do
  // not send any.
  LogicalKeyboardKey? _held;
  VoidCallback? _short;
  Timer? _timer;

  KeyEventResult _onKey(KeyEvent e) {
    final k = e.logicalKey;
    if (k == _held && e is! KeyDownEvent) {
      if (e is KeyUpEvent) {
        _held = null;
        if (_timer?.isActive ?? false) {
          _timer!.cancel();
          _short?.call();
        }
      }
      return KeyEventResult.handled; // repeats too
    }
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    _timer?.cancel();
    _held = null;
    final focus = FocusManager.instance.primaryFocus;
    if (optionKeys.contains(k)) {
      final options = _target(focus?.context, options: true)?.onLongPress;
      if (options == null) return KeyEventResult.ignored;
      options();
      return KeyEventResult.handled;
    }
    if (!_active || !okKeys.contains(k)) return KeyEventResult.ignored;
    if (focus is FocusScopeNode) {
      // A window just opened: OK shows where to start.
      focus.nextFocus();
      return KeyEventResult.handled;
    }
    final target = _target(focus?.context);
    final long = target?.onLongPress;
    if (long == null) return KeyEventResult.ignored;
    _held = k;
    _short = target!.onTap;
    _timer = Timer(TvScope.hold, long);
    return KeyEventResult.handled;
  }

  /// What the highlighted entry does. With [options] it goes up to the first
  /// one that has options (from a button to its row).
  static ({VoidCallback? onTap, VoidCallback? onLongPress})? _target(
    BuildContext? context, {
    bool options = false,
  }) {
    ({VoidCallback? onTap, VoidCallback? onLongPress})? found;
    context?.visitAncestorElements((element) {
      final here = switch (element.widget) {
        final RemoteTarget w => (onTap: w.onTap, onLongPress: w.onLongPress),
        final InkResponse w => (onTap: w.onTap, onLongPress: w.onLongPress),
        _ => null,
      };
      if (here != null && (!options || here.onLongPress != null)) {
        found = here;
        return false;
      }
      return element.widget is! FocusScope;
    });
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _content, child: widget.child);
    if (!_active) return _Tv(active: false, child: content);
    final media = MediaQuery.of(context);
    final wide = media.size.width / TvScope.width;
    // Many boxes say they have a desktop screen, with tiny text when seen from
    // the couch: everything is brought back to TV size.
    final k = wide > 1.1 ? wide : 1.0;
    final size = media.size / k;
    return _Tv(
      active: true,
      child: MediaQuery(
        data: media.copyWith(
          size: size,
          devicePixelRatio: media.devicePixelRatio * k,
          padding: EdgeInsets.only(
            left: math.max(media.padding.left / k, TvScope.margin.left),
            top: math.max(media.padding.top / k, TvScope.margin.top),
            right: math.max(media.padding.right / k, TvScope.margin.right),
            bottom: math.max(media.padding.bottom / k, TvScope.margin.bottom),
          ),
          viewInsets: media.viewInsets / k,
          viewPadding: media.viewPadding / k,
          // Sliders use only ←/→ and let up and down through.
          navigationMode: NavigationMode.directional,
        ),
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: size,
            child: Actions(
              actions: {DirectionalFocusIntent: _MoveOrScroll()},
              child: Shortcuts(
                // Up and down also leave text fields.
                shortcuts: const {
                  SingleActivator(
                    LogicalKeyboardKey.arrowUp,
                  ): DirectionalFocusIntent(
                    TraversalDirection.up,
                    ignoreTextFields: false,
                  ),
                  SingleActivator(
                    LogicalKeyboardKey.arrowDown,
                  ): DirectionalFocusIntent(
                    TraversalDirection.down,
                    ignoreTextFields: false,
                  ),
                },
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tv extends InheritedWidget {
  const _Tv({required this.active, required super.child});

  final bool active;

  @override
  bool updateShouldNotify(_Tv old) => old.active != active;
}

/// Area that answers the remote control without being a button (the video, the
/// channel list, the guide grid): [onKey] for the arrows, [onTap] for OK,
/// [onLongPress] for OK held down or ☰.
class RemoteTarget extends StatelessWidget {
  const RemoteTarget({
    super.key,
    this.focusNode,
    this.autofocus = false,
    this.onKey,
    this.onKeyRepeat,
    required this.onTap,
    this.onLongPress,
    required this.child,
  });

  final FocusNode? focusNode;
  final bool autofocus;

  /// Key pressed or repeated; true = used.
  final bool Function(LogicalKeyboardKey key)? onKey;

  /// Key held down, if it must do something other than [onKey].
  final bool Function(LogicalKeyboardKey key)? onKeyRepeat;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => onTap()),
    },
    child: Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      // As large as the screen: the arrows must not end up there.
      skipTraversal: true,
      onKeyEvent: (node, e) =>
          e is! KeyUpEvent &&
              node.hasPrimaryFocus &&
              ((e is KeyRepeatEvent ? onKeyRepeat ?? onKey : onKey)?.call(
                    e.logicalKey,
                  ) ??
                  false)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      child: child,
    ),
  );
}

/// Moves the highlight or, if there is nothing in that direction, scrolls the
/// page: otherwise a long text could not be read in full.
class _MoveOrScroll extends DirectionalFocusAction {
  @override
  void invoke(DirectionalFocusIntent intent) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.focusInDirection(intent.direction)) return;
    final step = switch (intent.direction) {
      TraversalDirection.up => -120.0,
      TraversalDirection.down => 120.0,
      _ => 0.0,
    };
    if (step == 0) return;
    final scope = focus.nearestScope?.context as Element?;
    if (_scrollable(scope) case final s?) {
      final p = s.position;
      p.jumpTo((p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent));
    }
  }

  static ScrollableState? _scrollable(Element? root) {
    ScrollableState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement) {
        if (e.state case final ScrollableState s
            when s.position.hasContentDimensions &&
                s.position.axis == Axis.vertical &&
                s.position.maxScrollExtent > 0) {
          found = s;
          return;
        }
      }
      e.visitChildren(visit);
    }

    root?.visitChildren(visit);
    return found;
  }
}

/// First row to draw so that the chosen one is in the middle, when possible: TV
/// lists only draw the visible rows.
int firstRow({required int selected, required int count, required int rows}) =>
    (selected - rows ~/ 2).clamp(0, math.max(0, count - rows));

/// Current time, at the top over the video and in the guide.
class TvClock extends StatefulWidget {
  const TvClock({super.key, this.now = DateTime.now});

  final DateTime Function() now;

  @override
  State<TvClock> createState() => _TvClockState();
}

class _TvClockState extends State<TvClock> {
  late final _tick = Timer.periodic(
    const Duration(seconds: 10),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.now().toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return Text(
      '${two(t.hour)}:${two(t.minute)}',
      style: Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}
