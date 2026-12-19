// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../licenses.dart';

/// Finestra "Informazioni": licenza di Palinsestra, dove trovare i sorgenti e
/// il pulsante con tutte le licenze (pacchetti Dart e componenti nativi).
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
      // Testo selezionabile (per copiare l'indirizzo) senza trasformare ogni
      // paragrafo in un campo di testo per i lettori di schermo.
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
