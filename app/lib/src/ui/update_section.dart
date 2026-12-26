// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../updater.dart';

const _building =
    'Preparo la versione nuova: può volerci qualche minuto. Intanto puoi '
    'continuare a guardare.';
const _ready =
    'La versione nuova è pronta. Si installa appena chiudi Palinsestra.';

String _count(int n) => n == 1 ? 'una modifica' : '$n modifiche';

/// Avviso di una versione nuova, sopra l'elenco dei canali.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key, required this.updater});

  final AppUpdater updater;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final text = switch (updater.stage) {
        UpdateStage.available =>
          'C\'è una versione nuova di Palinsestra '
              '(${_count(updater.changes.length)}).',
        UpdateStage.building => _building,
        UpdateStage.ready => _ready,
        UpdateStage.failed => 'Aggiornamento: ${updater.problem}',
        _ => null,
      };
      if (text == null || updater.dismissed) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return Material(
        key: const Key('update-notice'),
        color: colors.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.onSecondaryContainer),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: updater.dismiss,
                    child: Text(switch (updater.stage) {
                      UpdateStage.building || UpdateStage.failed => 'Nascondi',
                      _ => 'Più tardi',
                    }),
                  ),
                  if (updater.stage == UpdateStage.available)
                    TextButton(
                      key: const Key('update-install'),
                      onPressed: updater.install,
                      child: const Text('Aggiorna'),
                    ),
                  if (updater.stage == UpdateStage.ready)
                    TextButton(
                      key: const Key('update-restart'),
                      onPressed: updater.restart,
                      child: const Text('Riavvia adesso'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Aggiornamenti in una finestra loro (dai menù).
Future<void> showUpdateDialog(BuildContext context, AppUpdater? updater) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Palinsestra'),
        scrollable: true,
        content: SizedBox(width: 480, child: UpdateSection(updater: updater)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );

/// Aggiornamenti dell'app, dentro le Impostazioni.
class UpdateSection extends StatelessWidget {
  const UpdateSection({super.key, required this.updater});

  /// `null` se la copia non viene dallo script d'installazione.
  final AppUpdater? updater;

  static String _date(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}, '
        '${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final heading = Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        'Aggiornamenti',
        style: Theme.of(context).textTheme.titleSmall,
      ),
    );
    final u = updater;
    if (u == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading,
          const Text(
            'Questa copia non sa da dove viene, quindi non si aggiorna da '
            'sola. Installala una volta con il comando della guida: dopo ci '
            'pensa lei.',
          ),
        ],
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([u, u.settings]),
      builder: (context, _) {
        final busy =
            u.stage == UpdateStage.checking || u.stage == UpdateStage.building;
        final status = switch (u.stage) {
          UpdateStage.unknown => u.justUpdated ? 'Appena aggiornata.' : null,
          UpdateStage.checking => 'Controllo…',
          UpdateStage.current => 'Hai già l\'ultima versione.',
          UpdateStage.available =>
            'C\'è una versione nuova, con ${_count(u.changes.length)}:',
          UpdateStage.building => _building,
          UpdateStage.ready => _ready,
          UpdateStage.failed => u.problem,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading,
            if (u.origin.date case final d?) Text('Versione del ${_date(d)}'),
            SwitchListTile(
              key: const Key('settings-check-updates'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Controlla da sola se c\'è una versione nuova'),
              subtitle: const Text('All\'apertura e ogni 6 ore, su GitHub'),
              value: u.settings.checkUpdates,
              onChanged: (on) => u.settings.checkUpdates = on,
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(liveRegion: true, child: Text(status)),
              ),
            if (u.stage == UpdateStage.available) ...[
              for (final c in u.changes.take(5)) Text('• $c'),
              if (u.changes.length > 5)
                Text('… e altre ${u.changes.length - 5}'),
              const SizedBox(height: 8),
            ],
            if (u.stage == UpdateStage.failed) ...[
              const Text('Se continua a non riuscire, dal terminale:'),
              SelectableText(u.command),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (u.stage == UpdateStage.available ||
                    (u.stage == UpdateStage.failed && u.changes.isNotEmpty))
                  FilledButton.icon(
                    key: const Key('settings-update'),
                    onPressed: u.install,
                    icon: const Icon(Icons.system_update_alt),
                    label: Text(
                      u.stage == UpdateStage.failed ? 'Riprova' : 'Aggiorna',
                    ),
                  ),
                if (u.stage == UpdateStage.ready)
                  FilledButton.icon(
                    key: const Key('settings-update-restart'),
                    onPressed: u.restart,
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Riavvia adesso'),
                  )
                else
                  OutlinedButton.icon(
                    key: const Key('settings-update-check'),
                    onPressed: busy ? null : u.check,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Controlla adesso'),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
