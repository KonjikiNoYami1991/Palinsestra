// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../window.dart';

/// Says at the bottom why the window does not stay on top, and what to do.
void showOnTopHelp(BuildContext context) => ScaffoldMessenger.maybeOf(context)
  ?..hideCurrentSnackBar()
  ..showSnackBar(
    const SnackBar(content: Text(onTopHelp), duration: Duration(seconds: 10)),
  );
