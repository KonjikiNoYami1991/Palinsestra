// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, mapEquals, setEquals;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'audio_output.dart';
import 'data_saver.dart';
import 'device_class.dart';
import 'folders.dart';
import 'key_bindings.dart';
import 'library_controller.dart';
import 'local_recorder.dart';
import 'media_library.dart';
import 'pip_layout.dart';
import 'playback.dart';
import 'sleep_timer.dart';
import 'tracks.dart';

/// When to use large, finger-friendly controls on computers.
enum TouchUi {
  auto(('Automatic', 'Automatica')),
  always(('Always', 'Sempre')),
  never(('Never', 'Mai'));

  const TouchUi(this._label);

  final (String, String) _label;
  String get label => trPair(_label);
}

/// Couch interface: full-screen video and everything by remote control.
enum TvUi {
  auto(('Automatic', 'Automatica')),
  always(('Always', 'Sempre')),
  never(('Never', 'Mai'));

  const TvUi(this._label);

  final (String, String) _label;
  String get label => trPair(_label);
}

/// A person who uses this copy of the app.
typedef AppUser = ({String id, String name});

/// Interface preferences (theme, sorting, timer), saved in a small JSON file in
/// the data folder. No credentials or playlist data: those live in the keychain
/// and in the databases.
///
/// Those tied to the computer ([generalKeys]) apply to everyone; the others
/// belong to the active user. In the file, the main user's preferences stay at
/// the top level, as before users existed; those of the others are in `users`.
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
    this._qualityLimit,
    this._saverOnMetered = false,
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
    this._volume = 100,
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

  /// Reads [file]; if it is missing or unreadable it starts from the defaults
  /// (a broken file must never prevent startup). See [readDataFile], also for
  /// [log].
  static Future<AppSettings> load(
    File file, {
    void Function(String message)? log,
  }) async {
    final read = await readDataFile(
      file,
      (json) {
        final data = json! as Map<String, Object?>;
        return AppSettings._parse(data, file).._loadUsers(data);
      },
      name: tr('Settings', 'Impostazioni'),
      redo: tr(
        'Choose them again, or restore a backup',
        'Sceglile di nuovo, o ripristina un backup',
      ),
      log: log ?? debugPrint,
    );
    return read.data ?? AppSettings._parse(const {}, read.file);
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
      officialPlayers: switch (data['officialPlayers']) {
        final List<Object?> l => {for (final s in l) '$s'},
        _ => const {},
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
      qualityLimit: switch (data['qualityLimit']) {
        final int v when DataSaver.choices.contains(v) => v,
        // Until 1/1/2027 it was a yes or no: the lowest quality.
        _ => data['lowQuality'] == true ? 0 : null,
      },
      saverOnMetered: data['saverOnMetered'] == true,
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
      volume: switch (data['volume']) {
        final num v when v > 0 && v <= 100 => v.toDouble(),
        _ => 100,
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

  /// General preferences: they depend on the computer, not on who is watching.
  static const generalKeys = {
    'hardwareDecoding',
    'bufferSeconds',
    'qualityLimit',
    'saverOnMetered',
    'checkUpdates',
    'proxy',
    'networkTimeout',
    'userAgent',
    'deinterlace',
    'volume',
    'audioOutput',
    'audioPassthrough',
    'recordingsDir',
    'minFreeGb',
    'marginBefore',
    'marginAfter',
    'timeshiftMb',
  };

  static const mainUserId = 'main';
  static String get _mainUserName => tr('Main', 'Principale');

  final List<AppUser> _users = [(id: mainUserId, name: _mainUserName)];
  String _active = mainUserId;

  /// Preferences of the inactive users, as in the file.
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

  /// New user, with the initial preferences, who becomes the active one. `null`
  /// if the name already exists.
  AppUser? addUser(String name) {
    if (_nameTaken(name)) return null;
    final u = (id: 'u${DateTime.now().microsecondsSinceEpoch}', name: name);
    _users.add(u);
    _others[u.id] = const {};
    switchUser(u.id);
    return u;
  }

  /// `false` if the name already belongs to someone else.
  bool renameUser(String id, String name) {
    final i = _users.indexWhere((u) => u.id == id);
    if (i < 0 || _nameTaken(name, except: id)) return false;
    _set(() => _users[i] = (id: id, name: name), _users[i].name != name);
    return true;
  }

  /// Deletes a user and their preferences (never the main one).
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

  /// Copies the personal preferences of [data], with the same checks as when
  /// reading the file.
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

  /// Only the languages offered: a strange value in the file means "none".
  static String? _language(Object? v) =>
      preferableLanguages.any((p) => p.$1 == v) ? v! as String : null;

  /// Where they are saved (`null`: in memory only, as in the tests).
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
  int? _qualityLimit;
  bool _saverOnMetered;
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

  /// Custom order of the groups (see `LibraryController.groupOrder`).
  Map<String, List<String>> get groupOrder => Map.unmodifiable(_groupOrder);
  set groupOrder(Map<String, List<String>> v) {
    if (_sameOrder(v, _groupOrder)) return;
    _set(
      () => _groupOrder = {for (final e in v.entries) e.key: List.of(e.value)},
      true,
    );
  }

  /// Collapsed playlists and groups (see `LibraryController.closedGroups`).
  Set<String> _closedGroups;
  Set<String> get closedGroups => Set.unmodifiable(_closedGroups);
  set closedGroups(Set<String> v) =>
      _set(() => _closedGroups = {...v}, !setEquals(v, _closedGroups));

  /// Numbers given to channels (see `LibraryController.numbers`).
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

  /// Only the actions whose keys differ from the defaults.
  final Map<AppAction, List<LogicalKeyboardKey>> _keys;
  double _volume;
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

  /// Channel list sorting remembered from one start to the next.
  ChannelSort get channelSort => _channelSort;
  set channelSort(ChannelSort v) =>
      _set(() => _channelSort = v, _channelSort != v);

  /// What the sleep timer does at the end.
  SleepAction get sleepAction => _sleepAction;
  set sleepAction(SleepAction v) =>
      _set(() => _sleepAction = v, _sleepAction != v);

  /// At startup it resumes the last channel watched.
  bool get resumeLastChannel => _resumeLastChannel;
  set resumeLastChannel(bool v) =>
      _set(() => _resumeLastChannel = v, _resumeLastChannel != v);

  /// When a programme with a reminder starts, it switches to its channel by
  /// itself (only if chosen: by default there is just the notice).
  bool get reminderAutoSwitch => _reminderAutoSwitch;
  set reminderAutoSwitch(bool v) =>
      _set(() => _reminderAutoSwitch = v, _reminderAutoSwitch != v);

  /// Automatic hardware decoding; off = software only.
  bool get hardwareDecoding => _hardwareDecoding;
  set hardwareDecoding(bool v) =>
      _set(() => _hardwareDecoding = v, _hardwareDecoding != v);

  /// Last multiview layout (name) and tile channels (`ChannelKey.value`, `null`
  /// for an empty tile).
  String? get multiviewLayout => _multiviewLayout;
  List<String?> get multiviewChannels => List.unmodifiable(_multiviewChannels);

  void saveMultiview(String layout, List<String?> channels) => _set(() {
    _multiviewLayout = layout;
    _multiviewChannels
      ..clear()
      ..addAll(channels);
  }, true);

  /// Seconds of stream kept ready (1 = libmpv default). HTTP proxy `host:port`
  /// for playlists, guides and channels.
  String? get proxy => _proxy;
  set proxy(String? v) => _set(() => _proxy = v, _proxy != v);

  /// Seconds to wait when connecting.
  static const networkTimeoutChoices = [10, 30, 60, 120];
  int get networkTimeout => _networkTimeout;
  set networkTimeout(int v) =>
      _set(() => _networkTimeout = v, _networkTimeout != v);

  /// How the app introduces itself to servers (`null` = Palinsestra).
  String? get userAgent => _userAgent;
  set userAgent(String? v) => _set(() => _userAgent = v, _userAgent != v);

  /// Only characters that can be in an HTTP header.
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
    saving: saving != null,
  );

  static const bufferChoices = [1, 5, 15, 30];
  int get bufferSeconds => _bufferSeconds;
  set bufferSeconds(int v) =>
      _set(() => _bufferSeconds = v, _bufferSeconds != v);

  /// Recordings folder (`null` = Videos › Palinsestra).
  String? get recordingsDir => _recordingsDir;
  set recordingsDir(String? v) =>
      _set(() => _recordingsDir = v, _recordingsDir != v);

  /// GB to always leave free.
  int get minFreeGb => _minFreeGb;
  set minFreeGb(int v) => _set(() => _minFreeGb = v, _minFreeGb != v);

  /// Extra minutes before and after each recording.
  int get marginBefore => _marginBefore;
  set marginBefore(int v) => _set(() => _marginBefore = v, _marginBefore != v);
  int get marginAfter => _marginAfter;
  set marginAfter(int v) => _set(() => _marginAfter = v, _marginAfter != v);

  /// Memory for pausing and rewinding live TV, in MB.
  static const timeshiftChoices = [128, 512, 1024, 2048, 4096];
  int get timeshiftMb => _timeshiftMb;
  set timeshiftMb(int v) => _set(() => _timeshiftMb = v, _timeshiftMb != v);

  /// Checks by itself whether there is a new version of the app.
  bool get checkUpdates => _checkUpdates;
  set checkUpdates(bool v) => _set(() => _checkUpdates = v, _checkUpdates != v);

  /// Data saving as chosen (see [DataSaver]): highest quality in lines, 0 = the
  /// lightest, `null` = off.
  int? get qualityLimit => _qualityLimit;
  set qualityLimit(int? v) => _set(() => _qualityLimit = v, _qualityLimit != v);

  /// Data saving only on metered networks: mobile data, a phone's hotspot.
  bool get saverOnMetered => _saverOnMetered;
  set saverOnMetered(bool v) =>
      _set(() => _saverOnMetered = v, _saverOnMetered != v);

  /// The network in use is metered (`null` = this system does not say so).
  bool? get metered => _metered;
  bool? _metered;
  set metered(bool? v) {
    if (v == _metered) return;
    _metered = v;
    notifyListeners();
  }

  /// Data saving in force right now.
  int? get saving => _saverOnMetered && _metered != true ? null : _qualityLimit;

  /// The user knows that the channels of [service] are watched with the
  /// official player, under its terms: this is asked only once.
  bool acceptsOfficial(OfficialService service) =>
      _officialPlayers.contains(service.name);
  void acceptOfficial(OfficialService service) => _set(
    () => _officialPlayers = {..._officialPlayers, service.name},
    !acceptsOfficial(service),
  );

  /// Mouse wheel over the video: changes channel instead of volume.
  bool get wheelZaps => _wheelZaps;
  set wheelZaps(bool v) => _set(() => _wheelZaps = v, _wheelZaps != v);

  /// Groups column visible (wide windows).
  bool get showGroups => _showGroups;
  set showGroups(bool v) => _set(() => _showGroups = v, _showGroups != v);

  /// Channels column visible (does not apply on phones, where the channels are
  /// below the video).
  bool get showChannels => _showChannels;
  set showChannels(bool v) => _set(() => _showChannels = v, _showChannels != v);

  /// Finger gestures on the video: volume, brightness, channels, time.
  bool get touchGestures => _touchGestures;
  set touchGestures(bool v) =>
      _set(() => _touchGestures = v, _touchGestures != v);

  /// Large, finger-friendly controls (computers with a touch screen).
  TouchUi get touchUi => _touchUi;
  set touchUi(TouchUi v) => _set(() => _touchUi = v, _touchUi != v);

  /// TV interface (remote control).
  TvUi get tvUi => _tvUi;
  set tvUi(TvUi v) => _set(() => _tvUi = v, _tvUi != v);

  /// The TV interface is on here.
  bool get onTv => _tvUi == TvUi.always || _tvUi == TvUi.auto && isTvDevice;

  /// How long the channel bar stays: the initial value and the longest.
  static const defaultInfoBarSeconds = 5;
  static const maxInfoBarSeconds = 60;

  /// Advance of the reminder notice, in minutes.
  static const reminderLeadChoices = [1, 2, 5, 10, 15];
  int get reminderLeadMinutes => _reminderLeadMinutes;
  set reminderLeadMinutes(int v) =>
      _set(() => _reminderLeadMinutes = v, _reminderLeadMinutes != v);

  /// Seconds the information bar stays visible without movement. 0 = always
  /// visible.
  int get infoBarSeconds => _infoBarSeconds;
  set infoBarSeconds(int v) =>
      _set(() => _infoBarSeconds = v, _infoBarSeconds != v);

  /// The bar appears wherever the mouse moves, not only near the edges.
  bool get infoBarAnywhere => _infoBarAnywhere;
  set infoBarAnywhere(bool v) =>
      _set(() => _infoBarAnywhere = v, _infoBarAnywhere != v);

  /// Once the mouse moves away, it stays for all the chosen seconds instead of
  /// disappearing almost at once.
  bool get infoBarStays => _infoBarStays;
  set infoBarStays(bool v) => _set(() => _infoBarStays = v, _infoBarStays != v);

  /// Corner and size of the tiles with the other channels.
  PipCorner get pipCorner => _pipCorner;
  set pipCorner(PipCorner v) => _set(() => _pipCorner = v, _pipCorner != v);
  PipSize get pipSize => _pipSize;
  set pipSize(PipSize v) => _set(() => _pipSize = v, _pipSize != v);

  /// How many speakers the audio is sent to.
  AudioOutput get audioOutput => _audioOutput;
  set audioOutput(AudioOutput v) =>
      _set(() => _audioOutput = v, _audioOutput != v);

  /// Compressed Dolby Digital and DTS, to the AV receiver.
  bool get audioPassthrough => _audioPassthrough;
  set audioPassthrough(bool v) =>
      _set(() => _audioPassthrough = v, _audioPassthrough != v);

  /// Seconds of the bar (`null` = always visible).
  Duration? get _infoBarTimeout =>
      _infoBarSeconds == 0 ? null : Duration(seconds: _infoBarSeconds);

  /// Keys of action [a] (custom or default).
  ///
  /// A key chosen by the user wins over the defaults of the other actions
  /// (including those that arrived with a later version).
  List<LogicalKeyboardKey> keysOf(AppAction a) {
    if (_keys[a] case final own?) return List.unmodifiable(own);
    final taken = {for (final keys in _keys.values) ...keys};
    return List.unmodifiable(
      defaultKeyBindings[a]!.where((k) => !taken.contains(k)),
    );
  }

  /// Action bound to key [k], if any.
  AppAction? actionOf(LogicalKeyboardKey k) =>
      AppAction.values.where((a) => keysOf(a).contains(k)).firstOrNull;

  bool get customKeys => _keys.isNotEmpty;

  /// Binds [k] to [a]. If the key belonged to another action it takes it away
  /// and returns that action (to tell whoever chose it): no conflicts. Error
  /// for reserved keys (digits, Enter, Esc, arrows…).
  AppAction? bindKey(AppAction a, LogicalKeyboardKey k) {
    if (isReservedKey(k)) {
      throw ArgumentError.value(k, 'k', tr('reserved key', 'tasto riservato'));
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

  /// Back to the default keys for all actions.
  void resetKeys() => _set(_keys.clear, _keys.isNotEmpty);

  void _setKeys(AppAction a, List<LogicalKeyboardKey> keys) {
    final defaults = defaultKeyBindings[a]!;
    final same =
        keys.length == defaults.length && keys.every(defaults.contains);
    same ? _keys.remove(a) : _keys[a] = keys;
  }

  static const maxRecentSearches = 8;

  /// Searches that led to watching a channel, most recent first.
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

  /// Hours offered for "Are you still watching?" (0 = never).
  static const stillWatchingChoices = [0, 2, 3, 4, 6];

  /// Hours without keys or mouse before asking whether anyone is still there.
  int get stillWatchingHours => _stillWatchingHours;
  set stillWatchingHours(int v) =>
      _set(() => _stillWatchingHours = v, _stillWatchingHours != v);

  Duration? get _stillWatching =>
      _stillWatchingHours == 0 ? null : Duration(hours: _stillWatchingHours);

  /// Deinterlacing always on (off by default: it costs computation and most
  /// IPTV streams are already progressive).
  bool get deinterlace => _deinterlace;
  set deinterlace(bool v) => _set(() => _deinterlace = v, _deinterlace != v);

  /// The player's volume, on computers: on phones and TVs the system's keys
  /// rule, and the player stays at 100.
  double get volume => _volume;
  set volume(double v) => _set(() => _volume = v, _volume != v);

  /// Volume levelled between programmes and ads.
  bool get volumeNormalization => _volumeNormalization;
  set volumeNormalization(bool v) =>
      _set(() => _volumeNormalization = v, _volumeNormalization != v);

  /// Preferred audio language (ISO 639-2); `null` = the stream's.
  String? get audioLanguage => _audioLanguage;
  set audioLanguage(String? v) =>
      _set(() => _audioLanguage = v, _audioLanguage != v);

  /// Language of the subtitles to turn on automatically; `null` = off (except
  /// those the stream marks as forced).
  String? get subtitleLanguage => _subtitleLanguage;
  set subtitleLanguage(String? v) =>
      _set(() => _subtitleLanguage = v, _subtitleLanguage != v);

  /// Key of the last channel watched (`ChannelKey.value`): only the channel's
  /// identity, never its address.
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
    'qualityLimit': ?_qualityLimit,
    'saverOnMetered': _saverOnMetered,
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
    'volume': _volume,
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

  /// Safe write: temporary file and then rename, so an interruption never
  /// leaves a half-written file.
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
      // Preferences not saved: they stay valid for this session.
    }
  }

  /// Preferences that detached windows need too.
  Map<String, Object?> shared() {
    const keys = {
      'themeMode',
      'hardwareDecoding',
      'audioLanguage',
      'subtitleLanguage',
      'deinterlace',
      'bufferSeconds',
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
    return _preferences()
      ..removeWhere((k, _) => !keys.contains(k))
      // The one in force: the detached window does not know the network.
      ..addAll({'qualityLimit': ?saving});
  }

  /// Preferences received from [shared]: in memory only.
  factory AppSettings.fromJson(Map<String, Object?> data) =>
      AppSettings._parse(data, null);

  /// Applies everything to an engine just created.
  ///
  /// [small]: for a tile. The lightest quality if the channel offers it, little memory
  /// (it is never paused), and no compressed audio, which cannot be turned
  /// down. This runs again at every swap, so everything is written.
  ///
  /// [grid]: for a tile of the multiview, which can be half the screen or all of
  /// it: like [small], with the chosen quality.
  Future<void> applyTo(
    PlaybackEngine engine, {
    bool small = false,
    bool grid = false,
  }) async {
    final tile = small || grid;
    NetworkOptions.current = network;
    await engine.setHardwareDecoding(_hardwareDecoding);
    await engine.setTimeshift(tile ? smallTimeshiftMb : _timeshiftMb);
    await engine.setBuffer(Duration(seconds: _bufferSeconds));
    await engine.setQualityLimit(small ? 0 : saving);
    await engine.setDeinterlace(_deinterlace);
    await engine.setVolumeNormalization(_volumeNormalization);
    await engine.setAudioOutput(
      _audioOutput,
      passthrough: _audioPassthrough && !tile,
    );
    await engine.setPreferredLanguages(
      audio: languageCodes(_audioLanguage),
      subtitle: languageCodes(_subtitleLanguage),
    );
  }

  /// Audio output chosen now (if it is already that one, the engine does
  /// nothing).
  void applySound(PlaybackEngine engine) => unawaited(
    engine.setAudioOutput(_audioOutput, passthrough: _audioPassthrough),
  );

  /// Memory of a tile: enough to get over a moment of slow network.
  static const smallTimeshiftMb = 32;

  /// Waits for the saves in progress to finish (exit, tests).
  Future<void> flush() => _saving;

  /// Connects the preferences to the channel list and the timer: initial values
  /// from here, then every change made from the menus is remembered.
  VoidCallback bind(LibraryController library, PlaybackController playback) {
    library.setChannelSort(_channelSort);
    if (_groupOrder.isNotEmpty) library.setGroupOrder(_groupOrder);
    if (_closedGroups.isNotEmpty) library.setClosedGroups(_closedGroups);
    if (_channelNumbers.isNotEmpty) library.setNumbers(_channelNumbers);
    playback.sleepTimer.action = _sleepAction;
    var hwdec = _hardwareDecoding;
    // The engine's default is already hardware: it is only changed if needed.
    if (!hwdec) unawaited(playback.engine.setHardwareDecoding(false));
    playback.infoBarTimeout = _infoBarTimeout;
    playback.idleCheck.after = _stillWatching;
    var timeshift = _timeshiftMb;
    unawaited(playback.engine.setTimeshift(timeshift));
    var stream = (_bufferSeconds, saving);
    playback.saving = () => saving;
    if (_bufferSeconds != 1) {
      unawaited(playback.engine.setBuffer(Duration(seconds: _bufferSeconds)));
    }
    if (saving != null) unawaited(playback.engine.setQualityLimit(saving));
    var filters = (_deinterlace, _volumeNormalization);
    if (_deinterlace) unawaited(playback.engine.setDeinterlace(true));
    if (_volumeNormalization) {
      unawaited(playback.engine.setVolumeNormalization(true));
    }
    var sound = (_audioOutput, _audioPassthrough);
    if (sound != (AudioOutput.auto, false)) applySound(playback.engine);
    if (!AppFolders.mobile && _volume != playback.volume) {
      unawaited(playback.setVolume(_volume));
    }
    var heard = playback.volume;
    Timer? settled;
    // The one chosen, a moment after the last change: not silence, nor what the
    // sleep timer does.
    void fromVolume() {
      if (AppFolders.mobile || playback.volume == heard) return;
      heard = playback.volume;
      settled?.cancel();
      settled = Timer(const Duration(seconds: 1), () {
        if (playback.volume > 0 && !playback.sleepTimer.fading) {
          volume = playback.volume;
        }
      });
    }

    var languages = (_audioLanguage, _subtitleLanguage);
    void applyLanguages() => unawaited(
      playback.engine.setPreferredLanguages(
        audio: languageCodes(languages.$1),
        subtitle: languageCodes(languages.$2),
      ),
    );
    if (languages != (null, null)) applyLanguages();
    // Last channel: it is resumed only once, as soon as the library is there.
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
      if (channel == null) return; // the playlist may arrive later
      resumed = true;
      // There it opens in the YouTube or Twitch app: at every start it would
      // send the user away from here.
      if (onTv && OfficialVideo.of(channel.primary.entry.streamUrl) != null) {
        return;
      }
      playback.play(channel);
    }

    var playing = playback.channel?.key.value;
    void fromPlayback() {
      final key = playback.channel?.key.value;
      if (key == null || key == playing) return;
      // A recording or a film is not "the last channel".
      if (MediaLibrary.isMedia(playback.channel)) return;
      if (playback.channel?.primary.source.id ==
          LocalRecorder.recordingSource) {
        return;
      }
      playing = key;
      lastChannel = key;
      // A "successful" search (it led to a new channel) is remembered.
      if (library.query.isNotEmpty) addRecentSearch(library.query);
    }

    // While preferences are being applied the others still have old values:
    // they must not come back (a user change alters many at once). The same the
    // other way round.
    var applying = false;
    void fromLibrary() {
      if (applying) return;
      applying = true;
      channelSort = library.channelSort;
      groupOrder = library.groupOrder;
      closedGroups = library.closedGroups;
      channelNumbers = library.numbers;
      applying = false;
      resume();
    }

    void fromTimer() {
      if (!applying) sleepAction = playback.sleepTimer.action;
    }

    void toOthers() {
      if (applying) return;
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
      final limited = stream.$2 != saving;
      stream = (_bufferSeconds, saving);
      if (limited) {
        unawaited(playback.engine.setQualityLimit(saving));
        playback.savingChanged();
      }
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
    playback.addListener(fromVolume);
    playback.sleepTimer.addListener(fromTimer);
    addListener(toOthers);
    resume();
    return () {
      library.removeListener(fromLibrary);
      playback.removeListener(fromPlayback);
      playback.removeListener(fromVolume);
      settled?.cancel();
      playback.sleepTimer.removeListener(fromTimer);
      removeListener(toOthers);
    };
  }
}
