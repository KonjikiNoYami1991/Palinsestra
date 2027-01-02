// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart' show WltvAddon;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../license_data.dart' show appVersion, sourceCodeUrl;
import '../updater.dart';
import 'addon_section.dart';

String get _building => tr(
  'Preparing the new version: it may take a few minutes. Meanwhile '
      'you can keep watching.',
  'Preparo la versione nuova: può volerci qualche minuto. Intanto puoi '
      'continuare a guardare.',
);
String get _ready => tr(
  'The new version is ready. It installs as soon as you close Palinsestra.',
  'La versione nuova è pronta. Si installa appena chiudi Palinsestra.',
);

String _count(int n) => n == 1
    ? tr('one change', 'una modifica')
    : tr('$n changes', '$n modifiche');

String _date(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}, '
      '${two(l.hour)}:${two(l.minute)}';
}

/// The script's steps, in order: download, tools, compile.
(int, String) _step(String? step) => switch (step) {
  'build' => (
    3,
    tr(
      'Building the new version: this is the longest part',
      'Compilo la versione nuova: è la parte più lunga',
    ),
  ),
  'tools' => (2, tr('Preparing the tools', 'Preparo gli strumenti')),
  _ => (1, tr('Downloading what is new', 'Scarico le novità')),
};

/// Updates button in the toolbar: always visible, with a dot when there is
/// something to do and a wheel while it works.
class UpdateButton extends StatelessWidget {
  const UpdateButton({super.key, required this.updater, this.addon});

  /// `null` if the copy does not come from the install script.
  final AppUpdater? updater;
  final WltvAddon? addon;

  @override
  Widget build(BuildContext context) {
    final u = updater;
    if (u == null) {
      return IconButton(
        key: const Key('update-button'),
        tooltip: tr('Updates', 'Aggiornamenti'),
        onPressed: () => showUpdateDialog(context, null, addon: addon),
        icon: const Icon(Icons.system_update_alt),
      );
    }
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => IconButton(
        key: const Key('update-button'),
        tooltip: switch (u.stage) {
          UpdateStage.available => tr(
            'There is a new version of Palinsestra',
            'C\'è una versione nuova di Palinsestra',
          ),
          UpdateStage.building => tr(
            'Preparing the new version…',
            'Preparo la versione nuova…',
          ),
          UpdateStage.ready => tr(
            'New version ready: restart to use it',
            'Versione nuova pronta: riavvia per usarla',
          ),
          UpdateStage.failed => tr(
            'Update failed',
            'Aggiornamento non riuscito',
          ),
          _ => tr('Updates', 'Aggiornamenti'),
        },
        onPressed: () => openUpdates(context, u, addon: addon),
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

/// Opens the updates window; if nothing is under way, it checks in the
/// meantime.
void openUpdates(
  BuildContext context,
  AppUpdater? updater, {
  WltvAddon? addon,
}) {
  if (updater != null &&
      // Why it failed must still be there to be read.
      !updater.updateFailed &&
      const {
        UpdateStage.unknown,
        UpdateStage.current,
        UpdateStage.failed,
      }.contains(updater.stage)) {
    updater.check();
  }
  showUpdateDialog(context, updater, addon: addon);
}

/// Notice of a new version, above the channel list.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key, required this.updater});

  final AppUpdater updater;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final text = switch (updater.stage) {
        UpdateStage.available => tr(
          'There is a new version of Palinsestra (${_count(updater.changes.length)}).',
          'C\'è una versione nuova di Palinsestra '
              '(${_count(updater.changes.length)}).',
        ),
        UpdateStage.building => _building,
        UpdateStage.ready => _ready,
        UpdateStage.failed => tr(
          'Update failed: ${updater.problem}',
          'Aggiornamento non riuscito: ${updater.problem}',
        ),
        _ =>
          updater.justUpdated
              ? tr(
                  '✓ Palinsestra is up to date: you are using the new version.',
                  '✓ Palinsestra è aggiornata: stai usando la versione nuova.',
                )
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
                      UpdateStage.building ||
                      UpdateStage.failed => tr('Hide', 'Nascondi'),
                      UpdateStage.available ||
                      UpdateStage.ready => tr('Later', 'Più tardi'),
                      _ => 'Ok',
                    }),
                  ),
                  if (updater.stage == UpdateStage.failed)
                    TextButton(
                      key: const Key('update-details'),
                      onPressed: () => showUpdateDialog(context, updater),
                      child: Text(tr('What to do', 'Che cosa fare')),
                    ),
                  if (updater.stage == UpdateStage.available)
                    TextButton(
                      key: const Key('update-install'),
                      onPressed: updater.install,
                      child: Text(tr('Update', 'Aggiorna')),
                    ),
                  if (updater.stage == UpdateStage.ready)
                    TextButton(
                      key: const Key('update-restart'),
                      onPressed: updater.restart,
                      child: Text(tr('Restart now', 'Riavvia adesso')),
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

/// Updates in a window of their own (from the menus).
Future<void> showUpdateDialog(
  BuildContext context,
  AppUpdater? updater, {
  WltvAddon? addon,
}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(tr('Updates', 'Aggiornamenti')),
    scrollable: true,
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UpdateSection(updater: updater),
          if (addon != null) ...[
            const Divider(height: 32),
            Text(
              tr('WorldLiveTV add-on', 'Addon WorldLiveTV'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            AddonSection(addon: addon),
          ],
        ],
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Close', 'Chiudi')),
      ),
    ],
  ),
);

/// App updates, inside Settings.
class UpdateSection extends StatelessWidget {
  const UpdateSection({super.key, required this.updater});

  /// `null` if the copy does not come from the install script.
  final AppUpdater? updater;

