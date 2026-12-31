// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../licenses.dart';

/// "About" window: Palinsestra's license, where to find the sources and the
/// button with all the licenses (Dart packages and native components).
void showPalinsestraAbout(BuildContext context) {
  registerNativeLicenses();
  showAboutDialog(
    context: context,
    applicationName: 'Palinsestra',
    applicationVersion: appVersion,
    applicationIcon: const Icon(Icons.live_tv, size: 40),
    applicationLegalese: tr(
      'Copyright (C) 2026 Palinsestra contributors\nFree software: you '
          'can redistribute it and/or modify it under the terms of the GNU '
          'General Public License, version 3 or later. Distributed WITHOUT '
          'ANY WARRANTY.',
      'Copyright (C) 2026 Palinsestra contributors\n'
          'Software libero: puoi ridistribuirlo e/o modificarlo secondo i termini '
          'della GNU General Public License, versione 3 o successiva. '
          'Distribuito SENZA ALCUNA GARANZIA.',
    ),
    children: [
      // Selectable text (to copy the address) without turning every paragraph
      // into a text field for screen readers.
      SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Text(
              tr(
                'Source code: $sourceCodeUrl',
                'Codice sorgente: $sourceCodeUrl',
              ),
            ),
            const SizedBox(height: 8),
            const Text(nativeSourcesNote),
            const SizedBox(height: 8),
            Text(
              tr(
                'The licences button lists all the third-party components with '
                    'their texts.',
                'Il pulsante delle licenze elenca tutti i componenti di terze '
                    'parti con i rispettivi testi.',
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
