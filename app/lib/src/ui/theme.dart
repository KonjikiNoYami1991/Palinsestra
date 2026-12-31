// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

/// Seed colour of the palette (teal).
const _seed = Color(0xFF2E7D6B);

/// App theme, light or dark. Designed for WCAG 2.2 AA: text colours come from
/// the Material 3 palette (contrast ≥ 4.5:1 on the intended backgrounds),
/// targets are at least 48×48 dp on desktop too, and the focus from keyboard or
/// remote control is always clearly visible.
ThemeData palinsestraTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  // Border of the buttons focused from keyboard or remote control (besides the
  // common FocusRing, which also covers lists and cells).
  final focusSide = WidgetStateBorderSide.resolveWith(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: scheme.primary, width: 2)
        : null,
  );
  final focused = ButtonStyle(side: focusSide);
  return ThemeData(
    colorScheme: scheme,
    // On desktop Flutter compacts the controls (targets below 48 dp).
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    // Focus tint stronger than the standard one (10%).
    focusColor: scheme.primary.withValues(alpha: 0.22),
    iconButtonTheme: IconButtonThemeData(style: focused),
    textButtonTheme: TextButtonThemeData(style: focused),
    // Page animations off if the system asks to reduce motion.
    pageTransitionsTheme: const _ReducedMotionTransitions(),
  );
}

/// Standard page transitions, except when the system asks to reduce motion:
/// then the page simply appears.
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
