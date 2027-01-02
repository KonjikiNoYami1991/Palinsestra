// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

/// In place of a page that could not be read: what happened, and a new try.
class LoadFailed extends StatelessWidget {
  const LoadFailed(this.error, this.onRetry, {super.key});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            tr('Reading failed: $error', 'Lettura non riuscita: $error'),
            textAlign: TextAlign.center,
          ),
          FilledButton.tonal(
            autofocus: true,
            onPressed: onRetry,
            child: Text(tr('Try again', 'Riprova')),
          ),
        ],
      ),
    ),
  );
}
