// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../window.dart';

/// Dice in basso perché la finestra non resta in primo piano, e come fare.
void showOnTopHelp(BuildContext context) => ScaffoldMessenger.maybeOf(context)
  ?..hideCurrentSnackBar()
  ..showSnackBar(
    const SnackBar(content: Text(onTopHelp), duration: Duration(seconds: 10)),
  );