  @override
  Widget build(BuildContext context) {
    final u = updater;
    if (u == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Installed version: $appVersion',
              'Versione installata: $appVersion',
            ),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'The ready-made packages, like this one, do not check for new '
                  'versions and do not update themselves. For a new one close '
                  'Palinsestra and run the installation command again, or '
                  'download the new file: playlists and settings stay. If you '
                  'want it to update itself, build it on your computer: it is '
                  'explained in the guide.',
              'I pacchetti già pronti, come questo, non controllano se ci sono '
                  'versioni nuove e non si aggiornano da soli. Per averne una '
                  'nuova chiudi Palinsestra e rilancia il comando di '
                  'installazione, o scarica il file nuovo: playlist e '
                  'impostazioni restano. Se vuoi che si aggiorni da sola, '
                  'compilala sul tuo computer: è spiegato nella guida.',
            ),
          ),
          const SizedBox(height: 8),
          SelectableText(
            '$sourceCodeUrl/blob/main/docs/guide/${tr('en/install-app.md', 'installare-app.md')}',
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
            u.justUpdated
                ? tr(
                    '✓ Just updated: this is the new version.',
                    '✓ Appena aggiornata: è la versione nuova.',
                  )
                : null,
          UpdateStage.checking => tr(
            'Checking for a new version…',
            'Controllo se c\'è una versione nuova…',
          ),
          UpdateStage.current => tr(
            '✓ You already have the latest version.',
            '✓ Hai già l\'ultima versione.',
          ),
          UpdateStage.available => tr(
            'There is a new version${u.latest == null ? '' : ', from ${_date(u.latest!)}'}, '
                'with ${_count(u.changes.length)}:',
            'C\'è una versione nuova'
                '${u.latest == null ? '' : ', del ${_date(u.latest!)}'}, '
                'con ${_count(u.changes.length)}:',
          ),
          UpdateStage.building => _building,
          UpdateStage.ready => '✓ $_ready',
          UpdateStage.failed => tr(
            'It failed: ${u.problem}',
            'Non è riuscito: ${u.problem}',
          ),
        };
        final (number, doing) = _step(u.step);
        final minutes = u.buildingSince == null
            ? 0
            : DateTime.now().difference(u.buildingSince!).inMinutes;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Installed version: ${u.origin.date == null ? '' : 'from ${_date(u.origin.date!)} '}(${u.origin.commit.substring(0, 7)})',
                'Versione installata: '
                    '${u.origin.date == null ? '' : 'del ${_date(u.origin.date!)} '}'
                    '(${u.origin.commit.substring(0, 7)})',
              ),
              key: const Key('update-installed'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (u.checkedAt case final t?)
              Text(
                tr('Last check: ${_date(t)}', 'Ultimo controllo: ${_date(t)}'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            SwitchListTile(
              key: const Key('settings-check-updates'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr(
                  'Check for a new version by itself',
                  'Controlla da sola se c\'è una versione nuova',
                ),
              ),
              subtitle: Text(
                tr(
                  'On start and every 6 hours, on GitHub',
                  'All\'apertura e ogni 6 ore, su GitHub',
                ),
              ),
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
                  tr(
                    'Step $number of 3: $doing${minutes > 0 ? ' · working for $minutes min' : ''}',
                    'Passo $number di 3: $doing'
                        '${minutes > 0 ? ' · al lavoro da $minutes min' : ''}',
                  ),
                ),
              ),
            ],
            if (u.stage == UpdateStage.available) ...[
              for (final c in u.changes.take(5)) Text('• $c'),
              if (u.changes.length > 5)
                Text(
                  tr(
                    '… and ${u.changes.length - 5} more',
                    '… e altre ${u.changes.length - 5}',
                  ),
                ),
              const SizedBox(height: 8),
            ],
            // That command is in the same folder.
            if (u.stage == UpdateStage.failed && u.hasSource) ...[
              Text(
                tr(
                  'The version you are using has stayed as it was. You can try again; '
                      'if it keeps failing, from the terminal:',
                  'La versione che stai usando è rimasta com\'era. Puoi '
                      'riprovare; se continua a non riuscire, dal terminale:',
                ),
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
                      u.stage == UpdateStage.failed
                          ? tr('Try again', 'Riprova')
                          : tr('Update', 'Aggiorna'),
                    ),
                  ),
                if (u.stage == UpdateStage.ready)
                  FilledButton.icon(
                    key: const Key('settings-update-restart'),
                    onPressed: u.restart,
                    icon: const Icon(Icons.restart_alt),
                    label: Text(tr('Restart now', 'Riavvia adesso')),
                  )
                else
                  OutlinedButton.icon(
                    key: const Key('settings-update-check'),
                    onPressed: busy ? null : u.check,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('Check now', 'Controlla adesso')),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// On phones, tablets and TVs: the app does not update itself, and says so.
class MobileUpdateInfo extends StatelessWidget {
  const MobileUpdateInfo({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr(
          'Installed version: $appVersion',
          'Versione installata: $appVersion',
        ),
        key: const Key('update-installed'),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      Text(
        tr(
          'Here Palinsestra does not update itself and cannot check for '
              'a new version. To update it install the new file over this one: '
              'from the computer app or from the server, with “Install on a '
              'TV or a phone”. Lists, favourites and settings stay.',
          'Qui Palinsestra non si aggiorna da sola e non può controllare se '
              'c\'è una versione nuova. Per aggiornarla installa il file nuovo '
              'sopra questa: dall\'app del computer o dal server, con «Installa su '
              'una TV o un telefono». Liste, preferiti e impostazioni restano.',
        ),
      ),
    ],
  );
}
