// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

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
    applicationLegalese:
        'Copyright (C) 2026 Palinsestra contributors\n'
        'Software libero: puoi ridistribuirlo e/o modificarlo secondo i termini '
        'della GNU General Public License, versione 3 o successiva. '
        'Distribuito SENZA ALCUNA GARANZIA.',
    children: [
      // Selectable text (to copy the address) without turning every paragraph
      // into a text field for screen readers.
      const SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 16),
            Text('Codice sorgente: $sourceCodeUrl'),
            SizedBox(height: 8),
            Text(nativeSourcesNote),
            SizedBox(height: 8),
            Text(
              'Il pulsante delle licenze elenca tutti i componenti di terze '
              'parti con i rispettivi testi.',
            ),
          ],
        ),
      ),
    ],
  );
}
