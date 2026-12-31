// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../license_data.dart' show appVersion, sourceCodeUrl;
import '../updater.dart';

const _building =
    'Preparo la versione nuova: può volerci qualche minuto. Intanto puoi '
    'continuare a guardare.';
const _ready =
    'La versione nuova è pronta. Si installa appena chiudi Palinsestra.';

String _count(int n) => n == 1 ? 'una modifica' : '$n modifiche';

String _date(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}, '
      '${two(l.hour)}:${two(l.minute)}';
}

/// I passi dello script, nell'ordine: scarica, strumenti, compila.
(int, String) _step(String? step) => switch (step) {
  'build' => (3, 'Compilo la versione nuova: è la parte più lunga'),
  'tools' => (2, 'Preparo gli strumenti'),
  _ => (1, 'Scarico le novità'),
};

/// Pulsante degli aggiornamenti nella barra: sempre visibile, con un pallino
/// quando c'è qualcosa da fare e una rotella mentre lavora.
class UpdateButton extends StatelessWidget {
  const UpdateButton({super.key, required this.updater});

  /// `null` se la copia non viene dallo script d'installazione.
  final AppUpdater? updater;

  @override
  Widget build(BuildContext context) {
    final u = updater;
    if (u == null) {
      return IconButton(
        key: const Key('update-button'),
        tooltip: 'Aggiornamenti',
        onPressed: () => showUpdateDialog(context, null),
        icon: const Icon(Icons.system_update_alt),
      );
    }
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => IconButton(
        key: const Key('update-button'),
        tooltip: switch (u.stage) {
          UpdateStage.available => 'C\'è una versione nuova di Palinsestra',
          UpdateStage.building => 'Preparo la versione nuova…',
          UpdateStage.ready => 'Versione nuova pronta: riavvia per usarla',
          UpdateStage.failed => 'Aggiornamento non riuscito',
          _ => 'Aggiornamenti',
        },
        onPressed: () => openUpdates(context, u),
        icon: u.stage == UpdateStage.building
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Badge(
                isLabelVisible: u.wantsAttention,
                child: const Icon(Icons.system_update_alt),
              ),
      ),
    );
  }
}

/// Apre la finestra degli aggiornamenti; se non c'è niente in corso,
/// intanto controlla.
void openUpdates(BuildContext context, AppUpdater? updater) {
  if (updater != null &&
      const {
        UpdateStage.unknown,
        UpdateStage.current,
        UpdateStage.failed,
      }.contains(updater.stage)) {
    updater.check();
  }
  showUpdateDialog(context, updater);
}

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
        UpdateStage.failed => 'Aggiornamento non riuscito: ${updater.problem}',
        _ =>
          updater.justUpdated
              ? '✓ Palinsestra è aggiornata: stai usando la versione nuova.'
              : null,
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
              if (updater.stage == UpdateStage.building)
                const Padding(
                  padding: EdgeInsets.only(top: 6, right: 8),
                  child: LinearProgressIndicator(),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: updater.dismiss,
                    child: Text(switch (updater.stage) {
                      UpdateStage.building || UpdateStage.failed => 'Nascondi',
                      UpdateStage.available || UpdateStage.ready => 'Più tardi',
                      _ => 'Ok',
                    }),
                  ),
                  if (updater.stage == UpdateStage.failed)
                    TextButton(
                      key: const Key('update-details'),
                      onPressed: () => showUpdateDialog(context, updater),
                      child: const Text('Che cosa fare'),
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
        title: const Text('Aggiornamenti'),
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

  @override
  Widget build(BuildContext context) {
    final u = updater;
    if (u == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Questa copia non sa da dove viene, quindi non può controllare '
            'né aggiornarsi da sola. Installala una volta con il comando '
            'della guida: da lì in poi avvisa lei e si aggiorna con un clic.',
          ),
          const SizedBox(height: 8),
          const SelectableText(
            '$sourceCodeUrl/blob/main/docs/guide/installare-app.md',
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
          UpdateStage.unknown =>
            u.justUpdated ? '✓ Appena aggiornata: è la versione nuova.' : null,
          UpdateStage.checking => 'Controllo se c\'è una versione nuova…',
          UpdateStage.current => '✓ Hai già l\'ultima versione.',
          UpdateStage.available =>
            'C\'è una versione nuova'
                '${u.latest == null ? '' : ', del ${_date(u.latest!)}'}, '
                'con ${_count(u.changes.length)}:',
          UpdateStage.building => _building,
          UpdateStage.ready => '✓ $_ready',
          UpdateStage.failed => 'Non è riuscito: ${u.problem}',
        };
        final (number, doing) = _step(u.step);
        final minutes = u.buildingSince == null
            ? 0
            : DateTime.now().difference(u.buildingSince!).inMinutes;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Versione installata: '
              '${u.origin.date == null ? '' : 'del ${_date(u.origin.date!)} '}'
              '(${u.origin.commit.substring(0, 7)})',
              key: const Key('update-installed'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (u.checkedAt case final t?)
              Text(
                'Ultimo controllo: ${_date(t)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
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
            if (u.stage == UpdateStage.building) ...[
              const LinearProgressIndicator(key: Key('update-progress')),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Passo $number di 3: $doing'
                  '${minutes > 0 ? ' · al lavoro da $minutes min' : ''}',
                ),
              ),
            ],
            if (u.stage == UpdateStage.available) ...[
              for (final c in u.changes.take(5)) Text('• $c'),
              if (u.changes.length > 5)
                Text('… e altre ${u.changes.length - 5}'),
              const SizedBox(height: 8),
            ],
            if (u.stage == UpdateStage.failed) ...[
              const Text(
                'La versione che stai usando è rimasta com\'era. Puoi '
                'riprovare; se continua a non riuscire, dal terminale:',
              ),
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

/// Su telefoni, tablet e TV: l'app non si aggiorna da sola, e lo dice.
class MobileUpdateInfo extends StatelessWidget {
  const MobileUpdateInfo({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Versione installata: $appVersion',
        key: const Key('update-installed'),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      const Text(
        'Qui Palinsestra non si aggiorna da sola e non può controllare se '
        'c\'è una versione nuova. Per aggiornarla installa il file nuovo '
        'sopra questa: dall\'app del computer o dal server, con «Installa su '
        'una TV o un telefono». Liste, preferiti e impostazioni restano.',
      ),
    ],
  );
}
