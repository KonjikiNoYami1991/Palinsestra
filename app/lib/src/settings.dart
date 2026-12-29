// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';

import 'audio_output.dart';
import 'device_class.dart';
import 'key_bindings.dart';
import 'library_controller.dart';
import 'local_recorder.dart';
import 'media_library.dart';
import 'pip_layout.dart';
import 'playback.dart';
import 'sleep_timer.dart';
import 'tracks.dart';

/// Quando usare comandi grandi, adatti alle dita, sui computer.
enum TouchUi {
  auto('Automatica'),
  always('Sempre'),
  never('Mai');

  const TouchUi(this.label);

  final String label;
}

/// Interfaccia da divano: video a tutto schermo e tutto col telecomando.
enum TvUi {
  auto('Automatica'),
  always('Sempre'),
  never('Mai');

  const TvUi(this.label);

  final String label;
}

/// Una persona che usa questa copia dell'app.
typedef AppUser = ({String id, String name});

/// Preferenze dell'interfaccia (tema, ordinamento, timer), salvate in un
/// piccolo file JSON nella cartella dei dati. Niente credenziali né dati
/// delle playlist: quelli stanno nel portachiavi e negli archivi.
///
/// Quelle legate al computer ([generalKeys]) valgono per tutti; le altre sono
/// dell'utente attivo. Nel file le preferenze dell'utente principale restano
/// al primo livello, come prima degli utenti; quelle degli altri stanno in
/// `users`.
class AppSettings extends ChangeNotifier {
  AppSettings({
    this._themeMode = ThemeMode.dark,
    this._channelSort = ChannelSort.playlist,
    this._sleepAction = SleepAction.stopPlayback,
    this._resumeLastChannel = false,
    this._lastChannel,
    this._reminderAutoSwitch = false,
    this._reminderLeadMinutes = 2,
    this._hardwareDecoding = true,
    this._audioLanguage,
    this._deinterlace = false,
    this._infoBarSeconds = defaultInfoBarSeconds,
    this._wheelZaps = false,
    this._officialPlayers = const {},
    this._showGroups = true,
    this._showChannels = true,
    this._touchGestures = true,
    this._touchUi = TouchUi.auto,
    this._tvUi = TvUi.auto,
    this._bufferSeconds = 1,
    this._proxy,
    this._networkTimeout = 30,
    this._userAgent,
    this._lowQuality = false,
    this._checkUpdates = true,
    this._multiviewLayout,
    this._recordingsDir,
    this._minFreeGb = 5,
    this._marginBefore = 2,
    this._marginAfter = 10,
    this._timeshiftMb = defaultTimeshiftMb,
    List<String?> multiviewChannels = const [],
    this._stillWatchingHours = 0,
    List<String> recentSearches = const [],
    Map<String, List<String>> groupOrder = const {},
    Set<String> closedGroups = const {},
    Map<String, int> channelNumbers = const {},
    Map<AppAction, List<LogicalKeyboardKey>> keyBindings = const {},
    this._volumeNormalization = false,
    this._audioOutput = AudioOutput.auto,
    this._audioPassthrough = false,
    this._infoBarAnywhere = false,
    this._infoBarStays = false,
    this._pipCorner = PipCorner.topRight,
    this._pipSize = PipSize.medium,
    this._subtitleLanguage,
    this.file,
  }) : _multiviewChannels = List.of(multiviewChannels),
       _recentSearches = List.of(recentSearches),
       _groupOrder = {
         for (final e in groupOrder.entries) e.key: List.of(e.value),
       },
       _closedGroups = {...closedGroups},
       _channelNumbers = Map.of(channelNumbers),
       _keys = {
         for (final MapEntry(:key, :value) in keyBindings.entries)
           key: List.of(value),
       };

