// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:file_selector/file_selector.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app_tools.dart';
import '../device_sync.dart';
import '../folders.dart';
import '../library_controller.dart';
import '../local_recorder.dart';
import '../parental.dart';
import '../reminders.dart';
import '../settings.dart';
import '../sleep_timer.dart';
import '../tracks.dart';
import 'key_bindings_dialog.dart';
import 'network_fields.dart';
import 'parental_dialog.dart';
import 'tools_section.dart';
import 'tracks_dialog.dart' show AudioOutputMenu;
import 'update_section.dart';
import 'user_menu.dart';
import 'vpn_section.dart';

/// Impostazioni: prima quelle dell'utente attivo, poi quelle di tutto il
/// programma.
Future<void> showSettingsDialog(
  BuildContext context,
  AppSettings settings, {
  ParentalControl? parental,
  LibraryController? library,
  Reminders? reminders,
  LocalRecorder? recorder,
  AppTools? tools,
  DeviceSync? sync,
}) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: Listenable.merge([settings, ?reminders, ?sync]),
    builder: (context, _) => _SettingsDialog(
      settings,
      parental,
      library,
      reminders,
      recorder,
      tools,
      sync,
    ),
  ),
);

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog(
    this.settings,
    this.parental,
    this.library,
    this.reminders,
    this.recorder,
    this.tools,
    this.sync,
  );

  final AppSettings settings;
  final ParentalControl? parental;
  final LibraryController? library;
  final Reminders? reminders;
  final LocalRecorder? recorder;
  final AppTools? tools;
  final DeviceSync? sync;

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
              key: const Key('settings-infobar-anywhere'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Barra a ogni movimento del mouse'),
              subtitle: const Text(
                'Spento: compare solo col mouse vicino al bordo in basso o in '
                'alto, o con il tasto O',
              ),
              value: settings.infoBarAnywhere,
              onChanged: (on) => settings.infoBarAnywhere = on,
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
              key: const Key('settings-touch-gestures'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Gesti col dito sul video'),
              subtitle: const Text(
                'Su e giù: volume a destra, luminosità a sinistra. Di lato: '
                'avanti e indietro. Due dita: cambia canale. Pizzico: riempi',
              ),
              value: settings.touchGestures,
              onChanged: (on) => settings.touchGestures = on,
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
            AudioOutputMenu(settings: settings),
            const SizedBox(height: 16),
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
            const SizedBox(height: 8),
            NetworkFields(settings: settings),
            const SizedBox(height: 8),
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
            const SizedBox(height: 8),
            DropdownMenu<int>(
              key: const Key('settings-timeshift'),
              label: const Text('Memoria per la pausa della diretta'),
              width: 340,
              initialSelection: settings.timeshiftMb,
              onSelected: (v) {
                if (v != null) settings.timeshiftMb = v;
              },
              dropdownMenuEntries: [
                for (final mb in AppSettings.timeshiftChoices)
                  DropdownMenuEntry(
                    value: mb,
                    // A 8 Mbit/s, un canale HD: 1 MB al secondo.
                    label:
                        '${mb < 1024 ? '$mb MB' : '${mb ~/ 1024} GB'} '
                        '(circa ${mb ~/ 60} min in HD)',
                  ),
              ],
            ),
            if (tools?.vpn case final v?) ...[
              heading('VPN'),
              VpnSection(vpn: v, library: library),
            ],
            if (recorder case final r?) ...[
              heading('Registrazioni su questo computer'),
              _RecordingSettings(settings: settings, recorder: r),
            ],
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
            if (sync case final s? when s.available || s.enabled) ...[
              heading('Con gli altri dispositivi'),
              SwitchListTile(
                key: const Key('settings-sync'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Preferiti e promemoria in comune'),
                subtitle: const Text(
                  'Uguali su tutti i dispositivi che usano gli stessi '
                  'indirizzi del server. Solo per i canali del server.',
                ),
                value: s.enabled,
                onChanged: (v) => s.enabled = v,
              ),
              if (s.status case final text?)
                Semantics(liveRegion: true, child: Text(text)),
            ],
            if (tools case final x?) ...[
              UpdateSection(updater: x.updater),
              ToolsSection(tools: x),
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

/// Cartella, spazio da lasciare libero e minuti in più.
class _RecordingSettings extends StatelessWidget {
  const _RecordingSettings({required this.settings, required this.recorder});

  final AppSettings settings;
  final LocalRecorder recorder;

  Widget _menu(
    Key key,
    String label,
    int value,
    List<int> choices,
    String Function(int) name,
    ValueChanged<int> set,
  ) => DropdownMenu<int>(
    key: key,
    label: Text(label),
    width: 230,
    initialSelection: value,
    onSelected: (v) {
      if (v != null) set(v);
    },
    dropdownMenuEntries: [
      for (final n in {...choices, value}.toList()..sort())
        DropdownMenuEntry(value: n, label: name(n)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    String minutes(int n) => n == 0
        ? 'Niente'
        : n == 1
        ? '1 minuto'
        : '$n minuti';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Text(
          settings.recordingsDir ?? recorder.standardDirectory,
          key: const Key('settings-recordings-dir'),
        ),
        // Su telefoni e TV la cartella la decide il sistema.
        if (!AppFolders.mobile)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final dir = await getDirectoryPath(
                    confirmButtonText: 'Registra qui',
                  );
                  if (dir != null) settings.recordingsDir = dir;
                },
                icon: const Icon(Icons.folder_open),
                label: const Text('Cambia cartella…'),
              ),
              if (settings.recordingsDir != null)
                TextButton(
                  onPressed: () => settings.recordingsDir = null,
                  child: const Text('Torna alla cartella Video'),
                ),
            ],
          ),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          children: [
            _menu(
              const Key('settings-margin-before'),
              'Comincia prima',
              settings.marginBefore,
              const [0, 1, 2, 5, 10],
              minutes,
              (v) => settings.marginBefore = v,
            ),
            _menu(
              const Key('settings-margin-after'),
              'Finisci dopo',
              settings.marginAfter,
              const [0, 5, 10, 15, 30, 60],
              minutes,
              (v) => settings.marginAfter = v,
            ),
            _menu(
              const Key('settings-min-free'),
              'Spazio da lasciare libero',
              settings.minFreeGb,
              const [1, 5, 10, 20, 50, 100],
              (n) => '$n GB',
              (v) => settings.minFreeGb = v,
            ),
          ],
        ),
      ],
    );
  }
}
