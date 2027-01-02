// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import 'page_scaffold.dart';
import 'theme.dart';

/// Shown in place of the app when it cannot start (full disk, folder that
/// cannot be written, archives of a newer version): without it the window would
/// stay empty, or never open.
class StartProblem extends StatelessWidget {
  const StartProblem({
    super.key,
    required this.error,
    this.folder,
    this.onRetry,
    this.onClose,
  });

  final Object error;

  /// Where the data are, if it got that far.
  final String? folder;

  /// `null` = not here (phones and TVs start the app again themselves).
  final VoidCallback? onRetry;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Palinsestra',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.dark,
    darkTheme: palinsestraTheme(Brightness.dark),
    home: Builder(
      builder: (context) {
        final text = Theme.of(context).textTheme;
        return PageScaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    const Icon(Icons.error_outline, size: 40),
                    Text(
                      tr(
                        'Palinsestra cannot start',
                        'Palinsestra non riesce ad avviarsi',
                      ),
                      style: text.headlineSmall,
                    ),
                    Text(
                      tr(
                        'Nothing has been deleted. Check that the disk is not '
                            'full and that the data folder can be written. If '
                            'the message below speaks of a newer version, '
                            'open that one.',
                        'Non è stato cancellato niente. Controlla che il disco '
                            'non sia pieno e che nella cartella dei dati si '
                            'possa scrivere. Se il messaggio qui sotto parla '
                            'di una versione più nuova, apri quella.',
                      ),
                    ),
                    if (folder case final f?)
                      SelectableText(
                        tr('Data folder: $f', 'Cartella dei dati: $f'),
                        style: text.bodySmall,
                      ),
                    SelectableText(
                      switch (error) {
                        final StateError e => e.message,
                        final e => '$e',
                      }.split('\n').take(4).join('\n'),
                      style: text.bodySmall,
                    ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        if (onRetry case final retry?)
                          FilledButton(
                            autofocus: true,
                            onPressed: retry,
                            child: Text(tr('Try again', 'Riprova')),
                          ),
                        if (onClose case final close?)
                          TextButton(
                            onPressed: close,
                            child: Text(tr('Close', 'Chiudi')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
