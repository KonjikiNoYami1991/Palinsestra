// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:file_selector/file_selector.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../app_tools.dart';
import '../data_saver.dart';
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
import 'addon_section.dart';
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

/// Settings sections, in the order they are shown.
enum SettingsSection {
  appearance(('Look and start-up', 'Aspetto e avvio'), Icons.palette_outlined),
  controls(('Controls', 'Comandi'), Icons.mouse_outlined),
  keys((
    'Keyboard and remote control',
    'Tastiera e telecomando',
  ), Icons.keyboard_outlined),
  audio((
    'Audio and subtitles',
    'Audio e sottotitoli',
  ), Icons.volume_up_outlined),
  video(('Video', 'Video'), Icons.tv_outlined),
  timers(('Timers and reminders', 'Timer e promemoria'), Icons.timer_outlined),
  recordings((
    'Recordings',
    'Registrazioni',
  ), Icons.fiber_manual_record_outlined),
  network(('Network and buffer', 'Rete e buffer'), Icons.lan_outlined),
  vpn(('VPN', 'VPN'), Icons.shield_outlined),
  people((
    'Users and parental control',
    'Utenti e controllo parentale',
  ), Icons.people_outline),
  devices(('Other devices', 'Altri dispositivi'), Icons.devices_outlined),
  backup(('Backup and checks', 'Backup e controlli'), Icons.save_outlined),
  updates(('Updates', 'Aggiornamenti'), Icons.system_update_alt);

  const SettingsSection(this._label, this.icon);

  final (String, String) _label;
  String get label => trPair(_label);
  final IconData icon;
}

/// A settings entry: it belongs to a section and can be found with the search.
///
/// To add one just put it in [settingsEntries], in the right section: list,
/// search and titles update by themselves.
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

  /// The name shown in the search results.
  final String title;

  /// Other words to find it by.
  final String keywords;

  /// Writes [title] above the controls: needed if they do not already say it.
  final bool heading;

  /// Applies to every user of the program (`AppSettings.generalKeys`).
  final bool shared;
  final WidgetBuilder build;

  /// True if every word of [query] appears in the entry, ignoring case and
  /// accents.
  bool matches(String query) =>
      _contains('$title $keywords ${section.label}', query);

  /// Like [matches], but only in the name.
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

/// What the settings act on. Whatever is missing removes its entries.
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

