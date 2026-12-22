// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../parental.dart';
import '../reminders.dart';
import '../settings.dart';
import '../sleep_timer.dart';
import '../tracks.dart';
import 'key_bindings_dialog.dart';
import 'parental_dialog.dart';
import 'user_menu.dart';

/// Impostazioni: prima quelle dell'utente attivo, poi quelle di tutto il
/// programma.
Future<void> showSettingsDialog(
  BuildContext context,
  AppSettings settings, {
  ParentalControl? parental,
  LibraryController? library,
  Reminders? reminders,
}) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: Listenable.merge([settings, ?reminders]),
    builder: (context, _) =>
        _SettingsDialog(settings, parental, library, reminders),
  ),
);

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog(
    this.settings,
    this.parental,
    this.library,
    this.reminders,
  );

  final AppSettings settings;
  final ParentalControl? parental;
  final LibraryController? library;
  final Reminders? reminders;

  static String _when(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
  }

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
    Widget part(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Semantics(header: true, child: Text(text, style: t.titleMedium)),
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
            part('Utente'),
            UserSection(settings: settings),
            part('Preferenze di ${settings.user.name}'),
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
            heading('Scorciatoie'),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('settings-keys'),
                onPressed: () => showKeyBindingsDialog(context, settings),
                icon: const Icon(Icons.keyboard),
                label: Text(
                  settings.customKeys
                      ? 'Tasti personalizzati…'
                      : 'Tastiera e telecomando…',
                ),
              ),
            ),
            heading('Riproduzione'),
            DropdownMenu<int>(
              key: const Key('settings-infobar'),
              label: const Text('Barra informazioni'),
              width: 240,
              initialSelection: settings.infoBarSeconds,
              onSelected: (v) {
                if (v != null) settings.infoBarSeconds = v;
              },
              dropdownMenuEntries: [
                for (final s in AppSettings.infoBarChoices)
                  DropdownMenuEntry(
                    value: s,
                    label: s == 0 ? 'Sempre visibile' : 'Sparisce dopo $s s',
                  ),
              ],
            ),
            SwitchListTile(
              key: const Key('settings-wheel-zaps'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Rotella del mouse: cambia canale'),
              subtitle: const Text('Spento: la rotella regola il volume'),
              value: settings.wheelZaps,
              onChanged: (on) => settings.wheelZaps = on,
            ),
            SwitchListTile(
              key: const Key('settings-normalize'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Volume livellato'),
              subtitle: const Text('Niente sbalzi tra programmi e pubblicità'),
              value: settings.volumeNormalization,
              onChanged: (on) => settings.volumeNormalization = on,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                _LanguageMenu(
                  key: const Key('settings-audio-language'),
                  label: 'Lingua audio',
                  none: 'Quella del canale',
                  value: settings.audioLanguage,
                  onSelected: (v) => settings.audioLanguage = v,
                ),
                _LanguageMenu(
                  key: const Key('settings-subtitle-language'),
                  label: 'Sottotitoli',
                  none: 'Spenti',
                  value: settings.subtitleLanguage,
                  onSelected: (v) => settings.subtitleLanguage = v,
                ),
              ],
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
            const SizedBox(height: 8),
            DropdownMenu<int>(
              key: const Key('settings-still-watching'),
              label: const Text('"Stai ancora guardando?"'),
              width: 300,
              initialSelection: settings.stillWatchingHours,
              onSelected: (v) {
                if (v != null) settings.stillWatchingHours = v;
              },
              dropdownMenuEntries: [
                for (final h in AppSettings.stillWatchingChoices)
                  DropdownMenuEntry(
                    value: h,
                    label: h == 0 ? 'Mai' : 'Dopo $h ore senza tasti né mouse',
                  ),
              ],
            ),
            if (reminders case final r?) ...[
              heading('Promemoria'),
              SwitchListTile(
                key: const Key('settings-reminder-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Passa da solo al canale quando inizia'),
                subtitle: const Text(
                  'Spento: solo l\'avviso prima dell\'inizio, con "Guarda".',
                ),
                value: settings.reminderAutoSwitch,
                onChanged: (v) => settings.reminderAutoSwitch = v,
              ),
              DropdownMenu<int>(
                key: const Key('settings-reminder-lead'),
                label: const Text('Avviso prima dell\'inizio'),
                width: 240,
                initialSelection: settings.reminderLeadMinutes,
                onSelected: (v) {
                  if (v != null) settings.reminderLeadMinutes = v;
                },
                dropdownMenuEntries: [
                  for (final m in AppSettings.reminderLeadChoices)
                    DropdownMenuEntry(
                      value: m,
                      label: m == 1 ? '1 minuto' : '$m minuti',
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (final x in r.series)
                ListTile(
                  key: Key('settings-series-${x.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_repeat),
                  title: Text('${x.title} (tutte le puntate)'),
                  subtitle: Text(x.channelName),
                  trailing: IconButton(
                    tooltip: 'Togli tutte le puntate di ${x.title}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => r.removeSeries(x),
                  ),
                ),
              if (r.upcoming.isEmpty && r.series.isEmpty)
                const Text(
                  'Nessuno. Si aggiungono dalla guida: apri un programma che '
                  'deve ancora iniziare e scegli "Promemoria".',
                )
              else
                for (final x in r.upcoming)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: r.conflictsWith(x).isEmpty
                        ? const Icon(Icons.notifications_none)
                        : const Icon(
                            Icons.warning_amber,
                            semanticLabel: 'In sovrapposizione',
                          ),
                    title: Text(x.title.isEmpty ? '(senza titolo)' : x.title),
                    subtitle: Text(
                      [
                        '${x.channelName} · ${_when(x.start)}',
                        for (final c in r.conflictsWith(x))
                          'Si sovrappone a ${c.title} (${c.channelName})',
                      ].join('\n'),
                    ),
                    trailing: IconButton(
                      tooltip: 'Togli il promemoria di ${x.title}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => r.remove(x),
                    ),
                  ),
            ],
            part('Tutto il programma'),
            const Text('Uguali per ogni utente.'),
            heading('Video'),
            SwitchListTile(
              key: const Key('settings-hwdec'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Decodifica hardware'),
              subtitle: const Text(
                'Spegnila se il video resta nero o va a scatti: '
                'vale dal prossimo canale',
              ),
              value: settings.hardwareDecoding,
              onChanged: (on) => settings.hardwareDecoding = on,
            ),
            const SizedBox(height: 8),
            DropdownMenu<int>(
              key: const Key('settings-buffer'),
              label: const Text('Buffer'),
              width: 300,
              initialSelection: settings.bufferSeconds,
              onSelected: (v) {
                if (v != null) settings.bufferSeconds = v;
              },
              dropdownMenuEntries: [
                for (final s in AppSettings.bufferChoices)
                  DropdownMenuEntry(
                    value: s,
                    label: s == 1
                        ? 'Normale (1 s, cambio canale rapido)'
                        : '$s secondi (meno scatti, più attesa)',
                  ),
              ],
            ),
            SwitchListTile(
              key: const Key('settings-low-quality'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Risparmio dati'),
              subtitle: const Text(
                'Nei flussi con più qualità sceglie la più bassa',
              ),
              value: settings.lowQuality,
              onChanged: (on) => settings.lowQuality = on,
            ),
            SwitchListTile(
              key: const Key('settings-deinterlace'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Deinterlacciamento'),
              subtitle: const Text(
                'Per i canali con righe "a pettine" nelle scene in movimento',
              ),
              value: settings.deinterlace,
              onChanged: (on) => settings.deinterlace = on,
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

/// Lingua preferita tra quelle proposte, o nessuna ([none]).
class _LanguageMenu extends StatelessWidget {
  const _LanguageMenu({
    super.key,
    required this.label,
    required this.none,
    required this.value,
    required this.onSelected,
  });

  final String label;
  final String none;
  final String? value;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => DropdownMenu<String?>(
    label: Text(label),
    width: 240,
    initialSelection: value,
    onSelected: onSelected,
    dropdownMenuEntries: [
      DropdownMenuEntry(value: null, label: none),
      for (final (code, _) in preferableLanguages)
        DropdownMenuEntry(value: code, label: languageName(code)!),
    ],
  );
}
