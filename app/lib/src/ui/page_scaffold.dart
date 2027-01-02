// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

/// Scaffold of a full page. Phones draw it under the navigation bar and the
/// notch too, where nothing can be tapped: [body] stays clear of them (the top
/// is the app bar's).
class PageScaffold extends Scaffold {
  PageScaffold({
    super.key,
    super.appBar,
    super.backgroundColor,
    super.floatingActionButton,
    required Widget body,
  }) : super(
         body: SafeArea(top: appBar == null, child: body),
       );
}
