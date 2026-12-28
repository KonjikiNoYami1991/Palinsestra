// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../device_class.dart';
import '../key_bindings.dart';
import '../settings.dart';

/// Interfaccia da divano, per chi ha in mano solo un telecomando.
///
/// Quando è attiva: scritte della stessa grandezza su ogni TV e box,
/// frecce che non restano mai incastrate, pressione lunga di OK come
/// scorciatoia. Il tasto ☰ apre le opzioni della voce evidenziata sempre,
/// anche con una tastiera.
class TvScope extends StatefulWidget {
  const TvScope({super.key, required this.mode, required this.child});

  final TvUi mode;
  final Widget child;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Tv>()?.active ?? false;

  /// Quanto si tiene premuto OK per la scorciatoia.
  static const hold = Duration(milliseconds: 500);

  /// Larghezza di riferimento: quella di una TV Full HD o 4K con Android TV.
  static const width = 960.0;

  /// Margine dai bordi, che alcune TV tagliano (circa il 3%).
  static const margin = EdgeInsets.symmetric(horizontal: 28, vertical: 16);

  @override
  State<TvScope> createState() => _TvScopeState();
}

class _TvScopeState extends State<TvScope> {
  /// Il contenuto si sposta, non si ricrea, quando cambia la modalità.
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

  // OK tenuto premuto. Un orologio, e non le ripetizioni del tasto: certi
  // telecomandi non ne mandano.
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
      return KeyEventResult.handled; // anche le ripetizioni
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
      // Una finestra appena aperta: OK mostra da dove si comincia.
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

  /// Che cosa fa la voce evidenziata. Con [options] si risale fino alla
  /// prima che ha delle opzioni (da un pulsante alla sua riga).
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
    // Molti box dicono di avere uno schermo da scrivania, con scritte
    // minuscole viste dal divano: si riporta tutto alla misura di una TV.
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
          // I cursori usano solo ←/→ e lasciano passare su e giù.
          navigationMode: NavigationMode.directional,
        ),
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: size,
            child: Actions(
              actions: {DirectionalFocusIntent: _MoveOrScroll()},
              child: Shortcuts(
                // Su e giù escono anche dai campi di testo.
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

/// Zona che risponde al telecomando senza essere un pulsante (il video,
/// l'elenco dei canali, la griglia della guida): [onKey] per le frecce, [onTap]
/// per OK, [onLongPress] per OK tenuto premuto o ☰.
class RemoteTarget extends StatelessWidget {
  const RemoteTarget({
    super.key,
    this.focusNode,
    this.autofocus = false,
    this.onKey,
    required this.onTap,
    this.onLongPress,
    required this.child,
  });

  final FocusNode? focusNode;
  final bool autofocus;

  /// Tasto premuto o ripetuto; vero = usato.
  final bool Function(LogicalKeyboardKey key)? onKey;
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
      // Grande quanto lo schermo: le frecce non devono finirci.
      skipTraversal: true,
      onKeyEvent: (node, e) =>
          e is! KeyUpEvent &&
              node.hasPrimaryFocus &&
              (onKey?.call(e.logicalKey) ?? false)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      child: child,
    ),
  );
}

/// Sposta l'evidenziazione o, se in quella direzione non c'è niente, scorre
/// la pagina: altrimenti un testo lungo non si leggerebbe tutto.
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

/// Prima riga da disegnare perché quella scelta stia nel mezzo, quando si
/// può: gli elenchi della TV disegnano solo le righe che si vedono.
int firstRow({required int selected, required int count, required int rows}) =>
    (selected - rows ~/ 2).clamp(0, math.max(0, count - rows));

/// Ora corrente, in alto sopra il video e nella guida.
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
