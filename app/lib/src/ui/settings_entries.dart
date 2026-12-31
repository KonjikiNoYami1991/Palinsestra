// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:file_selector/file_selector.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app_tools.dart';
import '../device_sync.dart';
import '../folders.dart';
import '../device_manager.dart';
import '../library_controller.dart';
import '../local_recorder.dart';
import '../parental.dart';
import '../remote_lists.dart';
import '../reminders.dart';
import '../audio_output.dart';
import '../settings.dart';
import '../sleep_timer.dart';
import '../tracks.dart';
import 'devices_page.dart';
import 'install_page.dart';
import 'key_bindings_section.dart';
import 'network_fields.dart';
import 'parental_dialog.dart';
import 'remote_section.dart';
import 'tools_section.dart';
import 'tracks_dialog.dart' show AudioOutputMenu;
import 'update_section.dart';
import 'user_menu.dart';
import 'vpn_section.dart';

/// Sezioni delle impostazioni, nell'ordine in cui si vedono.
enum SettingsSection {
  appearance('Aspetto e avvio', Icons.palette_outlined),
  controls('Comandi', Icons.mouse_outlined),
  keys('Tastiera e telecomando', Icons.keyboard_outlined),
  audio('Audio e sottotitoli', Icons.volume_up_outlined),
  video('Video', Icons.tv_outlined),
  timers('Timer e promemoria', Icons.timer_outlined),
  recordings('Registrazioni', Icons.fiber_manual_record_outlined),
  network('Rete e buffer', Icons.lan_outlined),
  vpn('VPN', Icons.shield_outlined),
  people('Utenti e controllo parentale', Icons.people_outline),
  devices('Altri dispositivi', Icons.devices_outlined),
  backup('Backup e controlli', Icons.save_outlined),
  updates('Aggiornamenti', Icons.system_update_alt);

  const SettingsSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Una voce delle impostazioni: sta in una sezione e si trova con la ricerca.
///
/// Per aggiungerne una basta metterla in [settingsEntries], nella sezione
/// giusta: elenco, ricerca e titoli si aggiornano da soli.
class SettingEntry {
  const SettingEntry(
    this.section,
    this.title, {
    required this.build,
    this.keywords = '',
    this.heading = false,
    this.shared = false,
  });

  final SettingsSection section;

  /// Il nome mostrato nei risultati della ricerca.
  final String title;

  /// Altre parole con cui cercarla.
  final String keywords;

  /// Scrive [title] sopra i comandi: serve se non lo dicono già loro.
  final bool heading;

  /// Vale per ogni utente del programma (`AppSettings.generalKeys`).
  final bool shared;
  final WidgetBuilder build;

  /// Vero se ogni parola di [query] compare nella voce, senza badare a
  /// maiuscole e accenti.
  bool matches(String query) =>
      _contains('$title $keywords ${section.label}', query);

  /// Come [matches], ma solo nel nome.
  bool named(String query) => _contains(title, query);

  static bool _contains(String text, String query) {
    final folded = _fold(text);
    return _fold(query).split(RegExp(r'\s+')).every(folded.contains);
  }

  static String _fold(String s) {
    var out = s.toLowerCase().trim();
    for (final (from, to) in const [
      ('[àá]', 'a'),
      ('[èé]', 'e'),
      ('[ìí]', 'i'),
      ('[òó]', 'o'),
      ('[ùú]', 'u'),
      ('[’\']', ' '),
    ]) {
      out = out.replaceAll(RegExp(from), to);
    }
    return out;
  }
}

/// Ciò su cui agiscono le impostazioni. Quello che manca toglie le sue voci.
class SettingsScope {
  const SettingsScope(
    this.settings, {
    this.parental,
    this.library,
    this.reminders,
    this.recorder,
    this.tools,
    this.sync,
    this.remote,
    this.devices,
  });