/// All the settings available now.
List<SettingEntry> settingsEntries(SettingsScope scope) {
  final s = scope.settings;
  return [
    SettingEntry(
      SettingsSection.appearance,
      tr('Theme', 'Tema'),
      keywords: tr(
        'look colours dark light system night',
        'aspetto colori scuro chiaro sistema notte',
      ),
      heading: true,
      build: (context) => SegmentedButton<ThemeMode>(
        key: const Key('settings-theme'),
        segments: [
          ButtonSegment(
            value: ThemeMode.dark,
            icon: const Icon(Icons.dark_mode_outlined),
            label: Text(tr('Dark', 'Scuro')),
          ),
          ButtonSegment(
            value: ThemeMode.light,
            icon: const Icon(Icons.light_mode_outlined),
            label: Text(tr('Light', 'Chiaro')),
          ),
          ButtonSegment(
            value: ThemeMode.system,
            icon: const Icon(Icons.brightness_auto_outlined),
            label: Text(tr('System', 'Sistema')),
          ),
        ],
        selected: {s.themeMode},
        onSelectionChanged: (v) => s.themeMode = v.single,
      ),
    ),
    SettingEntry(
      SettingsSection.appearance,
      tr(
        'Resume the last channel watched',
        "Riprendi l'ultimo canale guardato",
      ),
      keywords: tr('start open launch', 'avvio apertura partenza'),
      build: (context) => SwitchListTile(
        key: const Key('settings-resume'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          tr(
            'Resume the last channel watched',
            "Riprendi l'ultimo canale guardato",
          ),
        ),
        value: s.resumeLastChannel,
        onChanged: (on) => s.resumeLastChannel = on,
      ),
    ),
    SettingEntry(
      SettingsSection.appearance,
      tr('Channel order', 'Ordine dei canali'),
      keywords: tr(
        'list sort alphabetical number playlist',
        'lista ordinamento alfabetico numero playlist',
      ),
      heading: true,
      build: (context) => _ChannelSortMenu(s),
    ),
    // Controls
    SettingEntry(
      SettingsSection.controls,
      tr(
        'How long the channel bar (OSD) stays',
        'Durata della barra del canale (OSD)',
      ),
      keywords: tr(
        'osd bar information controls disappears seconds stay',
        'osd barra informazioni comandi sparisce secondi permanenza',
      ),
      build: (context) => _InfoBarTime(s),
    ),
    SettingEntry(
      SettingsSection.controls,
      tr(
        'Keep the bar after the mouse moves away',
        'Barra anche dopo che il mouse si allontana',
      ),
      keywords: tr(
        'osd controls information seconds stay disappears',
        'osd comandi informazioni secondi permanenza sparisce',
      ),
      build: (context) => SwitchListTile(
        key: const Key('settings-infobar-stays'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          tr(
            'Keep the bar after the mouse moves away',
            'Barra anche dopo che il mouse si allontana',
          ),
        ),
        subtitle: Text(
          tr(
            'On: it stays for all the chosen seconds. Off: it disappears as '
                'soon as the mouse leaves the edge',
            'Acceso: resta per tutti i secondi scelti. Spento: sparisce appena '
                'il mouse lascia il bordo',
          ),
        ),
        value: s.infoBarStays,
        onChanged: s.infoBarSeconds == 0 ? null : (on) => s.infoBarStays = on,
      ),
    ),
    SettingEntry(
      SettingsSection.controls,
      tr('Bar at every mouse movement', 'Barra a ogni movimento del mouse'),
      keywords: tr('osd controls information', 'osd comandi informazioni'),
      build: (context) => SwitchListTile(
        key: const Key('settings-infobar-anywhere'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          tr('Bar at every mouse movement', 'Barra a ogni movimento del mouse'),
        ),
        subtitle: Text(
          tr(
            'Off: it appears only with the mouse near the bottom or top edge, '
                'or with the O key',
            'Spento: compare solo col mouse vicino al bordo in basso o in '
                'alto, o con il tasto O',
          ),
        ),
        value: s.infoBarAnywhere,
        onChanged: (on) => s.infoBarAnywhere = on,
      ),
    ),
    SettingEntry(
      SettingsSection.controls,
      tr('Mouse wheel', 'Rotella del mouse'),
      keywords: tr(
        'volume change channel zapping',
        'volume cambia canale zapping',
      ),
      build: (context) => SwitchListTile(
        key: const Key('settings-wheel-zaps'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          tr('Mouse wheel: change channel', 'Rotella del mouse: cambia canale'),
        ),
        subtitle: Text(
          tr(
            'Off: the wheel adjusts the volume',
            'Spento: la rotella regola il volume',
          ),
        ),
        value: s.wheelZaps,
        onChanged: (on) => s.wheelZaps = on,
      ),
    ),
    SettingEntry(
      SettingsSection.controls,
      tr('TV interface', 'Interfaccia per la TV'),
      keywords: tr(
        'remote control sofa box firestick fire tv android tv arrows',
        'telecomando divano box firestick fire tv android tv frecce',
      ),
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
          Text(
            tr(
              'Full-screen video and everything with arrows, OK and Back. Automatic: '
                  'it turns on by itself on TVs, boxes and sticks. Choose Always '
                  'if your box is not recognised, or for a computer connected to '
                  'the TV.',
              'Video a tutto schermo e tutto con frecce, OK e Indietro. '
                  'Automatica: si attiva da sola su TV, box e chiavette. Scegli '
                  'Sempre se il tuo box non viene riconosciuto, o per un computer '
                  'collegato alla TV.',
            ),
          ),
        ],
      ),
    ),
    if (!AppFolders.mobile)
      SettingEntry(
        SettingsSection.controls,
        tr('Touch mode', 'Modalità touch'),
        keywords: tr(
          'touch fingers screen touchscreen large buttons tablet',
          'tocco dita schermo tattile pulsanti grandi tablet',
        ),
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
            Text(
              tr(
                'Larger controls for touch screens. Automatic: it turns on when '
                    'you tap and off when you use the mouse.',
                'Comandi più grandi per gli schermi tattili. Automatica: si '
                    'attiva quando tocchi e si spegne quando usi il mouse.',
              ),
            ),
          ],
        ),
      ),
    SettingEntry(
      SettingsSection.controls,
      tr('Finger gestures on the video', 'Gesti col dito sul video'),
      keywords: tr(
        'touch tap screen brightness pinch',
        'touch tocco schermo luminosità pizzico',
      ),
      build: (context) => SwitchListTile(
        key: const Key('settings-touch-gestures'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          tr('Finger gestures on the video', 'Gesti col dito sul video'),
        ),
        subtitle: Text(
          tr(
            'Up and down: volume on the right, brightness on the left. Sideways: '
                'forward and back. Two fingers: change channel. Pinch: fill',
            'Su e giù: volume a destra, luminosità a sinistra. Di lato: '
                'avanti e indietro. Due dita: cambia canale. Pizzico: riempi',
          ),
        ),
        value: s.touchGestures,
        onChanged: (on) => s.touchGestures = on,
      ),
    ),
    SettingEntry(
      SettingsSection.keys,
      tr('Shortcuts', 'Scorciatoie'),
      keywords: tr(
        'keys keyboard remote control commands customise',
        'tasti tastiera telecomando comandi personalizza',
      ),
      build: (context) => KeyBindingsSection(settings: s),
    ),
    // Audio
    if (fullAudio)
      SettingEntry(
        SettingsSection.audio,
        tr('Levelled volume', 'Volume livellato'),
        keywords: tr(
          'normalise adverts jumps loudness',
          'normalizza pubblicità sbalzi',
        ),
        build: (context) => SwitchListTile(
          key: const Key('settings-normalize'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Levelled volume', 'Volume livellato')),
          subtitle: Text(
            tr(
              'No jumps between programmes and adverts',
              'Niente sbalzi tra programmi e pubblicità',
            ),
          ),
          value: s.volumeNormalization,
          onChanged: (on) => s.volumeNormalization = on,
        ),
      ),
    SettingEntry(
      SettingsSection.audio,
      tr('Audio output', 'Uscita audio'),
      keywords: tr(
        'speakers headphones stereo mono surround 5.1 upmix downmix dolby '
            'dts receiver passthrough',
        'casse cuffie stereo mono surround 5.1 upmix downmix dolby dts sintoamplificatore passthrough',
      ),
      shared: true,
      build: (context) => AudioOutputMenu(settings: s),
    ),
    SettingEntry(
      SettingsSection.audio,
      tr('Audio language', 'Lingua audio'),
      keywords: tr(
        'italian english original track',
        'italiano inglese originale traccia',
      ),
      build: (context) => _LanguageMenu(
        key: const Key('settings-audio-language'),
        label: tr('Audio language', 'Lingua audio'),
        none: tr('The channel\'s one', 'Quella del canale'),
        value: s.audioLanguage,
        onSelected: (v) => s.audioLanguage = v,
      ),
    ),
    SettingEntry(
      SettingsSection.audio,
      tr('Subtitles', 'Sottotitoli'),
      keywords: tr('language track', 'lingua traccia'),
      build: (context) => _LanguageMenu(
        key: const Key('settings-subtitle-language'),
        label: tr('Subtitles', 'Sottotitoli'),
        none: tr('Off', 'Spenti'),
        value: s.subtitleLanguage,
        onSelected: (v) => s.subtitleLanguage = v,
      ),
    ),
    // Video
    SettingEntry(
      SettingsSection.video,
      tr('Hardware decoding', 'Decodifica hardware'),
      keywords: tr(
        'gpu card black stutter acceleration',
        'gpu scheda nero scatti accelerazione',
      ),
      shared: true,
      build: (context) => SwitchListTile(
        key: const Key('settings-hwdec'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr('Hardware decoding', 'Decodifica hardware')),
        subtitle: Text(
          tr(
            'Turn it off if the video stays black or stutters: it applies '
                'from the next channel',
            'Spegnila se il video resta nero o va a scatti: '
                'vale dal prossimo canale',
          ),
        ),
        value: s.hardwareDecoding,
        onChanged: (on) => s.hardwareDecoding = on,
      ),
    ),
    if (fullVideo)
      SettingEntry(
        SettingsSection.video,
        tr('Deinterlacing', 'Deinterlacciamento'),
        keywords: tr('lines comb interlaced', 'righe pettine interlacciato'),
        shared: true,
        build: (context) => SwitchListTile(
          key: const Key('settings-deinterlace'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Deinterlacing', 'Deinterlacciamento')),
          subtitle: Text(
            tr(
              'For channels with “comb” lines in moving scenes',
              'Per i canali con righe "a pettine" nelle scene in movimento',
            ),
          ),
          value: s.deinterlace,
          onChanged: (on) => s.deinterlace = on,
        ),
      ),
    SettingEntry(
      SettingsSection.video,
      tr('Memory for pausing live TV', 'Memoria per la pausa della diretta'),
      keywords: tr('timeshift rewind ram', 'timeshift indietro ram'),
      shared: true,
      build: (context) => DropdownMenu<int>(
        key: const Key('settings-timeshift'),
        label: Text(
          tr(
            'Memory for pausing live TV',
            'Memoria per la pausa della diretta',
          ),
        ),
        width: 340,
        initialSelection: s.timeshiftMb,
        onSelected: (v) {
          if (v != null) s.timeshiftMb = v;
        },
        dropdownMenuEntries: [
          for (final mb in AppSettings.timeshiftChoices)
            DropdownMenuEntry(
              value: mb,
              // At 8 Mbit/s, an HD channel: 1 MB per second. Half of the memory is
              // for what has been seen, half for what arrives while paused.
              label: tr(
                '${mb < 1024 ? '$mb MB' : '${mb ~/ 1024} GB'} (about ${mb ~/ 120} '
                    'min in HD)',
                '${mb < 1024 ? '$mb MB' : '${mb ~/ 1024} GB'} '
                    '(circa ${mb ~/ 120} min in HD)',
              ),
            ),
        ],
      ),
    ),
    // Timers and reminders
    if (SleepTimer.canCloseApp)
      SettingEntry(
        SettingsSection.timers,
        tr('Sleep timer', 'Timer di spegnimento'),
        keywords: tr(
          'at the end close the app sleep',
          "alla fine chiudi l'app sleep dormire",
        ),
        heading: true,
        build: (context) => SwitchListTile(
          key: const Key('settings-sleep-close'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('At the end close the app', "Alla fine chiudi l'app")),
          subtitle: Text(
            tr(
              'Off: only playback stops and the app stays open.',
              'Spento: si ferma solo la riproduzione e l\'app resta aperta.',
            ),
          ),
          value: s.sleepAction == SleepAction.closeApp,
          onChanged: (on) => s.sleepAction = on
              ? SleepAction.closeApp
              : SleepAction.stopPlayback,
        ),
      ),
    SettingEntry(
      SettingsSection.timers,
      tr('Are you still watching?', 'Stai ancora guardando?'),
      keywords: tr(
        'inactivity hours falling asleep',
        'inattività ore addormentarsi',
      ),
      build: (context) => DropdownMenu<int>(
        key: const Key('settings-still-watching'),
        label: Text(
          tr('“Are you still watching?”', '"Stai ancora guardando?"'),
        ),
        width: 300,
        initialSelection: s.stillWatchingHours,
        onSelected: (v) {
          if (v != null) s.stillWatchingHours = v;
        },
        dropdownMenuEntries: [
          for (final h in AppSettings.stillWatchingChoices)
            DropdownMenuEntry(
              value: h,
              label: h == 0
                  ? tr('Never', 'Mai')
                  : tr(
                      'After $h hours without keys or mouse',
                      'Dopo $h ore senza tasti né mouse',
                    ),
            ),
        ],
      ),
    ),
    if (scope.reminders != null)
      SettingEntry(
        SettingsSection.timers,
        tr(
          'Go to the channel by itself when it starts',
          'Passa da solo al canale quando inizia',
        ),
        keywords: tr(
          'reminder notice programme',
          'promemoria avviso programma',
        ),
        build: (context) => SwitchListTile(
          key: const Key('settings-reminder-switch'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            tr(
              'Go to the channel by itself when it starts',
              'Passa da solo al canale quando inizia',
            ),
          ),
          subtitle: Text(
            tr(
              'Off: only the notice before the start, with “Watch”.',
              'Spento: solo l\'avviso prima dell\'inizio, con "Guarda".',
            ),
          ),
          value: s.reminderAutoSwitch,
          onChanged: (v) => s.reminderAutoSwitch = v,
        ),
      ),
    if (scope.reminders != null)
      SettingEntry(
        SettingsSection.timers,
        tr('Notice before the start', "Avviso prima dell'inizio"),
        keywords: tr('reminder minutes ahead', 'promemoria minuti anticipo'),
        build: (context) => DropdownMenu<int>(
          key: const Key('settings-reminder-lead'),
          label: Text(
            tr('Notice before the start', 'Avviso prima dell\'inizio'),
          ),
          width: 240,
          initialSelection: s.reminderLeadMinutes,
          onSelected: (v) {
            if (v != null) s.reminderLeadMinutes = v;
          },
          dropdownMenuEntries: [
            for (final m in AppSettings.reminderLeadChoices)
              DropdownMenuEntry(
                value: m,
                label: m == 1
                    ? tr('1 minute', '1 minuto')
                    : tr('$m minutes', '$m minuti'),
              ),
          ],
        ),
      ),
    if (scope.reminders case final r?)
      SettingEntry(
        SettingsSection.timers,
        tr('Coming reminders', 'Promemoria in arrivo'),
        keywords: tr(
          'series episodes programmes list',
          'serie puntate programmi elenco',
        ),
        heading: true,
        build: (context) => _ReminderList(r),
      ),
    // Recordings
    if (scope.recorder case final r?)
      SettingEntry(
        SettingsSection.recordings,
        tr('Recordings on this computer', 'Registrazioni su questo computer'),
        keywords: tr(
          'folder margins minutes before after free space disk',
          'cartella margini minuti prima dopo spazio libero disco',
        ),
        heading: true,
        shared: true,
        build: (context) => _RecordingSettings(settings: s, recorder: r),
      ),
    // Network
    SettingEntry(
      SettingsSection.network,
      'Buffer',
      keywords: tr(
        'interruptions stutter wait seconds',
        'interruzioni scatti attesa secondi',
      ),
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
                  ? tr(
                      'Normal (1 s, fast channel change)',
                      'Normale (1 s, cambio canale rapido)',
                    )
                  : tr(
                      '$s seconds (less stutter, more waiting)',
                      '$s secondi (meno scatti, più attesa)',
                    ),
            ),
        ],
      ),
    ),
    SettingEntry(
      SettingsSection.network,
      tr('Data saving', 'Risparmio dati'),
      keywords: tr(
        'low quality usage slow connection mobile metered hotspot 480p 720p',
        'qualità bassa consumo connessione lenta dati mobili hotspot 480p 720p',
      ),
      shared: true,
      build: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const Key('settings-data-saver'),
            contentPadding: EdgeInsets.zero,
            title: Text(DataSaver.title),
            subtitle: Text(
              tr(
                'For slow or metered lines: channels with several qualities '
                    'stop at the one you choose, among the versions of a '
                    'channel the lighter one opens, playlists and guides '
                    'update by themselves once a day at most.\n'
                    'A channel with only one quality cannot be made lighter: '
                    'the technical info says so. Recordings keep the best '
                    'quality.',
                'Per le linee lente o a consumo: i canali con più qualità si '
                    'fermano a quella che scegli, fra le versioni di un canale '
                    'si apre la più leggera, playlist e guide si aggiornano da '
                    'sole una volta al giorno al massimo.\n'
                    'Un canale con una sola qualità non si può alleggerire: lo '
                    'dicono le info tecniche. Le registrazioni restano alla '
                    'qualità migliore.',
              ),
            ),
            value: s.qualityLimit != null,
            onChanged: (on) => s.qualityLimit = on ? DataSaver.initial : null,
          ),
          if (s.qualityLimit != null) ...[
            const SizedBox(height: 8),
            DropdownMenu<int>(
              key: const Key('settings-data-saver-limit'),
              label: Text(tr('Picture quality', 'Qualità del video')),
              initialSelection: s.qualityLimit,
              onSelected: (v) {
                if (v != null) s.qualityLimit = v;
              },
              dropdownMenuEntries: [
                for (final max in DataSaver.choices)
                  DropdownMenuEntry(value: max, label: DataSaver.name(max)),
              ],
            ),
            if (s.metered != null || s.saverOnMetered)
              SwitchListTile(
                key: const Key('settings-data-saver-metered'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr('Only on metered networks', 'Solo sulle reti a consumo'),
                ),
                subtitle: Text(switch (s.metered) {
                  null => tr(
                    'This device does not say which networks are metered: '
                        'data saving stays off here',
                    'Questo dispositivo non dice quali reti sono a consumo: '
                        'qui il risparmio dati resta spento',
                  ),
                  true => tr(
                    'Mobile data, a phone\'s hotspot. The network in use is '
                        'metered',
                    'Dati mobili, hotspot del telefono. La rete in uso è a '
                        'consumo',
                  ),
                  false => tr(
                    'Mobile data, a phone\'s hotspot. The network in use is '
                        'not metered',
                    'Dati mobili, hotspot del telefono. La rete in uso non è '
                        'a consumo',
                  ),
                }),
                value: s.saverOnMetered,
                onChanged: (on) => s.saverOnMetered = on,
              ),
          ],
        ],
      ),
    ),
    SettingEntry(
      SettingsSection.network,
      tr(
        'Connection wait, proxy and User-Agent',
        'Attesa per collegarsi, proxy e User-Agent',
      ),
      keywords: tr('network timeout http', 'rete timeout http'),
      shared: true,
      build: (context) => NetworkFields(settings: s),
    ),
    if (scope.tools?.vpn case final v?)
      SettingEntry(
        SettingsSection.vpn,
        'VPN',
        keywords: tr(
          'openvpn wireguard ovpn conf country import',
          'openvpn wireguard ovpn conf paese importa',
        ),
        shared: true,
        build: (context) => VpnSection(vpn: v, library: scope.library),
      ),
    // Users
    SettingEntry(
      SettingsSection.people,
      tr('User', 'Utente'),
      keywords: tr(
        'users profile who is watching new rename delete',
        'utenti profilo chi sta guardando nuovo rinomina elimina',
      ),
      heading: true,
      shared: true,
      build: (context) => UserSection(settings: s),
    ),
    if ((scope.parental, scope.library) case (final p?, final l?))
      SettingEntry(
        SettingsSection.people,
        tr('Parental control', 'Controllo parentale'),
        keywords: tr(
          'pin block children adults groups channels blocked',
          'pin blocco bambini adulti gruppi canali bloccati',
        ),
        heading: true,
        shared: true,
        build: (context) =>
            ParentalSection(parental: p, library: l, devices: scope.devices),
      ),
    if (scope.devices case final d?)
      SettingEntry(
        SettingsSection.devices,
        tr(
          'Manage TVs and other devices',
          'Gestisci le TV e gli altri dispositivi',
        ),
        keywords: tr(
          'lg tv webos android playlists lists search network manager',
          'tv lg webos android playlist liste cerca rete manager',
        ),
        heading: true,
        shared: true,
        build: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              tr(
                'It finds by itself the TVs with Palinsestra on the home network '
                    'and manages their playlists, groups, order and channel numbers.',
                'Trova da sola le TV con Palinsestra nella rete di casa e ne '
                    'gestisce playlist, gruppi, ordine e numeri dei canali.',
              ),
            ),
            FilledButton.icon(
              key: const Key('open-devices'),
              onPressed: () => openDevicesPage(context, d),
              icon: const Icon(Icons.connected_tv),
              label: Text(
                tr('TVs and other devices…', 'TV e altri dispositivi…'),
              ),
            ),
          ],
        ),
      ),
    if (scope.devices?.installer case final installer?)
      SettingEntry(
        SettingsSection.devices,
        tr(
          'Install Palinsestra on a TV or a phone',
          'Installa Palinsestra su una TV o un telefono',
        ),
        keywords: tr(
          'install apk ipk fire tv android lg webos box usb stick qr',
          'installare apk ipk fire tv android lg webos box chiavetta qr',
        ),
        heading: true,
        shared: true,
        build: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              tr(
                'Through the home network, without USB sticks: it tells you what '
                    'to turn on on the TV and does the rest by itself.',
                'Attraverso la rete di casa, senza chiavette: ti dice che cosa '
                    'accendere sulla TV e al resto pensa da sola.',
              ),
            ),
            FilledButton.icon(
              key: const Key('settings-install'),
              onPressed: () => openInstallPage(context, installer),
              icon: const Icon(Icons.install_desktop),
              label: Text(tr('Install on a TV…', 'Installa su una TV…')),
            ),
          ],
        ),
      ),
    if (scope.remote case final r?)
      SettingEntry(
        SettingsSection.devices,
        tr(
          'Manage the playlists from another device',
          'Gestisci le playlist da un altro dispositivo',
        ),
        keywords: tr(
          'phone computer remote distance browser code link',
          'telefono computer remoto distanza browser codice collega',
        ),
        heading: true,
        shared: true,
        build: (context) => RemoteSection(remote: r),
      ),
    if (scope.sync case final x? when x.available)
      SettingEntry(
        SettingsSection.devices,
        tr(
          'Shared favourites, reminders and watched films',
          'Preferiti, promemoria e film visti in comune',
        ),
        keywords: tr(
          'server synchronise devices series resume',
          'server sincronizza dispositivi serie riprendi',
        ),
        shared: true,
        build: (context) => _SyncSetting(x),
      ),
    if (scope.tools case final x? when x.computer)
      SettingEntry(
        SettingsSection.backup,
        tr(
          'Backup, restore and WorldLiveTV channels',
          'Backup, ripristino e canali WorldLiveTV',
        ),
        keywords: tr(
          'save copy safety check world live',
          'salva copia sicurezza controlla world live',
        ),
        shared: true,
        build: (context) => ToolsSection(tools: x),
      ),
    if (s.file case final f?)
      SettingEntry(
        SettingsSection.backup,
        tr('Preferences file', 'File delle preferenze'),
        keywords: tr(
          'folder path settings.json',
          'cartella percorso settings.json',
        ),
        shared: true,
        build: (context) => SelectableText(
          tr(
            'Preferences saved in ${f.path}',
            'Preferenze salvate in ${f.path}',
          ),
        ),
      ),
    if (scope.tools case final x? when x.computer)
      SettingEntry(
        SettingsSection.updates,
        tr('Updates', 'Aggiornamenti'),
        keywords: tr(
          'new version check update',
          'versione nuova controlla aggiorna',
        ),
        shared: true,
        build: (context) => UpdateSection(updater: x.updater),
      ),
    if (scope.tools case final x? when !x.computer)
      SettingEntry(
        SettingsSection.updates,
        tr('Updates', 'Aggiornamenti'),
        keywords: tr(
          'new version update install',
          'versione nuova aggiorna installa',
        ),
        shared: true,
        build: (context) => const MobileUpdateInfo(),
      ),
    if (scope.tools?.addon case final a?)
      SettingEntry(
        SettingsSection.updates,
        tr('WorldLiveTV add-on', 'Addon WorldLiveTV'),
        keywords: tr(
          'version update previous hotfix world live channels',
          'versione aggiorna precedente hotfix world live canali',
        ),
        shared: true,
        build: (context) => AddonSection(addon: a),
      ),
  ];
}

