// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

/// Back, Esc or a click outside a window do not throw away what was typed
/// without asking: only if something really [changed], though.
class AskBeforeLeaving extends StatelessWidget {
  const AskBeforeLeaving({
    super.key,
    required this.changed,
    required this.child,
  });

  final bool Function() changed;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (changed()) {
        final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              tr('Throw away the changes?', 'Buttare via le modifiche?'),
            ),
            content: Text(
              tr(
                'What you have written here has not been saved.',
                'Quello che hai scritto qui non è stato salvato.',
              ),
            ),
            actions: [
              TextButton(
                key: const Key('leave-anyway'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Throw away', 'Butta via')),
              ),
              FilledButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Go on writing', 'Continua a scrivere')),
              ),
            ],
          ),
        );
        if (leave != true || !context.mounted) return;
      }
      Navigator.pop(context);
    },
    child: child,
  );
}