  final AppSettings settings;
  final ParentalControl? parental;
  final LibraryController? library;
  final Reminders? reminders;
  final LocalRecorder? recorder;
  final AppTools? tools;
  final DeviceSync? sync;
  final RemoteLists? remote;
  final DeviceManager? devices;

  Listenable get changes =>
      Listenable.merge([settings, ?parental, ?reminders, ?sync]);
}

/// Tutte le impostazioni disponibili adesso.
List<SettingEntry> settingsEntries(SettingsScope scope) {
  final s = scope.settings;
  return [
    SettingEntry(
      SettingsSection.appearance,
      'Tema',
      keywords: 'aspetto colori scuro chiaro sistema notte',
      heading: true,
      build: (context) => SegmentedButton<ThemeMode>(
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
        selected: {s.themeMode},
        onSelectionChanged: (v) => s.themeMode = v.single,
      ),
    ),
    SettingEntry(
      SettingsSection.appearance,
      "Riprendi l'ultimo canale guardato",
      keywords: 'avvio apertura partenza',
      build: (context) => SwitchListTile(
        key: const Key('settings-resume'),
        contentPadding: EdgeInsets.zero,
        title: const Text("Riprendi l'ultimo canale guardato"),
        value: s.resumeLastChannel,
        onChanged: (on) => s.resumeLastChannel = on,
      ),
    ),
    SettingEntry(
      SettingsSection.appearance,
      'Ordine dei canali',
      keywords: 'lista ordinamento alfabetico numero playlist',
      heading: true,
      build: (context) => _ChannelSortMenu(s),
    ),
    // Comandi
    SettingEntry(
      SettingsSection.controls,
      'Durata della barra del canale (OSD)',
      keywords: 'osd barra informazioni comandi sparisce secondi permanenza',
      build: (context) => _InfoBarTime(s),
    ),
    SettingEntry(
      SettingsSection.controls,
      'Barra anche dopo che il mouse si allontana',
      keywords: 'osd comandi informazioni secondi permanenza sparisce',
      build: (context) => SwitchListTile(
        key: const Key('settings-infobar-stays'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Barra anche dopo che il mouse si allontana'),
        subtitle: const Text(
          'Acceso: resta per tutti i secondi scelti. Spento: sparisce appena '
          'il mouse lascia il bordo',
        ),
        value: s.infoBarStays,
        onChanged: s.infoBarSeconds == 0 ? null : (on) => s.infoBarStays = on,
      ),
    ),
    SettingEntry(
      SettingsSection.controls,
      'Barra a ogni movimento del mouse',
      keywords: 'osd comandi informazioni',
      build: (context) => SwitchListTile(
        key: const Key('settings-infobar-anywhere'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Barra a ogni movimento del mouse'),
        subtitle: const Text(
          'Spento: compare solo col mouse vicino al bordo in basso o in '
          'alto, o con il tasto O',
        ),
        value: s.infoBarAnywhere,
        onChanged: (on) => s.infoBarAnywhere = on,
      ),
    ),
    SettingEntry(
      SettingsSection.controls,
      'Rotella del mouse',
      keywords: 'volume cambia canale zapping',
      build: (context) => SwitchListTile(
        key: const Key('settings-wheel-zaps'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Rotella del mouse: cambia canale'),
        subtitle: const Text('Spento: la rotella regola il volume'),
        value: s.wheelZaps,
        onChanged: (on) => s.wheelZaps = on,
      ),
    ),
    SettingEntry(
      SettingsSection.controls,
      'Interfaccia per la TV',
      keywords: 'telecomando divano box firestick fire tv android tv frecce',
      heading: true,
      build: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<TvUi>(
            key: const Key('settings-tv-ui'),
            segments: [
              for (final m in TvUi.values)
                ButtonSegment(value: m, label: Text(m.label)),
            ],
            selected: {s.tvUi},
            onSelectionChanged: (v) => s.tvUi = v.single,
          ),
          const SizedBox(height: 8),
          const Text(
            'Video a tutto schermo e tutto con frecce, OK e Indietro. '
            'Automatica: si attiva da sola su TV, box e chiavette. Scegli '
            'Sempre se il tuo box non viene riconosciuto, o per un computer '
            'collegato alla TV.',
          ),
        ],
      ),
    ),
    if (!AppFolders.mobile)
      SettingEntry(
        SettingsSection.controls,
        'Modalità touch',
        keywords: 'tocco dita schermo tattile pulsanti grandi tablet',
        heading: true,
        build: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<TouchUi>(
              key: const Key('settings-touch-ui'),
              segments: [
                for (final m in TouchUi.values)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {s.touchUi},
              onSelectionChanged: (v) => s.touchUi = v.single,
            ),
            const SizedBox(height: 8),
            const Text(
              'Comandi più grandi per gli schermi tattili. Automatica: si '
              'attiva quando tocchi e si spegne quando usi il mouse.',
            ),
          ],
        ),
      ),
    SettingEntry(
      SettingsSection.controls,
      'Gesti col dito sul video',
      keywords: 'touch tocco schermo luminosità pizzico',
      build: (context) => SwitchListTile(
        key: const Key('settings-touch-gestures'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Gesti col dito sul video'),
        subtitle: const Text(
          'Su e giù: volume a destra, luminosità a sinistra. Di lato: '
          'avanti e indietro. Due dita: cambia canale. Pizzico: riempi',
        ),
        value: s.touchGestures,
        onChanged: (on) => s.touchGestures = on,
      ),
    ),
    SettingEntry(
      SettingsSection.keys,
      'Scorciatoie',
      keywords: 'tasti tastiera telecomando comandi personalizza',
      build: (context) => KeyBindingsSection(settings: s),
    ),
    // Audio
    if (fullAudio)
      SettingEntry(
        SettingsSection.audio,
        'Volume livellato',
        keywords: 'normalizza pubblicità sbalzi',
        build: (context) => SwitchListTile(
          key: const Key('settings-normalize'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Volume livellato'),
          subtitle: const Text('Niente sbalzi tra programmi e pubblicità'),
          value: s.volumeNormalization,
          onChanged: (on) => s.volumeNormalization = on,
        ),
      ),
    SettingEntry(
      SettingsSection.audio,
      'Uscita audio',
      keywords: 'casse cuffie stereo mono surround 5.1 upmix downmix dolby dts sintoamplificatore passthrough',
      shared: true,
      build: (context) => AudioOutputMenu(settings: s),
    ),
    SettingEntry(
      SettingsSection.audio,
      'Lingua audio',
      keywords: 'italiano inglese originale traccia',
      build: (context) => _LanguageMenu(
        key: const Key('settings-audio-language'),
        label: 'Lingua audio',
        none: 'Quella del canale',
        value: s.audioLanguage,
        onSelected: (v) => s.audioLanguage = v,
      ),
    ),
    SettingEntry(
      SettingsSection.audio,
      'Sottotitoli',
      keywords: 'lingua traccia',
      build: (context) => _LanguageMenu(
        key: const Key('settings-subtitle-language'),
        label: 'Sottotitoli',
        none: 'Spenti',
        value: s.subtitleLanguage,
        onSelected: (v) => s.subtitleLanguage = v,
      ),
    ),
    // Video
    SettingEntry(
      SettingsSection.video,
      'Decodifica hardware',
      keywords: 'gpu scheda nero scatti accelerazione',
      shared: true,
      build: (context) => SwitchListTile(
        key: const Key('settings-hwdec'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Decodifica hardware'),
        subtitle: const Text(
          'Spegnila se il video resta nero o va a scatti: '
          'vale dal prossimo canale',
        ),
        value: s.hardwareDecoding,
        onChanged: (on) => s.hardwareDecoding = on,
      ),
    ),
    SettingEntry(
      SettingsSection.video,
      'Deinterlacciamento',
      keywords: 'righe pettine interlacciato',
      shared: true,
      build: (context) => SwitchListTile(
        key: const Key('settings-deinterlace'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Deinterlacciamento'),
        subtitle: const Text(
          'Per i canali con righe "a pettine" nelle scene in movimento',
        ),
        value: s.deinterlace,
        onChanged: (on) => s.deinterlace = on,
      ),
    ),
    SettingEntry(
      SettingsSection.video,
      'Memoria per la pausa della diretta',
      keywords: 'timeshift indietro ram',
      shared: true,
      build: (context) => DropdownMenu<int>(
        key: const Key('settings-timeshift'),
        label: const Text('Memoria per la pausa della diretta'),
        width: 340,
        initialSelection: s.timeshiftMb,
        onSelected: (v) {
          if (v != null) s.timeshiftMb = v;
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
    ),
    // Timer e promemoria
    SettingEntry(
      SettingsSection.timers,
      'Timer di spegnimento',
      keywords: "alla fine chiudi l'app sleep dormire",
      heading: true,
      build: (context) => SwitchListTile(
        key: const Key('settings-sleep-close'),
        contentPadding: EdgeInsets.zero,
        title: const Text("Alla fine chiudi l'app"),
        subtitle: const Text(
          'Spento: si ferma solo la riproduzione e l\'app resta aperta.',
        ),
        value: s.sleepAction == SleepAction.closeApp,
        onChanged: (on) => s.sleepAction = on
            ? SleepAction.closeApp
            : SleepAction.stopPlayback,
      ),
    ),
    SettingEntry(
      SettingsSection.timers,
      'Stai ancora guardando?',
      keywords: 'inattività ore addormentarsi',
      build: (context) => DropdownMenu<int>(
        key: const Key('settings-still-watching'),
        label: const Text('"Stai ancora guardando?"'),
        width: 300,
        initialSelection: s.stillWatchingHours,
        onSelected: (v) {
          if (v != null) s.stillWatchingHours = v;
        },
        dropdownMenuEntries: [
          for (final h in AppSettings.stillWatchingChoices)
            DropdownMenuEntry(
              value: h,
              label: h == 0 ? 'Mai' : 'Dopo $h ore senza tasti né mouse',
            ),
        ],
      ),
    ),
    if (scope.reminders != null)
      SettingEntry(
        SettingsSection.timers,
        'Passa da solo al canale quando inizia',
        keywords: 'promemoria avviso programma',
        build: (context) => SwitchListTile(
          key: const Key('settings-reminder-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Passa da solo al canale quando inizia'),
          subtitle: const Text(
            'Spento: solo l\'avviso prima dell\'inizio, con "Guarda".',
          ),
          value: s.reminderAutoSwitch,
          onChanged: (v) => s.reminderAutoSwitch = v,
        ),
      ),
    if (scope.reminders != null)
      SettingEntry(
        SettingsSection.timers,
        "Avviso prima dell'inizio",
        keywords: 'promemoria minuti anticipo',
        build: (context) => DropdownMenu<int>(
          key: const Key('settings-reminder-lead'),
          label: const Text('Avviso prima dell\'inizio'),
          width: 240,
          initialSelection: s.reminderLeadMinutes,
          onSelected: (v) {
            if (v != null) s.reminderLeadMinutes = v;
          },
          dropdownMenuEntries: [
            for (final m in AppSettings.reminderLeadChoices)
              DropdownMenuEntry(
                value: m,
                label: m == 1 ? '1 minuto' : '$m minuti',
              ),
          ],
        ),
      ),
    if (scope.reminders case final r?)
      SettingEntry(
        SettingsSection.timers,
        'Promemoria in arrivo',
        keywords: 'serie puntate programmi elenco',
        heading: true,
        build: (context) => _ReminderList(r),
      ),
    // Registrazioni
    if (scope.recorder case final r?)
      SettingEntry(
        SettingsSection.recordings,
        'Registrazioni su questo computer',
        keywords: 'cartella margini minuti prima dopo spazio libero disco',
        heading: true,
        shared: true,
        build: (context) => _RecordingSettings(settings: s, recorder: r),
      ),
    // Rete
    SettingEntry(
      SettingsSection.network,
      'Buffer',
      keywords: 'interruzioni scatti attesa secondi',
      shared: true,
      build: (context) => DropdownMenu<int>(
        key: const Key('settings-buffer'),
        label: const Text('Buffer'),
        expandedInsets: EdgeInsets.zero,
        initialSelection: s.bufferSeconds,
        onSelected: (v) {
          if (v != null) s.bufferSeconds = v;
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
    ),
    SettingEntry(
      SettingsSection.network,
      'Risparmio dati',
      keywords: 'qualità bassa consumo connessione',
      shared: true,
      build: (context) => SwitchListTile(
        key: const Key('settings-low-quality'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Risparmio dati'),
        subtitle: const Text('Nei flussi con più qualità sceglie la più bassa'),
        value: s.lowQuality,
        onChanged: (on) => s.lowQuality = on,
      ),
    ),
    SettingEntry(
      SettingsSection.network,
      'Attesa per collegarsi, proxy e User-Agent',
      keywords: 'rete timeout http',
      shared: true,
      build: (context) => NetworkFields(settings: s),
    ),
    if (scope.tools?.vpn case final v?)
      SettingEntry(
        SettingsSection.vpn,
        'VPN',
        keywords: 'openvpn wireguard ovpn conf paese importa',
        shared: true,
        build: (context) => VpnSection(vpn: v, library: scope.library),
      ),
    // Utenti
    SettingEntry(
      SettingsSection.people,
      'Utente',
      keywords: 'utenti profilo chi sta guardando nuovo rinomina elimina',
      heading: true,
      shared: true,
      build: (context) => UserSection(settings: s),
    ),
    if ((scope.parental, scope.library) case (final p?, final l?))
      SettingEntry(
        SettingsSection.people,
        'Controllo parentale',
        keywords: 'pin blocco bambini adulti gruppi canali bloccati',
        heading: true,
        shared: true,
        build: (context) => ParentalSection(parental: p, library: l),
      ),
    if (scope.devices case final d?)
      SettingEntry(
        SettingsSection.devices,
        'Gestisci le TV e gli altri dispositivi',
        keywords: 'tv lg webos android playlist liste cerca rete manager',
        heading: true,
        shared: true,
        build: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            const Text(
              'Trova da sola le TV con Palinsestra nella rete di casa e ne '
              'gestisce playlist, gruppi, ordine e numeri dei canali.',
            ),
            FilledButton.icon(
              key: const Key('open-devices'),
              onPressed: () => openDevicesPage(context, d),
              icon: const Icon(Icons.connected_tv),
              label: const Text('TV e altri dispositivi…'),
            ),
          ],
        ),
      ),
    if (scope.devices?.installer case final installer?)
      SettingEntry(
        SettingsSection.devices,
        'Installa Palinsestra su una TV o un telefono',
        keywords:
            'installare apk ipk fire tv android lg webos box chiavetta qr',
        heading: true,
        shared: true,
        build: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            const Text(
              'Attraverso la rete di casa, senza chiavette: ti dice che cosa '
              'accendere sulla TV e al resto pensa da sola.',
            ),
            FilledButton.icon(
              key: const Key('settings-install'),
              onPressed: () => openInstallPage(context, installer),
              icon: const Icon(Icons.install_desktop),
              label: const Text('Installa su una TV…'),
            ),
          ],
        ),
      ),
    if (scope.remote case final r?)
      SettingEntry(
        SettingsSection.devices,
        'Gestisci le playlist da un altro dispositivo',
        keywords: 'telefono computer remoto distanza browser codice collega',
        heading: true,
        shared: true,
        build: (context) => RemoteSection(remote: r),
      ),
    if (scope.sync case final x? when x.available)
      SettingEntry(
        SettingsSection.devices,
        'Preferiti, promemoria e film visti in comune',
        keywords: 'server sincronizza dispositivi serie riprendi',
        shared: true,
        build: (context) => _SyncSetting(x),
      ),
    if (scope.tools case final x? when x.computer)
      SettingEntry(
        SettingsSection.backup,
        'Backup, ripristino e canali WorldLiveTV',
        keywords: 'salva copia sicurezza controlla world live',
        shared: true,
        build: (context) => ToolsSection(tools: x),
      ),
    if (s.file case final f?)
      SettingEntry(
        SettingsSection.backup,
        'File delle preferenze',
        keywords: 'cartella percorso settings.json',
        shared: true,
        build: (context) => SelectableText('Preferenze salvate in ${f.path}'),
      ),
    if (scope.tools case final x? when x.computer)
      SettingEntry(
        SettingsSection.updates,
        'Aggiornamenti',
        keywords: 'versione nuova controlla aggiorna',
        shared: true,
        build: (context) => UpdateSection(updater: x.updater),
      ),
    if (scope.tools case final x? when !x.computer)
      SettingEntry(
        SettingsSection.updates,
        'Aggiornamenti',
        keywords: 'versione nuova aggiorna installa',
        shared: true,
        build: (context) => const MobileUpdateInfo(),
      ),
  ];
}

class _ChannelSortMenu extends StatelessWidget {
  const _ChannelSortMenu(this.settings);

  final AppSettings settings;

  static const _sorts = {
    ChannelSort.playlist: 'Ordine della playlist',
    ChannelSort.name: 'Alfabetico (A-Z)',
    ChannelSort.number: 'Per numero di canale',
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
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
    ],
  );
}

/// Promemoria e serie, con il pulsante per toglierli.
class _ReminderList extends StatelessWidget {
  const _ReminderList(this.r);

  final Reminders r;

  static String _when(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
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
  );
}

class _SyncSetting extends StatelessWidget {
  const _SyncSetting(this.s);

  final DeviceSync s;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SwitchListTile(
        key: const Key('settings-sync'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Preferiti, promemoria e film visti in comune'),
        subtitle: const Text(
          'Uguali su tutti i dispositivi che usano gli stessi '
          'indirizzi del server. Solo per ciò che arriva dal server; i '
          'film visti valgono per il primo utente di questa app.',
        ),
        value: s.enabled,
        onChanged: (v) => s.enabled = v,
      ),
      if (s.status case final text?)
        Semantics(liveRegion: true, child: Text(text)),
    ],
  );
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

/// Quanti secondi resta la barra del canale. Pulsanti e non un cursore: vanno
/// bene anche col telecomando.
class _InfoBarTime extends StatelessWidget {
  const _InfoBarTime(this.settings);

  final AppSettings settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) {
      final now = settings.infoBarSeconds;
      final always = now == 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Durata della barra del canale (OSD)'),
          Row(
            children: [
              IconButton(
                key: const Key('settings-infobar-minus'),
                tooltip: 'Un secondo in meno',
                onPressed: now <= 1
                    ? null
                    : () => settings.infoBarSeconds = now - 1,
                icon: const Icon(Icons.remove),
              ),
              Flexible(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    always
                        ? 'Sempre visibile'
                        : now == 1
                        ? '1 secondo'
                        : '$now secondi',
                    key: const Key('settings-infobar'),
                  ),
                ),
              ),
              IconButton(
                key: const Key('settings-infobar-plus'),
                tooltip: 'Un secondo in più',
                onPressed: always || now >= AppSettings.maxInfoBarSeconds
                    ? null
                    : () => settings.infoBarSeconds = now + 1,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          SwitchListTile(
            key: const Key('settings-infobar-always'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Sempre visibile'),
            value: always,
            onChanged: (on) => settings.infoBarSeconds = on
                ? 0
                : AppSettings.defaultInfoBarSeconds,
          ),
        ],
      );
    },
  );
}