class _ChannelSortMenu extends StatelessWidget {
  const _ChannelSortMenu(this.settings);

  final AppSettings settings;

  static Map<ChannelSort, String> get _sorts => {
    ChannelSort.playlist: tr('Playlist order', 'Ordine della playlist'),
    ChannelSort.name: tr('Alphabetical (A-Z)', 'Alfabetico (A-Z)'),
    ChannelSort.number: tr('By channel number', 'Per numero di canale'),
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DropdownMenu<ChannelSort>(
        key: const Key('settings-sort'),
        label: Text(tr('Sorting', 'Ordinamento')),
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
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          tr(
            'It changes only the view: the playlist and your custom order '
                'stay as they were.',
            'Cambia solo la vista: la playlist e il tuo ordine '
                'personalizzato restano com\'erano.',
          ),
        ),
      ),
    ],
  );
}

/// Reminders and series, with the button to remove them.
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
          title: Text(
            tr('${x.title} (all episodes)', '${x.title} (tutte le puntate)'),
          ),
          subtitle: Text(x.channelName),
          trailing: IconButton(
            tooltip: tr(
              'Remove all the episodes of ${x.title}',
              'Togli tutte le puntate di ${x.title}',
            ),
            icon: const Icon(Icons.delete_outline),
            onPressed: () => r.removeSeries(x),
          ),
        ),
      if (r.upcoming.isEmpty && r.series.isEmpty)
        Text(
          tr(
            'None. They are added from the guide: open a programme yet to '
                'start and choose “Reminder”.',
            'Nessuno. Si aggiungono dalla guida: apri un programma che '
                'deve ancora iniziare e scegli "Promemoria".',
          ),
        )
      else
        for (final x in r.upcoming)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: r.conflictsWith(x).isEmpty
                ? const Icon(Icons.notifications_none)
                : Icon(
                    Icons.warning_amber,
                    semanticLabel: tr('Overlapping', 'In sovrapposizione'),
                  ),
            title: Text(
              x.title.isEmpty ? tr('(untitled)', '(senza titolo)') : x.title,
            ),
            subtitle: Text(
              [
                '${x.channelName} · ${_when(x.start)}',
                for (final c in r.conflictsWith(x))
                  tr(
                    'Overlaps with ${c.title} (${c.channelName})',
                    'Si sovrappone a ${c.title} (${c.channelName})',
                  ),
              ].join('\n'),
            ),
            trailing: IconButton(
              tooltip: tr(
                'Remove the reminder of ${x.title}',
                'Togli il promemoria di ${x.title}',
              ),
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
        title: Text(
          tr(
            'Shared favourites, reminders and watched films',
            'Preferiti, promemoria e film visti in comune',
          ),
        ),
        subtitle: Text(
          tr(
            'The same on all devices that use the same server addresses. Only '
                'for what comes from the server; watched films count for the first '
                'user of this app.',
            'Uguali su tutti i dispositivi che usano gli stessi '
                'indirizzi del server. Solo per ciò che arriva dal server; i '
                'film visti valgono per il primo utente di questa app.',
          ),
        ),
        value: s.enabled,
        onChanged: (v) => s.enabled = v,
      ),
      if (s.status case final text?)
        Semantics(liveRegion: true, child: Text(text)),
    ],
  );
}

