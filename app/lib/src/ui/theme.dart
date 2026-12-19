// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

/// Colore di partenza della tavolozza (verde petrolio).
const _seed = Color(0xFF2E7D6B);

/// Tema dell'app, chiaro o scuro. Pensato per WCAG 2.2 AA: i colori del
/// testo vengono dalla tavolozza Material 3 (contrasti ≥ 4,5:1 sugli sfondi
/// previsti), i bersagli sono di almeno 48×48 dp anche su desktop e il focus
/// da tastiera o telecomando è sempre ben visibile.
ThemeData palinsestraTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  // Bordo dei pulsanti col focus da tastiera o telecomando (oltre all'anello
  // comune di FocusRing, che copre anche elenchi e celle).
  final focusSide = WidgetStateBorderSide.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: scheme.primary, width: 2)
        : null,
  );
  final focused = ButtonStyle(side: focusSide);
  return ThemeData(
    colorScheme: scheme,
    // Su desktop Flutter compatta i controlli (bersagli sotto i 48 dp).
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    // Velatura di focus più marcata di quella standard (10%).
    focusColor: scheme.primary.withValues(alpha: 0.22),
    iconButtonTheme: IconButtonThemeData(style: focused),
    textButtonTheme: TextButtonThemeData(style: focused),
    // Animazioni di pagina spente se il sistema chiede di ridurre il
    // movimento.
    pageTransitionsTheme: const _ReducedMotionTransitions(),
  );
}

/// Transizioni di pagina standard, tranne quando il sistema chiede di ridurre
/// il movimento: allora la pagina compare e basta.
class _ReducedMotionTransitions extends PageTransitionsTheme {
  const _ReducedMotionTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => MediaQuery.disableAnimationsOf(context)
      ? child
      : super.buildTransitions(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        );
}
