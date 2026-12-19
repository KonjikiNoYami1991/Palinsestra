// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../parental.dart';
import '../settings.dart';
import '../sleep_timer.dart';
import 'parental_dialog.dart';

/// Impostazioni generali: tema, ordinamento della lista, timer.
Future<void> showSettingsDialog(
  BuildContext context,
  AppSettings settings, {
  ParentalControl? parental,
  LibraryController? library,
}) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => _SettingsDialog(settings, parental, library),
  ),
);

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog(this.settings, this.parental, this.library);

  final AppSettings settings;
  final ParentalControl? parental;
  final LibraryController? library;

  static const _sorts = {
    ChannelSort.playlist: 'Ordine della playlist',
    ChannelSort.name: 'Alfabetico (A-Z)',
    ChannelSort.number: 'Per numero di canale',
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(text, style: t.titleSmall),
    );
    return AlertDialog(
      title: const Text('Impostazioni'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading('Aspetto'),
            SegmentedButton<ThemeMode>(
              key: const Key('settings-theme'),
              segments: const [
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text('Scuro'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text('Chiaro'),
                ),
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_outlined),
                  label: Text('Sistema'),
                ),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) => settings.themeMode = s.single,
            ),
            heading('Avvio'),
            SwitchListTile(
              key: const Key('settings-resume'),
              contentPadding: EdgeInsets.zero,
              title: const Text("Riprendi l'ultimo canale guardato"),
              value: settings.resumeLastChannel,
              onChanged: (on) => settings.resumeLastChannel = on,
            ),
            heading('Lista dei canali'),
            DropdownMenu<ChannelSort>(
              key: const Key('settings-sort'),
              label: const Text('Ordinamento'),
              expandedInsets: EdgeInsets.zero,
              initialSelection: settings.channelSort,
              onSelected: (v) {
                if (v != null) settings.channelSort = v;
              },
              dropdownMenuEntries: [
                for (final MapEntry(:key, :value) in _sorts.entries)
                  DropdownMenuEntry(value: key, label: value),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Cambia solo la vista: la playlist e il tuo ordine '
                'personalizzato restano com\'erano.',
              ),
            ),
            heading('Timer di spegnimento'),
            SwitchListTile(
              key: const Key('settings-sleep-close'),
              contentPadding: EdgeInsets.zero,
              title: const Text("Alla fine chiudi l'app"),
              subtitle: const Text(
                'Spento: si ferma solo la riproduzione e l\'app resta aperta.',
              ),
              value: settings.sleepAction == SleepAction.closeApp,
              onChanged: (on) => settings.sleepAction = on
                  ? SleepAction.closeApp
                  : SleepAction.stopPlayback,
            ),
            if ((parental, library) case (final p?, final l?)) ...[
              heading('Controllo parentale'),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('settings-parental'),
                  onPressed: () => showParentalDialog(context, p, l),
                  icon: Icon(p.enabled ? Icons.lock : Icons.lock_open),
                  label: Text(
                    p.enabled
                        ? 'Controllo parentale (attivo)…'
                        : 'Controllo parentale (spento)…',
                  ),
                ),
              ),
            ],
            if (settings.file case final f?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  'Preferenze salvate in ${f.path}',
                  style: t.bodySmall,
                ),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
      ],
    );
  }
}