/// Preferred language among those offered, or none ([none]).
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

/// Folder, space to leave free and extra minutes.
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
        ? tr('Nothing', 'Niente')
        : n == 1
        ? tr('1 minute', '1 minuto')
        : tr('$n minutes', '$n minuti');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Text(
          settings.recordingsDir ?? recorder.standardDirectory,
          key: const Key('settings-recordings-dir'),
        ),
        // On phones and TVs the system decides the folder.
        if (!AppFolders.mobile)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final dir = await getDirectoryPath(
                    confirmButtonText: tr('Record here', 'Registra qui'),
                  );
                  if (dir != null) settings.recordingsDir = dir;
                },
                icon: const Icon(Icons.folder_open),
                label: Text(tr('Change folder…', 'Cambia cartella…')),
              ),
              if (settings.recordingsDir != null)
                TextButton(
                  onPressed: () => settings.recordingsDir = null,
                  child: Text(
                    tr(
                      'Back to the Videos folder',
                      'Torna alla cartella Video',
                    ),
                  ),
                ),
            ],
          ),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          children: [
            _menu(
              const Key('settings-margin-before'),
              tr('Start earlier', 'Comincia prima'),
              settings.marginBefore,
              const [0, 1, 2, 5, 10],
              minutes,
              (v) => settings.marginBefore = v,
            ),
            _menu(
              const Key('settings-margin-after'),
              tr('Finish later', 'Finisci dopo'),
              settings.marginAfter,
              const [0, 5, 10, 15, 30, 60],
              minutes,
              (v) => settings.marginAfter = v,
            ),
            _menu(
              const Key('settings-min-free'),
              tr('Space to leave free', 'Spazio da lasciare libero'),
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

/// How many seconds the channel bar stays. Buttons and not a slider: they also
/// suit the remote control.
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
          Text(
            tr(
              'How long the channel bar (OSD) stays',
              'Durata della barra del canale (OSD)',
            ),
          ),
          Row(
            children: [
              IconButton(
                key: const Key('settings-infobar-minus'),
                tooltip: tr('One second less', 'Un secondo in meno'),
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
                        ? tr('Always visible', 'Sempre visibile')
                        : now == 1
                        ? tr('1 second', '1 secondo')
                        : tr('$now seconds', '$now secondi'),
                    key: const Key('settings-infobar'),
                  ),
                ),
              ),
              IconButton(
                key: const Key('settings-infobar-plus'),
                tooltip: tr('One second more', 'Un secondo in più'),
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
            title: Text(tr('Always visible', 'Sempre visibile')),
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