  /// Legge [file]; se manca o è illeggibile si parte dai predefiniti (un
  /// file rovinato non deve mai impedire l'avvio).
  static Future<AppSettings> load(File file) async {
    Map<String, Object?> data = const {};
    try {
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, Object?>) data = decoded;
      }
    } on Object {
      // Predefiniti.
    }
    return AppSettings._parse(data, file).._loadUsers(data);
  }

  static AppSettings _parse(Map<String, Object?> data, File? file) {
    T pick<T extends Enum>(List<T> values, String key, T fallback) =>
        values.where((v) => v.name == data[key]).firstOrNull ?? fallback;
    return AppSettings(
      themeMode: pick(ThemeMode.values, 'themeMode', ThemeMode.dark),
      channelSort: pick(
        ChannelSort.values,
        'channelSort',
        ChannelSort.playlist,
      ),
      sleepAction: pick(
        SleepAction.values,
        'sleepAction',
        SleepAction.stopPlayback,
      ),
      resumeLastChannel: data['resumeLastChannel'] == true,
      reminderAutoSwitch: data['reminderAutoSwitch'] == true,
      hardwareDecoding: data['hardwareDecoding'] != false,
      audioLanguage: _language(data['audioLanguage']),
      deinterlace: data['deinterlace'] == true,
      wheelZaps: data['wheelZaps'] == true,
      officialPlayers: {
        for (final s in data['officialPlayers'] as List? ?? const []) '$s',
      },
      showGroups: data['showGroups'] != false,
      showChannels: data['showChannels'] != false,
      touchGestures: data['touchGestures'] != false,
      touchUi: pick(TouchUi.values, 'touchUi', TouchUi.auto),
      tvUi: pick(TvUi.values, 'tvUi', TvUi.auto),
      bufferSeconds: switch (data['bufferSeconds']) {
        final int v when bufferChoices.contains(v) => v,
        _ => 1,
      },
      lowQuality: data['lowQuality'] == true,
      checkUpdates: data['checkUpdates'] != false,
      proxy: switch (data['proxy']) {
        final String v => _proxyOrNull(v),
        _ => null,
      },
      networkTimeout: switch (data['networkTimeout']) {
        final int v when networkTimeoutChoices.contains(v) => v,
        _ => 30,
      },
      userAgent: switch (data['userAgent']) {
        final String v when validUserAgent(v) => v,
        _ => null,
      },
      recordingsDir: switch (data['recordingsDir']) {
        final String v when Directory(v).isAbsolute => v,
        _ => null,
      },
      minFreeGb: _within(data['minFreeGb'], 1, 100000, 5),
      marginBefore: _within(data['marginBefore'], 0, 60, 2),
      marginAfter: _within(data['marginAfter'], 0, 180, 10),
      timeshiftMb: switch (data['timeshiftMb']) {
        final int v when timeshiftChoices.contains(v) => v,
        _ => defaultTimeshiftMb,
      },
      multiviewLayout: switch (data['multiviewLayout']) {
        final String v => v,
        _ => null,
      },
      multiviewChannels: switch (data['multiviewChannels']) {
        final List<Object?> l => [
          for (final k in l.take(4)) k is String ? k : null,
        ],
        _ => const [],
      },
      keyBindings: switch (data['keyBindings']) {
        final Map<String, Object?> m => {
          for (final MapEntry(:key, :value) in m.entries)
            if (AppAction.values.where((a) => a.name == key).firstOrNull
                case final action?)
              if (value case final List<Object?> ids)
                action: [
                  for (final id in ids)
                    if (id is int)
                      LogicalKeyboardKey.findKeyByKeyId(id) ??
                          LogicalKeyboardKey(id),
                ],
        },
        _ => const {},
      },
      groupOrder: switch (data['groupOrder']) {
        final Map<String, Object?> m => {
          for (final MapEntry(:key, :value) in m.entries)
            if (value is List<Object?>) key: value.whereType<String>().toList(),
        },
        _ => const {},
      },
      closedGroups: switch (data['closedGroups']) {
        final List<Object?> l => l.whereType<String>().toSet(),
        _ => const {},
      },
      channelNumbers: switch (data['channelNumbers']) {
        final Map<String, Object?> m => {
          for (final MapEntry(:key, :value) in m.entries)
            if (value is int && value > 0) key: value,
        },
        _ => const {},
      },
      recentSearches: switch (data['recentSearches']) {
        final List<Object?> l => [
          for (final q in l.take(maxRecentSearches))
            if (q is String && q.trim().isNotEmpty) q,
        ],
        _ => const [],
      },
      stillWatchingHours: switch (data['stillWatchingHours']) {
        final int v when stillWatchingChoices.contains(v) => v,
        _ => 0,
      },
      reminderLeadMinutes: switch (data['reminderLeadMinutes']) {
        final int v when reminderLeadChoices.contains(v) => v,
        _ => 2,
      },
      infoBarSeconds: switch (data['infoBarSeconds']) {
        final int v when v >= 0 && v <= maxInfoBarSeconds => v,
        _ => 5,
      },
      volumeNormalization: data['volumeNormalization'] == true,
      audioOutput: pick(AudioOutput.values, 'audioOutput', AudioOutput.auto),
      audioPassthrough: data['audioPassthrough'] == true,
      infoBarAnywhere: data['infoBarAnywhere'] == true,
      infoBarStays: data['infoBarStays'] == true,
      pipCorner: pick(PipCorner.values, 'pipCorner', PipCorner.topRight),
      pipSize: pick(PipSize.values, 'pipSize', PipSize.medium),
      subtitleLanguage: _language(data['subtitleLanguage']),
      lastChannel: switch (data['lastChannel']) {
        final String v => v,
        _ => null,
      },
      file: file,
    );
  }

  static int _within(Object? v, int min, int max, int fallback) =>
      v is int && v >= min && v <= max ? v : fallback;

  /// Preferenze generali: dipendono dal computer, non da chi guarda.
  static const generalKeys = {
    'hardwareDecoding',
    'bufferSeconds',
    'lowQuality',
    'checkUpdates',
    'proxy',
    'networkTimeout',
    'userAgent',
    'deinterlace',
    'audioOutput',
    'audioPassthrough',
    'recordingsDir',
    'minFreeGb',
    'marginBefore',
    'marginAfter',
    'timeshiftMb',
  };

  static const mainUserId = 'main';
  static const _mainUserName = 'Principale';

  final List<AppUser> _users = [(id: mainUserId, name: _mainUserName)];
  String _active = mainUserId;

  /// Preferenze degli utenti non attivi, come nel file.
  final _others = <String, Map<String, Object?>>{};

  List<AppUser> get users => List.unmodifiable(_users);
  AppUser get user => _users.firstWhere((u) => u.id == _active);

  void _loadUsers(Map<String, Object?> data) {
    if (data['mainUserName'] case final String name when name.isNotEmpty) {
      _users[0] = (id: mainUserId, name: name);
    }
    if (data['users'] case final List<Object?> list) {
      for (final u in list) {
        if (u
            case {
              'id': final String id,
              'name': final String name,
              'settings': final Map<String, Object?> prefs,
            }
            when id != mainUserId && !_others.containsKey(id)) {
          _users.add((id: id, name: name));
          _others[id] = prefs;
        }
      }
    }
    final active = data['activeUser'];
    if (active is String && _others.containsKey(active)) {
      _others[mainUserId] = _personal();
      _active = active;
      _takePersonal(_others.remove(active)!);
    }
  }

  bool _nameTaken(String name, {String? except}) => _users.any(
    (u) => u.id != except && u.name.toLowerCase() == name.toLowerCase(),
  );

  /// Nuovo utente, con le preferenze di partenza, che diventa quello attivo.
  /// `null` se il nome c'è già.
  AppUser? addUser(String name) {
    if (_nameTaken(name)) return null;
    final u = (id: 'u${DateTime.now().microsecondsSinceEpoch}', name: name);
    _users.add(u);
    _others[u.id] = const {};
    switchUser(u.id);
    return u;
  }

  /// `false` se il nome è già di un altro.
  bool renameUser(String id, String name) {
    final i = _users.indexWhere((u) => u.id == id);
    if (i < 0 || _nameTaken(name, except: id)) return false;
    _set(() => _users[i] = (id: id, name: name), _users[i].name != name);
    return true;
  }

  /// Elimina un utente e le sue preferenze (mai il principale).
  void removeUser(String id) {
    if (id == mainUserId || !_users.any((u) => u.id == id)) return;
    if (id == _active) switchUser(mainUserId);
    _set(() {
      _users.removeWhere((u) => u.id == id);
      _others.remove(id);
    }, true);
  }

  void switchUser(String id) => _set(() {
    _others[_active] = _personal();
    _active = id;
    _takePersonal(_others.remove(id)!);
  }, id != _active && _others.containsKey(id));

  Map<String, Object?> _personal() =>
      _preferences()..removeWhere((k, _) => generalKeys.contains(k));

  /// Copia le preferenze personali di [data], con gli stessi controlli della
  /// lettura dal file.
  void _takePersonal(Map<String, Object?> data) {
    final p = AppSettings._parse(data, null);
    _themeMode = p._themeMode;
    _channelSort = p._channelSort;
    _sleepAction = p._sleepAction;
    _resumeLastChannel = p._resumeLastChannel;
    _lastChannel = p._lastChannel;
    _reminderAutoSwitch = p._reminderAutoSwitch;
    _reminderLeadMinutes = p._reminderLeadMinutes;
    _audioLanguage = p._audioLanguage;
    _subtitleLanguage = p._subtitleLanguage;
    _infoBarSeconds = p._infoBarSeconds;
    _wheelZaps = p._wheelZaps;
    _officialPlayers = p._officialPlayers;
    _showGroups = p._showGroups;
    _showChannels = p._showChannels;
    _touchGestures = p._touchGestures;
    _touchUi = p._touchUi;
    _tvUi = p._tvUi;
    _multiviewLayout = p._multiviewLayout;
    _multiviewChannels
      ..clear()
      ..addAll(p._multiviewChannels);
    _stillWatchingHours = p._stillWatchingHours;
    _recentSearches
      ..clear()
      ..addAll(p._recentSearches);
    _groupOrder = p._groupOrder;
    _closedGroups = p._closedGroups;
    _channelNumbers = p._channelNumbers;
    _keys
      ..clear()
      ..addAll(p._keys);
    _volumeNormalization = p._volumeNormalization;
    _infoBarAnywhere = p._infoBarAnywhere;
    _infoBarStays = p._infoBarStays;
    _pipCorner = p._pipCorner;
    _pipSize = p._pipSize;
    p.dispose();
  }

  /// Solo le lingue proposte: un valore strano nel file vale "nessuna".
  static String? _language(Object? v) =>
      preferableLanguages.any((p) => p.$1 == v) ? v! as String : null;

  /// Dove si salvano (`null`: solo in memoria, come nei test).
  final File? file;

  ThemeMode _themeMode;
  ChannelSort _channelSort;
  SleepAction _sleepAction;
  bool _resumeLastChannel;
  bool _reminderAutoSwitch;
  bool _hardwareDecoding;
  String? _audioLanguage;
  bool _deinterlace;
  int _infoBarSeconds;
  int _reminderLeadMinutes;
  bool _wheelZaps;
  Set<String> _officialPlayers;
  bool _showGroups;
  bool _showChannels;
  bool _touchGestures;
  TouchUi _touchUi;
  TvUi _tvUi;
  int _bufferSeconds;
  String? _proxy;
  int _networkTimeout;
  String? _userAgent;
  bool _lowQuality;
  bool _checkUpdates;
  String? _recordingsDir;
  int _minFreeGb;
  int _marginBefore;
  int _marginAfter;
  int _timeshiftMb;
  String? _multiviewLayout;
  final List<String?> _multiviewChannels;
  int _stillWatchingHours;
  final List<String> _recentSearches;
  Map<String, List<String>> _groupOrder;

  /// Ordine personalizzato dei gruppi (vedi `LibraryController.groupOrder`).
  Map<String, List<String>> get groupOrder => Map.unmodifiable(_groupOrder);
  set groupOrder(Map<String, List<String>> v) {
    if (_sameOrder(v, _groupOrder)) return;
    _set(
      () => _groupOrder = {for (final e in v.entries) e.key: List.of(e.value)},
      true,
    );
  }

  /// Playlist e gruppi chiusi (vedi `LibraryController.closedGroups`).
  Set<String> _closedGroups;
  Set<String> get closedGroups => Set.unmodifiable(_closedGroups);
  set closedGroups(Set<String> v) =>
      _set(() => _closedGroups = {...v}, !setEquals(v, _closedGroups));

  /// Numeri dati ai canali (vedi `LibraryController.numbers`).
  Map<String, int> _channelNumbers;
  Map<String, int> get channelNumbers => Map.unmodifiable(_channelNumbers);
  set channelNumbers(Map<String, int> v) {
    if (mapEquals(v, _channelNumbers)) return;
    _set(() => _channelNumbers = Map.of(v), true);
  }

  static bool _sameOrder(
    Map<String, List<String>> a,
    Map<String, List<String>> b,
  ) => jsonEncode(a) == jsonEncode(b);

  /// Solo le azioni con tasti diversi dai predefiniti.
  final Map<AppAction, List<LogicalKeyboardKey>> _keys;
  bool _volumeNormalization;
  AudioOutput _audioOutput;
  bool _audioPassthrough;
  bool _infoBarAnywhere;
  bool _infoBarStays;
  PipCorner _pipCorner;
  PipSize _pipSize;
  String? _subtitleLanguage;
  String? _lastChannel;
  Future<void> _saving = Future.value();

  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode v) => _set(() => _themeMode = v, _themeMode != v);

  /// Ordinamento della lista canali ricordato tra un avvio e l'altro.
  ChannelSort get channelSort => _channelSort;
  set channelSort(ChannelSort v) =>
      _set(() => _channelSort = v, _channelSort != v);

  /// Cosa fa il timer di spegnimento alla fine.
  SleepAction get sleepAction => _sleepAction;
  set sleepAction(SleepAction v) =>
      _set(() => _sleepAction = v, _sleepAction != v);

  /// All'avvio riprende l'ultimo canale guardato.
  bool get resumeLastChannel => _resumeLastChannel;
  set resumeLastChannel(bool v) =>
      _set(() => _resumeLastChannel = v, _resumeLastChannel != v);

  /// All'inizio di un programma con promemoria passa da solo al suo canale
  /// (solo se scelto: di base resta l'avviso).
  bool get reminderAutoSwitch => _reminderAutoSwitch;
  set reminderAutoSwitch(bool v) =>
      _set(() => _reminderAutoSwitch = v, _reminderAutoSwitch != v);

  /// Decodifica hardware automatica; spenta = solo software.
  bool get hardwareDecoding => _hardwareDecoding;
  set hardwareDecoding(bool v) =>
      _set(() => _hardwareDecoding = v, _hardwareDecoding != v);

  /// Ultima disposizione del multiview (nome) e canali dei riquadri
  /// (`ChannelKey.value`, `null` per un riquadro vuoto).
  String? get multiviewLayout => _multiviewLayout;
  List<String?> get multiviewChannels => List.unmodifiable(_multiviewChannels);

  void saveMultiview(String layout, List<String?> channels) => _set(() {
    _multiviewLayout = layout;
    _multiviewChannels
      ..clear()
      ..addAll(channels);
  }, true);

  /// Secondi di flusso tenuti pronti (1 = predefinito di libmpv).
  /// Proxy HTTP `host:porta` per playlist, guide e canali.
  String? get proxy => _proxy;
  set proxy(String? v) => _set(() => _proxy = v, _proxy != v);

  /// Secondi di attesa per collegarsi.
  static const networkTimeoutChoices = [10, 30, 60, 120];
  int get networkTimeout => _networkTimeout;
  set networkTimeout(int v) =>
      _set(() => _networkTimeout = v, _networkTimeout != v);

  /// Come si presenta l'app ai server (`null` = Palinsestra).
  String? get userAgent => _userAgent;
  set userAgent(String? v) => _set(() => _userAgent = v, _userAgent != v);

  /// Solo caratteri che possono stare in un'intestazione HTTP.
  static bool validUserAgent(String v) =>
      v.length <= 300 && RegExp(r'^[\x20-\x7e]+$').hasMatch(v);

  static String? _proxyOrNull(String v) {
    try {
      return NetworkOptions.parseProxy(v);
    } on FormatException {
      return null;
    }
  }

  NetworkOptions get network => NetworkOptions(
    proxy: _proxy,
    timeout: Duration(seconds: _networkTimeout),
    userAgent: _userAgent ?? NetworkOptions.defaultUserAgent,
  );

  static const bufferChoices = [1, 5, 15, 30];
  int get bufferSeconds => _bufferSeconds;
  set bufferSeconds(int v) =>
      _set(() => _bufferSeconds = v, _bufferSeconds != v);

  /// Cartella delle registrazioni (`null` = Video › Palinsestra).
  String? get recordingsDir => _recordingsDir;
  set recordingsDir(String? v) =>
      _set(() => _recordingsDir = v, _recordingsDir != v);

  /// GB da lasciare sempre liberi.
  int get minFreeGb => _minFreeGb;
  set minFreeGb(int v) => _set(() => _minFreeGb = v, _minFreeGb != v);

  /// Minuti in più prima e dopo ogni registrazione.
  int get marginBefore => _marginBefore;
  set marginBefore(int v) => _set(() => _marginBefore = v, _marginBefore != v);
  int get marginAfter => _marginAfter;
  set marginAfter(int v) => _set(() => _marginAfter = v, _marginAfter != v);

  /// Memoria per pausa e riavvolgimento della diretta, in MB.
  static const timeshiftChoices = [128, 512, 1024, 2048, 4096];
  int get timeshiftMb => _timeshiftMb;
  set timeshiftMb(int v) => _set(() => _timeshiftMb = v, _timeshiftMb != v);

  /// Controlla da sola se c'è una versione nuova dell'app.
  bool get checkUpdates => _checkUpdates;
  set checkUpdates(bool v) => _set(() => _checkUpdates = v, _checkUpdates != v);

  /// Qualità minima nei flussi a più varianti (risparmio di dati).
  bool get lowQuality => _lowQuality;
  set lowQuality(bool v) => _set(() => _lowQuality = v, _lowQuality != v);

  /// L'utente sa che i canali di [service] si guardano col lettore ufficiale,
  /// con le sue condizioni: si chiede una volta sola.
  bool acceptsOfficial(OfficialService service) =>
      _officialPlayers.contains(service.name);
  void acceptOfficial(OfficialService service) => _set(
    () => _officialPlayers = {..._officialPlayers, service.name},
    !acceptsOfficial(service),
  );

  /// Rotella del mouse sul video: cambia canale invece del volume.
  bool get wheelZaps => _wheelZaps;
  set wheelZaps(bool v) => _set(() => _wheelZaps = v, _wheelZaps != v);

  /// Colonna dei gruppi visibile (finestre larghe).
  bool get showGroups => _showGroups;
  set showGroups(bool v) => _set(() => _showGroups = v, _showGroups != v);

  /// Colonna dei canali visibile (non vale sul telefono, dove i canali stanno
  /// sotto il video).
  bool get showChannels => _showChannels;
  set showChannels(bool v) => _set(() => _showChannels = v, _showChannels != v);

  /// Gesti col dito sul video: volume, luminosità, canali, tempo.
  bool get touchGestures => _touchGestures;
  set touchGestures(bool v) =>
      _set(() => _touchGestures = v, _touchGestures != v);

  /// Comandi grandi, adatti alle dita (computer con lo schermo tattile).
  TouchUi get touchUi => _touchUi;
  set touchUi(TouchUi v) => _set(() => _touchUi = v, _touchUi != v);

  /// Interfaccia per la TV (telecomando).
  TvUi get tvUi => _tvUi;
  set tvUi(TvUi v) => _set(() => _tvUi = v, _tvUi != v);

  /// Permanenza della barra del canale: quella di partenza e la più lunga.
  static const defaultInfoBarSeconds = 5;
  static const maxInfoBarSeconds = 60;

  /// Anticipo dell'avviso dei promemoria, in minuti.
  static const reminderLeadChoices = [1, 2, 5, 10, 15];
  int get reminderLeadMinutes => _reminderLeadMinutes;
  set reminderLeadMinutes(int v) =>
      _set(() => _reminderLeadMinutes = v, _reminderLeadMinutes != v);

  /// Secondi di visibilità della barra informazioni senza movimenti.
  /// 0 = sempre visibile.
  int get infoBarSeconds => _infoBarSeconds;
  set infoBarSeconds(int v) =>
      _set(() => _infoBarSeconds = v, _infoBarSeconds != v);

  /// La barra compare ovunque si muova il mouse, non solo vicino ai bordi.
  bool get infoBarAnywhere => _infoBarAnywhere;
  set infoBarAnywhere(bool v) =>
      _set(() => _infoBarAnywhere = v, _infoBarAnywhere != v);

  /// Allontanato il mouse, resta per tutti i secondi scelti invece di sparire
  /// quasi subito.
  bool get infoBarStays => _infoBarStays;
  set infoBarStays(bool v) => _set(() => _infoBarStays = v, _infoBarStays != v);

  /// Angolo e misura dei riquadri con gli altri canali.
  PipCorner get pipCorner => _pipCorner;
  set pipCorner(PipCorner v) => _set(() => _pipCorner = v, _pipCorner != v);
  PipSize get pipSize => _pipSize;
  set pipSize(PipSize v) => _set(() => _pipSize = v, _pipSize != v);

  /// Su quante casse far uscire l'audio.
  AudioOutput get audioOutput => _audioOutput;
  set audioOutput(AudioOutput v) =>
      _set(() => _audioOutput = v, _audioOutput != v);

  /// Dolby Digital e DTS compressi, al sintoamplificatore.
  bool get audioPassthrough => _audioPassthrough;
  set audioPassthrough(bool v) =>
      _set(() => _audioPassthrough = v, _audioPassthrough != v);

  /// Secondi della barra (`null` = sempre visibile).
  Duration? get _infoBarTimeout =>
      _infoBarSeconds == 0 ? null : Duration(seconds: _infoBarSeconds);

  /// Tasti dell'azione [a] (personalizzati o predefiniti).
  ///
  /// Un tasto scelto dall'utente vince sui predefiniti delle altre azioni
  /// (anche di quelle arrivate con una versione successiva).
  List<LogicalKeyboardKey> keysOf(AppAction a) {
    if (_keys[a] case final own?) return List.unmodifiable(own);
    final taken = {for (final keys in _keys.values) ...keys};
    return List.unmodifiable(
      defaultKeyBindings[a]!.where((k) => !taken.contains(k)),
    );
  }

  /// Azione legata al tasto [k], se c'è.
  AppAction? actionOf(LogicalKeyboardKey k) =>
      AppAction.values.where((a) => keysOf(a).contains(k)).firstOrNull;

  bool get customKeys => _keys.isNotEmpty;

  /// Lega [k] ad [a]. Se il tasto era di un'altra azione glielo toglie e
  /// la restituisce (per dirlo a chi l'ha scelto): niente conflitti.
  /// Errore per i tasti riservati (cifre, Invio, Esc, frecce…).
  AppAction? bindKey(AppAction a, LogicalKeyboardKey k) {
    if (isReservedKey(k)) {
      throw ArgumentError.value(k, 'k', 'tasto riservato');
    }
    final previous = actionOf(k);
    if (previous == a) return null;
    _set(() {
      if (previous != null) {
        _setKeys(previous, [...keysOf(previous)]..remove(k));
      }
      _setKeys(a, [...keysOf(a), k]);
    }, true);
    return previous;
  }

  void unbindKey(AppAction a, LogicalKeyboardKey k) {
    if (!keysOf(a).contains(k)) return;
    _set(() => _setKeys(a, [...keysOf(a)]..remove(k)), true);
  }

  /// Torna ai tasti predefiniti per tutte le azioni.
  void resetKeys() => _set(_keys.clear, _keys.isNotEmpty);

  void _setKeys(AppAction a, List<LogicalKeyboardKey> keys) {
    final defaults = defaultKeyBindings[a]!;
    final same =
        keys.length == defaults.length && keys.every(defaults.contains);
    same ? _keys.remove(a) : _keys[a] = keys;
  }

  static const maxRecentSearches = 8;

  /// Ricerche da cui si è guardato un canale, la più recente prima.
  List<String> get recentSearches => List.unmodifiable(_recentSearches);

  void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    if (_recentSearches.firstOrNull == q) return;
    _set(() {
      _recentSearches
        ..removeWhere((r) => r.toLowerCase() == q.toLowerCase())
        ..insert(0, q);
      if (_recentSearches.length > maxRecentSearches) {
        _recentSearches.removeRange(maxRecentSearches, _recentSearches.length);
      }
    }, true);
  }

  void clearRecentSearches() =>
      _set(_recentSearches.clear, _recentSearches.isNotEmpty);

  /// Ore proposte per "Stai ancora guardando?" (0 = mai).
  static const stillWatchingChoices = [0, 2, 3, 4, 6];

  /// Ore senza tasti né mouse prima di chiedere se c'è ancora qualcuno.
  int get stillWatchingHours => _stillWatchingHours;
  set stillWatchingHours(int v) =>
      _set(() => _stillWatchingHours = v, _stillWatchingHours != v);

  Duration? get _stillWatching =>
      _stillWatchingHours == 0 ? null : Duration(hours: _stillWatchingHours);

  /// Deinterlacciamento sempre acceso (di base spento: costa calcolo e
  /// la maggior parte dei flussi IPTV è già progressiva).
  bool get deinterlace => _deinterlace;
  set deinterlace(bool v) => _set(() => _deinterlace = v, _deinterlace != v);

  /// Volume livellato tra programmi e pubblicità.
  bool get volumeNormalization => _volumeNormalization;
  set volumeNormalization(bool v) =>
      _set(() => _volumeNormalization = v, _volumeNormalization != v);

  /// Lingua audio preferita (ISO 639-2); `null` = quella del flusso.
  String? get audioLanguage => _audioLanguage;
  set audioLanguage(String? v) =>
      _set(() => _audioLanguage = v, _audioLanguage != v);

  /// Lingua dei sottotitoli da accendere da soli; `null` = spenti (salvo
  /// quelli che il flusso segna come obbligatori).
  String? get subtitleLanguage => _subtitleLanguage;
  set subtitleLanguage(String? v) =>
      _set(() => _subtitleLanguage = v, _subtitleLanguage != v);

  /// Chiave dell'ultimo canale guardato (`ChannelKey.value`): solo
  /// l'identità del canale, mai il suo indirizzo.
  String? get lastChannel => _lastChannel;
  set lastChannel(String? v) => _set(() => _lastChannel = v, _lastChannel != v);

  void _set(void Function() change, bool changed) {
    if (!changed) return;
    change();
    notifyListeners();
    _saving = _saving.then((_) => _save());
  }

  Map<String, Object?> toJson() {
    final current = _preferences();
    return {
      if (_active == mainUserId)
        ...current
      else ...{
        ...?_others[mainUserId],
        for (final k in generalKeys) k: current[k],
        'activeUser': _active,
      },
      if (_users.first.name != _mainUserName) 'mainUserName': _users.first.name,
      if (_users.length > 1)
        'users': [
          for (final u in _users.skip(1))
            {
              'id': u.id,
              'name': u.name,
              'settings': u.id == _active ? _personal() : _others[u.id],
            },
        ],
    };
  }

  Map<String, Object?> _preferences() => {
    'themeMode': _themeMode.name,
    'channelSort': _channelSort.name,
    'sleepAction': _sleepAction.name,
    'resumeLastChannel': _resumeLastChannel,
    'reminderAutoSwitch': _reminderAutoSwitch,
    'hardwareDecoding': _hardwareDecoding,
    'audioLanguage': ?_audioLanguage,
    'deinterlace': _deinterlace,
    'infoBarSeconds': _infoBarSeconds,
    'reminderLeadMinutes': _reminderLeadMinutes,
    'wheelZaps': _wheelZaps,
    if (_officialPlayers.isNotEmpty) 'officialPlayers': [..._officialPlayers],
    'showGroups': _showGroups,
    'showChannels': _showChannels,
    'touchGestures': _touchGestures,
    'touchUi': _touchUi.name,
    'tvUi': _tvUi.name,
    'bufferSeconds': _bufferSeconds,
    'proxy': ?_proxy,
    'networkTimeout': _networkTimeout,
    'userAgent': ?_userAgent,
    'lowQuality': _lowQuality,
    'checkUpdates': _checkUpdates,
    'recordingsDir': ?_recordingsDir,
    'minFreeGb': _minFreeGb,
    'marginBefore': _marginBefore,
    'marginAfter': _marginAfter,
    'timeshiftMb': _timeshiftMb,
    'multiviewLayout': ?_multiviewLayout,
    if (_multiviewChannels.isNotEmpty) 'multiviewChannels': _multiviewChannels,
    'stillWatchingHours': _stillWatchingHours,
    if (_recentSearches.isNotEmpty) 'recentSearches': _recentSearches,
    if (_groupOrder.isNotEmpty) 'groupOrder': _groupOrder,
    if (_closedGroups.isNotEmpty) 'closedGroups': _closedGroups.toList(),
    if (_channelNumbers.isNotEmpty) 'channelNumbers': _channelNumbers,
    if (_keys.isNotEmpty)
      'keyBindings': {
        for (final MapEntry(:key, :value) in _keys.entries)
          key.name: [for (final k in value) k.keyId],
      },
    'volumeNormalization': _volumeNormalization,
    'audioOutput': _audioOutput.name,
    'audioPassthrough': _audioPassthrough,
    'infoBarAnywhere': _infoBarAnywhere,
    'infoBarStays': _infoBarStays,
    'pipCorner': _pipCorner.name,
    'pipSize': _pipSize.name,
    'subtitleLanguage': ?_subtitleLanguage,
    'lastChannel': ?_lastChannel,
  };

  /// Scrittura sicura: file temporaneo e poi rinomina, così un'interruzione
  /// non lascia mai un file a metà.
  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(toJson()),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException {
      // Preferenze non salvate: restano valide per questa sessione.
    }
  }

  /// Preferenze che servono anche alle finestre staccate.
  Map<String, Object?> shared() {
    const keys = {
      'themeMode',
      'hardwareDecoding',
      'audioLanguage',
      'subtitleLanguage',
      'deinterlace',
      'bufferSeconds',
      'lowQuality',
      'proxy',
      'networkTimeout',
      'userAgent',
      'timeshiftMb',
      'volumeNormalization',
      'audioOutput',
      'audioPassthrough',
      'infoBarSeconds',
      'infoBarAnywhere',
      'infoBarStays',
      'touchGestures',
      'touchUi',
      'tvUi',
      'wheelZaps',
      'keyBindings',
    };
    return _preferences()..removeWhere((k, _) => !keys.contains(k));
  }

  /// Preferenze ricevute da [shared]: solo in memoria.
  factory AppSettings.fromJson(Map<String, Object?> data) =>
      AppSettings._parse(data, null);

  /// Applica tutto a un motore appena creato.
  ///
  /// [small]: per un riquadro. Qualità più bassa se il canale la offre, poca
  /// memoria (non si mette in pausa), e niente audio compresso, che non si può
  /// abbassare. Si ripassa di qui a ogni scambio, quindi si scrive tutto.
  Future<void> applyTo(PlaybackEngine engine, {bool small = false}) async {
    NetworkOptions.current = network;
    await engine.setHardwareDecoding(_hardwareDecoding);
    await engine.setTimeshift(small ? smallTimeshiftMb : _timeshiftMb);
    await engine.setBuffer(Duration(seconds: _bufferSeconds));
    await engine.setLowQuality(small || _lowQuality);
    await engine.setDeinterlace(_deinterlace);
    await engine.setVolumeNormalization(_volumeNormalization);
    await engine.setAudioOutput(
      _audioOutput,
      passthrough: _audioPassthrough && !small,
    );
    await engine.setPreferredLanguages(
      audio: languageCodes(_audioLanguage),
      subtitle: languageCodes(_subtitleLanguage),
    );
  }

  /// Uscita audio scelta adesso (se è già quella, il motore non fa nulla).
  void applySound(PlaybackEngine engine) => unawaited(
    engine.setAudioOutput(_audioOutput, passthrough: _audioPassthrough),
  );

  /// Memoria di un riquadro: basta a superare un attimo di rete lenta.
  static const smallTimeshiftMb = 32;

  /// Attende la fine dei salvataggi in corso (uscita, test).
  Future<void> flush() => _saving;

  /// Collega le preferenze alla lista canali e al timer: valori iniziali
  /// da qui, poi ogni cambio fatto dai menù viene ricordato.
  VoidCallback bind(LibraryController library, PlaybackController playback) {
    library.setChannelSort(_channelSort);
    if (_groupOrder.isNotEmpty) library.setGroupOrder(_groupOrder);
    if (_closedGroups.isNotEmpty) library.setClosedGroups(_closedGroups);
    if (_channelNumbers.isNotEmpty) library.setNumbers(_channelNumbers);
    playback.sleepTimer.action = _sleepAction;
    var hwdec = _hardwareDecoding;
    // Il predefinito del motore è già l'hardware: si cambia solo se serve.
    if (!hwdec) unawaited(playback.engine.setHardwareDecoding(false));
    playback.infoBarTimeout = _infoBarTimeout;
    playback.idleCheck.after = _stillWatching;
    var timeshift = _timeshiftMb;
    unawaited(playback.engine.setTimeshift(timeshift));
    var stream = (_bufferSeconds, _lowQuality);
    if (_bufferSeconds != 1) {
      unawaited(playback.engine.setBuffer(Duration(seconds: _bufferSeconds)));
    }
    if (_lowQuality) unawaited(playback.engine.setLowQuality(true));
    var filters = (_deinterlace, _volumeNormalization);
    if (_deinterlace) unawaited(playback.engine.setDeinterlace(true));
    if (_volumeNormalization) {
      unawaited(playback.engine.setVolumeNormalization(true));
    }
    var sound = (_audioOutput, _audioPassthrough);
    if (sound != (AudioOutput.auto, false)) applySound(playback.engine);
    var languages = (_audioLanguage, _subtitleLanguage);
    void applyLanguages() => unawaited(
      playback.engine.setPreferredLanguages(
        audio: languageCodes(languages.$1),
        subtitle: languageCodes(languages.$2),
      ),
    );
    if (languages != (null, null)) applyLanguages();
    // Ultimo canale: si riprende una volta sola, appena la libreria c'è.
    var resumed = !_resumeLastChannel || _lastChannel == null;
    void resume() {
      if (resumed || playback.channel != null) {
        resumed = true;
        return;
      }
      final root = library.library?.root;
      if (root == null) return;
      final key = _lastChannel;
      final channel = root.allChannels
          .where((c) => c.key.value == key)
          .firstOrNull;
      if (channel == null) return; // la playlist può arrivare più tardi
      resumed = true;
      playback.play(channel);
    }

    var playing = playback.channel?.key.value;
    void fromPlayback() {
      final key = playback.channel?.key.value;
      if (key == null || key == playing) return;
      // Una registrazione o un film non sono "l'ultimo canale".
      if (MediaLibrary.isMedia(playback.channel)) return;
      if (playback.channel?.primary.source.id ==
          LocalRecorder.recordingSource) {
        return;
      }
      playing = key;
      lastChannel = key;
      // Una ricerca "riuscita" (ha portato a un nuovo canale) si ricorda.
      if (library.query.isNotEmpty) addRecentSearch(library.query);
    }

    // Mentre si applicano le preferenze gli altri hanno ancora valori
    // vecchi: non devono tornare indietro (un cambio di utente ne cambia
    // tanti insieme).
    var applying = false;
    void fromLibrary() {
      if (applying) return;
      channelSort = library.channelSort;
      groupOrder = library.groupOrder;
      closedGroups = library.closedGroups;
      channelNumbers = library.numbers;
      resume();
    }

    void fromTimer() {
      if (!applying) sleepAction = playback.sleepTimer.action;
    }

    void toOthers() {
      applying = true;
      if (library.channelSort != _channelSort) {
        library.setChannelSort(_channelSort);
      }
      if (!_sameOrder(library.groupOrder, _groupOrder)) {
        library.setGroupOrder(_groupOrder);
      }
      library.setClosedGroups(_closedGroups);
      if (!mapEquals(library.numbers, _channelNumbers)) {
        library.setNumbers(_channelNumbers);
      }
      playback.sleepTimer.action = _sleepAction;
      applying = false;
      if (hwdec != _hardwareDecoding) {
        hwdec = _hardwareDecoding;
        unawaited(playback.engine.setHardwareDecoding(hwdec));
      }
      playback.infoBarTimeout = _infoBarTimeout;
      playback.idleCheck.after = _stillWatching;
      if (timeshift != _timeshiftMb) {
        timeshift = _timeshiftMb;
        unawaited(playback.engine.setTimeshift(timeshift));
      }
      if (stream.$1 != _bufferSeconds) {
        unawaited(playback.engine.setBuffer(Duration(seconds: _bufferSeconds)));
      }
      if (stream.$2 != _lowQuality) {
        unawaited(playback.engine.setLowQuality(_lowQuality));
      }
      stream = (_bufferSeconds, _lowQuality);
      if (filters.$1 != _deinterlace) {
        unawaited(playback.engine.setDeinterlace(_deinterlace));
      }
      if (filters.$2 != _volumeNormalization) {
        unawaited(playback.engine.setVolumeNormalization(_volumeNormalization));
      }
      filters = (_deinterlace, _volumeNormalization);
      if (sound != (_audioOutput, _audioPassthrough)) {
        sound = (_audioOutput, _audioPassthrough);
        applySound(playback.engine);
      }
      if (languages != (_audioLanguage, _subtitleLanguage)) {
        languages = (_audioLanguage, _subtitleLanguage);
        applyLanguages();
      }
    }

    library.addListener(fromLibrary);
    playback.addListener(fromPlayback);
    playback.sleepTimer.addListener(fromTimer);
    addListener(toOthers);
    resume();
    return () {
      library.removeListener(fromLibrary);
      playback.removeListener(fromPlayback);
      playback.sleepTimer.removeListener(fromTimer);
      removeListener(toOthers);
    };
  }
}
