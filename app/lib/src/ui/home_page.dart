// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show max, min;

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:storage_core/language.dart';

import '../alert_watch.dart';
import '../app_tools.dart';
import '../detached.dart';
import '../device_sync.dart';
import '../folders.dart';
import '../key_bindings.dart';
import '../library_controller.dart';
import '../logo_cache.dart';
import '../local_recorder.dart';
import '../media_library.dart';
import '../device_manager.dart';
import '../multiview.dart';
import '../parental.dart';
import '../pip.dart';
import '../playback.dart';
import '../remote_lists.dart';
import '../reminders.dart';
import '../settings.dart';
import '../audio_output.dart';
import '../data_saver.dart';
import '../pip_layout.dart';
import '../sleep_timer.dart';
import '../tracks.dart';
import 'about.dart';
import 'app_menu.dart';
import 'channel_link_dialog.dart';
import 'context_menu.dart';
import 'drm_badge.dart';
import 'duplicates_page.dart';
import 'edge_panel.dart';
import 'export_dialog.dart';
import 'guides_dialog.dart';
import 'on_top_help.dart';
import 'rule_dialog.dart';
import 'stream_info_panel.dart';
import 'title_bar.dart';
import 'touch_scope.dart';
import 'guide_page.dart';
import '../keep_awake.dart';
import '../updater.dart' show UpdateStage;
import '../server_vpn_marks.dart';
import '../vpn.dart';
import '../window.dart';
import 'pip_view.dart';
import 'channel_numbers.dart';
import 'player_pane.dart';
import 'playlist_manager.dart';
import 'official_pane.dart';
import 'parental_dialog.dart';
import 'profile_menu.dart';
import 'vpn_choice.dart';
import 'settings_entries.dart';
import 'settings_page.dart';
import 'media_page.dart';
import 'multiview_page.dart';
import 'record_now.dart';
import 'recordings_page.dart';
import 'reminder_notice.dart';
import 'remote_section.dart';
import 'device_lists_page.dart';
import 'devices_page.dart';
import 'install_page.dart';
import 'screenshot.dart';
import 'sources_dialog.dart';
import 'tracks_dialog.dart';
import 'update_section.dart';
import 'tv_browser.dart';
import 'tv_menu.dart';
import 'tv_scope.dart';
import 'user_menu.dart';
import 'version_history_page.dart';
import 'vpn_section.dart';
import 'zap_delay.dart';
import 'source_badge.dart';

/// Main page (desktop): groups · channels · player.
///
/// Shortcuts: `F`, `F11` or double click on the video = full screen (video
/// only), `Esc` = leave full screen, `PgUp`/`PgDn` = previous/next channel in
/// the list, `Ctrl+D` = current channel in/out of favourites, `Ctrl+1`…`Ctrl+9`
/// = favourites list, `Ctrl+0` = all channels, `G` = grid guide, `0`…`9` =
/// channel number, `?` = list of shortcuts, Backspace = last channel. Remote
/// control too: Guide, Info, coloured keys (red favourites, green guide, yellow
/// last channel, blue shortcuts), ⏯/⏹/⏭/⏮. Remote control: arrows and OK to
/// move and choose, `CH+`/`CH-` = next/previous channel, Back = leave full
/// screen. Single-letter shortcuts are silent while typing (search).
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
    this.window = const NoWindow(),
    this.notices = const [],
    this.pip,
    this.multiview,
    this.recorder,
    this.media,
    this.tools,
    this.sync,
    this.remote,
    this.devices,
    this.windows,
    this.toOpen,
    this.restored,
    required this.settings,
    required this.parental,
    required this.reminders,
  });

  final LibraryController library;
  final PlaybackController playback;
  final WidgetBuilder video;
  final WindowControl window;
  final List<String> notices;
  final PipSession? pip;
  final MultiviewSupport? multiview;
  final LocalRecorder? recorder;
  final MediaLibrary? media;
  final AppTools? tools;
  final DeviceSync? sync;
  final RemoteLists? remote;
  final DeviceManager? devices;
  final DetachedWindows? windows;
  final ValueNotifier<String?>? toOpen;
  final String? restored;
  final AppSettings settings;
  final ParentalControl parental;
  final Reminders reminders;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _fullscreen = false;

  /// Channel number digits typed so far, and a message if the number does not
  /// exist.
  String _typed = '';
  String? _numberMessage;
  Timer? _numberTimer;

  late VoidCallback _unbind;

  ParentalControl get parental => widget.parental;

  /// What happened at the opening: a restore, or archives and files that were
  /// damaged and have been replaced.
  Future<void> _tellNotices() async {
    final repaired = [...widget.notices];
    try {
      repaired.addAll(await lib.backend.notices());
    } on Object {
      // Only those of the files.
    }
    if (widget.restored case final text?) {
      await _tell(tr('Backup restore', 'Ripristino del backup'), text);
    }
    if (repaired.isEmpty) return;
    await _tell(
      tr('Problems with the saved data', 'Problemi con i dati salvati'),
      repaired.join('\n\n'),
    );
  }

  Future<void> _tell(String title, String text) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SelectableText(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Parental control must be connected before the preferences: resuming the
    // last channel must already go through the PIN.
    _applyParental();
    parental.addListener(_applyParental);
    player.gate = _allowed;
    player.askServerPin = _askServerPin;
    player.askOfficial = _askOfficial;
    _unbind = widget.settings.bind(lib, player);
    _awake = KeepAwake(widget.window, player);
    widget.window.onMiniPlayer((on) {
      if (mounted && on != _mini) setState(() => _mini = on);
    });
    widget.window.onLeftFullscreen(() {
      if (mounted) _setFullscreen(false);
    });
    if (recorder case final r?) {
      r.allowed = _mayRecord;
      r.locked = _isLocked;
      r.confirmExit = _confirmExit;
      r.watching = _isWatching;
      r.addListener(_onRecorder);
      player.relay = _relay;
      _onRecorder();
      _alerts = AlertWatch(r, _tellAlerts);
    }
    widget.reminders.onStart = _reminderStarted;
    widget.windows?.onReturn = player.play;
    widget.pip?.addListener(_onPip);
    widget.tools?.vpn?.found.addListener(_onVpnFound);
    widget.toOpen?.addListener(_openPlaylist);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPlaylist());
    unawaited(_tellNotices());
    lib.guide.addListener(_followGuide);
    lib.addListener(_followGuide);
    lib.addListener(_onLibrary);
    FocusManager.instance.addListener(_keepFocus);
    _followGuide();
    // Every key, touch or mouse movement counts as "I am here".
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    _keySignature = _keys();
    widget.settings.addListener(_onSettings);
    widget.reminders.lead = Duration(
      minutes: widget.settings.reminderLeadMinutes,
    );
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onAnyPointer);
  }

  AlertWatch? _alerts;

  void _tellAlerts(List<String> titles) {
    if (!mounted) return;
    final more = titles.length - 1;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          more == 0
              ? titles.first
              : tr(
                  '${titles.first}, and $more more',
                  '${titles.first}, e altri avvisi: $more',
                ),
        ),
        action: SnackBarAction(
          label: tr('Open', 'Apri'),
          onPressed: _openRecordings,
        ),
      ),
    );
  }

  // Shortcuts are rebuilt only if the keys change.
  late String _keySignature;

  String _keys() => [
    for (final a in AppAction.values)
      widget.settings.keysOf(a).map((k) => k.keyId).join(','),
  ].join(';');

  void _onSettings() {
    widget.reminders.lead = Duration(
      minutes: widget.settings.reminderLeadMinutes,
    );
    final now = _keys();
    if (now != _keySignature && mounted) setState(() => _keySignature = now);
  }

  /// The key being handled is held down.
  bool _heldKey = false;

  /// For the actions that go back and forth: a key held a moment too long
  /// counts once. Its repeats stop here all the same, otherwise something else
  /// would scroll and macOS would beep.
  VoidCallback _once(VoidCallback action) => () {
    if (!_heldKey) action();
  };

  /// Actions that go on while the key is held down.
  static const _repeating = {
    AppAction.channelUp,
    AppAction.channelDown,
    AppAction.variantNext,
    AppAction.variantPrevious,
    AppAction.volumeUp,
    AppAction.volumeDown,
    AppAction.rewind,
    AppAction.forward,
  };

  /// Out of a text field (a click elsewhere, the column hidden) the focus stays
  /// above the page, where its keys are not heard. TVs have [_focusTv].
  void _keepFocus() {
    if (!mounted || _tv) return;
    if (_page.enclosingScope?.hasPrimaryFocus ?? false) _page.requestFocus();
  }

  /// Without playlists the page has neither video nor controls: nothing goes on
  /// playing behind it.
  void _onLibrary() {
    if (!lib.isEmpty || lib.starting) return;
    if (player.channel != null) unawaited(player.stop());
    unawaited(widget.pip?.closeAll());
  }

  bool _onAnyKey(KeyEvent e) {
    // Before the shortcuts see it.
    _heldKey = e is KeyRepeatEvent;
    player.idleCheck.activity();
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    // A nameless key, chosen by the user for an action.
    if (e is KeyDownEvent && isNamelessKey(e.logicalKey)) {
      if (widget.settings.actionOf(remoteKey(e)) case final a?) {
        _handler(a)();
        return true;
      }
    }
    // The remote control must never go dead.
    if (_tv && !lib.isEmpty && (!_page.hasFocus || _page.hasPrimaryFocus)) {
      _focusTv();
    }
    return false; // the key goes on towards the shortcuts
  }

  void _onAnyPointer(PointerEvent _) => player.idleCheck.activity();

  void _reminderStarted(Reminder r) {
    if (widget.settings.reminderAutoSwitch && mounted) _watchReminder(r);
  }

  /// If the guide moves a programme with a reminder (same channel and same
  /// title, within 3 hours), the reminder follows the new time.
  void _followGuide() {
    final root = lib.library?.root;
    if (root == null) return;
    // Recurring reminders: the episodes of the next 7 days.
    final now = DateTime.now().toUtc();
    for (final series in widget.reminders.series) {
      final channel = root.allChannels
          .where((c) => c.key.value == series.channelKey)
          .firstOrNull;
      final key = channel == null ? null : epgKeyOf(channel.primary);
      if (key == null) continue;
      final list = lib.guide.programmes(
        key,
        now,
        now.add(const Duration(days: 7)),
      );
      if (list == null) continue;
      widget.reminders.fillSeries(series, [
        for (final p in list) (title: p.title, start: p.start, stop: p.stop),
      ]);
    }
    for (final r in widget.reminders.upcoming) {
      final channel = root.allChannels
          .where((c) => c.key.value == r.channelKey)
          .firstOrNull;
      final key = channel == null ? null : epgKeyOf(channel.primary);
      if (key == null) continue;
      const window = Duration(hours: 3);
      final list = lib.guide.programmes(
        key,
        r.start.subtract(window),
        r.start.add(window),
      );
      if (list == null) continue; // on its way: retried on notification
      final title = r.title.toLowerCase();
      final same = list.where((p) => p.title.toLowerCase() == title).toList()
        ..sort(
          (a, b) => a.start
              .difference(r.start)
              .abs()
              .compareTo(b.start.difference(r.start).abs()),
        );
      if (same.firstOrNull case final p?) {
        widget.reminders.move(r, p.start, p.stop);
      }
    }
  }

  @override
  void dispose() {
    _numberTimer?.cancel();
    _zapTimer?.cancel();
    _steps.dispose();
    _alerts?.close();
    _searchFocus.dispose();
    _page.dispose();
    _videoFocus.dispose();
    _controls.dispose();
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    widget.settings.removeListener(_onSettings);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onAnyPointer);
    _unbind();
    _awake.dispose();
    parental.removeListener(_applyParental);
    lib.guide.removeListener(_followGuide);
    lib.removeListener(_followGuide);
    lib.removeListener(_onLibrary);
    FocusManager.instance.removeListener(_keepFocus);
    if (widget.reminders.onStart == _reminderStarted) {
      widget.reminders.onStart = null;
    }
    if (recorder case final r?) {
      r.removeListener(_onRecorder);
      if (r.allowed == _mayRecord) r.allowed = null;
      if (r.locked == _isLocked) r.locked = null;
      if (r.confirmExit == _confirmExit) r.confirmExit = null;
      if (r.watching == _isWatching) r.watching = null;
      if (player.relay == _relay) player.relay = null;
    }
    widget.windows?.onReturn = null;
    widget.pip?.removeListener(_onPip);
    widget.tools?.vpn?.found.removeListener(_onVpnFound);
    widget.toOpen?.removeListener(_openPlaylist);
    if (player.gate == _allowed) player.gate = null;
    if (player.askServerPin == _askServerPin) player.askServerPin = null;
    if (player.askOfficial == _askOfficial) player.askOfficial = null;
    super.dispose();
  }

  void _applyParental() {
    lib.setVisibilityFilter(
      channel: parental.active ? parental.hides : null,
      group: parental.active ? parental.hidesGroup : null,
    );
    // Unlock expired: a blocked channel does not go on in the background.
    final current = player.channel, library = lib.library;
    if (current != null && parental.requiresPin(current, library)) {
      player.stop();
    }
    if (library != null) {
      for (final t in widget.pip?.tiles ?? const <PipTile>[]) {
        final c = t.channel;
        if (c != null && parental.requiresPin(c, library)) widget.pip!.close(t);
      }
      for (final t in _multiview?.tiles ?? const <PlaybackController>[]) {
        final c = t.channel;
        if (c != null && parental.requiresPin(c, library)) unawaited(t.stop());
      }
    }
  }

  /// Tiles keep the screen on just like the main channel.
  void _onPip() => _awake.pip = widget.pip!.tiles.isNotEmpty;

  /// The main channel becomes a tile, and another one is chosen.
  Future<void> _shrink() async {
    final pip = widget.pip;
    if (pip == null) return;
    final name = player.channel?.name;
    final problem = await pip.shrink();
    if (!mounted) return;
    showPipMessage(
      context,
      problem ??
          tr(
            '$name is in the tile. Now choose the main channel${_fullscreen ? ': PgUp and PgDn, or the number' : ''}',
            '$name è nel riquadro. Ora scegli il canale grande'
                '${_fullscreen ? ': PagSu e PagGiù, o il numero' : ''}',
          ),
    );
  }

  Future<void> _addPip(ChannelNode c) async {
    final problem = await widget.pip!.add(c);
    if (mounted) showPipMessage(context, problem);
  }

  Future<void> _swapPip() async {
    final text = await widget.pip?.swapNext();
    if (mounted) showPipMessage(context, text);
  }

  void _closePip() {
    if (widget.pip?.tiles.lastOrNull case final t?) widget.pip!.close(t);
  }

  /// Window always on top.
  bool _onTop = false;

  void _toggleOnTop() {
    setState(() => _onTop = !_onTop);
    unawaited(_applyOnTop(_onTop));
  }

  Future<void> _applyOnTop(bool on) async {
    if (await widget.window.setAlwaysOnTop(on) || !on || !mounted) return;
    setState(() => _onTop = false);
    showOnTopHelp(context);
  }

  Future<bool> _askOfficial(OfficialVideo video) async {
    if (widget.settings.acceptsOfficial(video.service)) return true;
    if (!mounted) return false;
    final ok = await confirmOfficial(context, video.service);
    if (ok) widget.settings.acceptOfficial(video.service);
    return ok;
  }

  Future<bool> _allowed(ChannelNode channel) async {
    final library = lib.library;
    (String, Duration?)? typed;
    if (parental.requiresPin(channel, library)) {
      if (!mounted) return false;
      final ok = await askUnlock(
        context,
        parental,
        reason: tr(
          '“${channel.name}” is blocked. Type the PIN to watch it.',
          '"${channel.name}" è bloccato. Scrivi il PIN per guardarlo.',
        ),
        accepted: (pin, length) => typed = (pin, length),
      );
      // Not on the word of the dialog alone: it may have been closed by others.
      if (!ok || parental.requiresPin(channel, library)) return false;
    }
    final entry = channel.primary.entry;
    return !ServerLocks.shared.closes(entry) ||
        await _unlockServer(channel, entry.streamUrl, typed: typed);
  }

  /// The server of [url] has its own parental control: it takes the PIN there
  /// too. [typed]: the one just given to the app, which is often the same.
  Future<bool> _unlockServer(
    ChannelNode channel,
    String url, {
    (String, Duration?)? typed,
  }) async {
    final base = ServerAdmin.parseStream(url)?.base;
    final token = Uri.parse(url.trim()).queryParameters['token'];
    if (base == null || token == null) return true;
    final locks = ServerLocks.shared;
    try {
      // The playlist may be older than the server's choices.
      final state = await locks.state(base, token);
      if (state == null || !state.locked) return true;
      if (typed case (final pin, final length)?) {
        try {
          await locks.unlock(base, token, pin, length: length);
          if (mounted) setState(() {});
          return true;
        } on PinNotAccepted {
          // The server has another one.
        }
      }
    } on ServerLinkException {
      // It does not answer: opening the channel will say why.
      return true;
    }
    if (!mounted) return false;
    final ok = await askServerUnlock(
      context,
      base: base,
      token: token,
      reason: tr(
        'The server ${base.host} blocks “${channel.name}”. Type the PIN set on '
            'the server.',
        'Il server ${base.host} blocca "${channel.name}". Scrivi il PIN '
            'impostato sul server.',
      ),
    );
    if (ok && mounted) setState(() {});
    return ok;
  }

  Future<bool> _askServerPin(ChannelNode channel, String url) =>
      _unlockServer(channel, url);

  void _lockNow() {
    parental.lockNow();
    unawaited(ServerLocks.shared.lock());
    final watched = player.variant?.entry;
    if (watched != null && ServerLocks.shared.closes(watched)) {
      unawaited(player.stop());
    }
    bool closes(PlaybackController p) => switch (p.variant?.entry) {
      final e? => ServerLocks.shared.closes(e),
      _ => false,
    };
    for (final t in widget.pip?.tiles ?? const <PipTile>[]) {
      if (closes(t.playback)) widget.pip!.close(t);
    }
    for (final t in _multiview?.tiles ?? const <PlaybackController>[]) {
      if (closes(t)) unawaited(t.stop());
    }
    setState(() {});
  }

  /// A channel blocked by country now goes through a VPN: the user is told, and
  /// can undo it.
  void _onVpnFound() {
    final vpn = widget.tools?.vpn;
    final rule = vpn?.found.value;
    if (vpn == null || rule == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 12),
          persist: false,
          content: Text(
            tr(
              '${rule.label} seems blocked from here: it now goes through ${vpn.profile(rule.vpn)?.name}, '
                  'and this will be remembered',
              '${rule.label} sembra bloccato da qui: ora passa da '
                  '${vpn.profile(rule.vpn)?.name}, e me lo ricordo',
            ),
          ),
          action: SnackBarAction(
            label: tr('Undo', 'Annulla'),
            // An explicit choice: from here on it does not try again.
            onPressed: () =>
                vpn.setRule(VpnRule(target: rule.target, label: rule.label)),
          ),
        ),
      );
  }

  LocalRecorder? get recorder => widget.recorder;

  /// Last recording for which the player moved to the shared stream.
  String? _relayed;

  /// The channel being watched is being recorded: the same stream is watched,
  /// with a single connection to the source.
  String? _relay(ChannelNode channel) {
    final r = recorder?.recordingOf(channel);
    final url = recorder?.relayUrl(channel);
    if (r == null || url == null) return null;
    _relayed = r.id;
    return url;
  }

  void _onRecorder() {
    final r = recorder!;
    _awake.recording = r.active;
    final channel = player.channel;
    // While paused nothing is touched: the part in memory would be lost.
    if (channel == null || player.paused) return;
    final running = r.recordingOf(channel);
    if (running != null &&
        running.id != _relayed &&
        r.relayUrl(channel) != null) {
      unawaited(player.reopen());
    }
  }

  /// The channel being watched has already passed the PIN.
  Future<bool> _mayRecord(ChannelNode channel) async =>
      player.channel?.key == channel.key || await _allowed(channel);

  bool _isLocked(ChannelNode channel) => switch (lib.library) {
    final library? => parental.requiresPin(channel, library),
    null => false,
  };

  bool _isWatching() => player.channel != null;

  Future<bool> _confirmExit() async {
    if (!mounted) return true;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('Close while recording?', 'Chiudere mentre si registra?'),
        ),
        content: Text(
          tr(
            'The recording in progress stops. The part already recorded stays.',
            'La registrazione in corso si ferma. La parte già registrata resta.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Close Palinsestra', 'Chiudi Palinsestra')),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Keep recording', 'Continua a registrare')),
          ),
        ],
      ),
    );
    return sure ?? false;
  }

  void _openRecordings() {
    if (recorder case final r?) {
      showRecordings(context, recorder: r, playback: player);
    }
  }

  /// Films and series, if there is at least one Xtream Codes account.
  VoidCallback? get _openMedia => switch (widget.media) {
    final m? when m.sources.isNotEmpty => () => showMedia(
      context,
      media: m,
      parental: parental,
    ),
    _ => null,
  };

  void _toggleRecord() {
    if (player.official case final v?) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '${v.service.label} channels cannot be recorded',
              'I canali di ${v.service.label} non si registrano',
            ),
          ),
        ),
      );
      return;
    }
    if ((recorder, player.channel) case (final r?, final c?)) {
      toggleRecording(context, r, c);
    }
  }

  void _digit(int d) {
    // As on televisions: 0 alone goes back to the previous channel.
    if (_tv && d == 0 && _typed.isEmpty) {
      _lastChannel();
      return;
    }
    _numberTimer?.cancel();
    setState(() {
      _numberMessage = null;
      _typed = '$_typed$d';
      if (_typed.length > 5) _typed = _typed.substring(_typed.length - 5);
    });
    _numberTimer = Timer(HomePageNumbers.delay, _goToNumber);
  }

  void _goToNumber() {
    _numberTimer?.cancel();
    final n = int.tryParse(_typed);
    final channel = n == null ? null : lib.channelByNumber(n);
    if (channel != null) {
      player.play(channel);
      setState(() {
        _typed = '';
        _tvPanel = false;
      });
      if (_tv) _focusTv();
      return;
    }
    // The number stays visible for a moment with the reason, then disappears.
    setState(
      () => _numberMessage = tr(
        'No channel with the number $_typed',
        'Nessun canale con il numero $_typed',
      ),
    );
    _numberTimer = Timer(HomePageNumbers.delay, () {
      if (mounted) {
        setState(() {
          _typed = '';
          _numberMessage = null;
        });
      }
    });
  }

  /// A playlist opened from the file manager: it is suggested, not added by
  /// itself.
  void _openPlaylist() {
    final location = widget.toOpen?.value;
    if (!mounted || location == null) return;
    widget.toOpen!.value = null;
    unawaited(showAddSourceDialog(context, lib, location: location));
  }

  LibraryController get lib => widget.library;
  PlaybackController get player => widget.playback;

  /// Real full screen: window covering the screen **and** only the video. Mini
  /// player: only the video, in a small window always on top (desktop
  /// picture-in-picture).
  bool _mini = false;

  void _setMini(bool on) {
    if (on == _mini) return;
    if (on) _setFullscreen(false);
    // On Android the system opens it, and then notifies (or refuses).
    if (!Platform.isAndroid) setState(() => _mini = on);
    unawaited(_applyMini(on));
  }

  Future<void> _applyMini(bool on) async {
    if (await widget.window.setMiniPlayer(on) || !on || !mounted) return;
    if (Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Picture-in-picture is not available or is turned off: Android '
                  'settings › Apps › Palinsestra › Picture-in-picture',
              'Il picture-in-picture non c\'è o è spento: Impostazioni di '
                  'Android › App › Palinsestra › Picture-in-picture',
            ),
          ),
        ),
      );
      return;
    }
    showOnTopHelp(context);
  }

  void _toggleMini() => _setMini(!_mini);

  /// Esc and Back: first out of full screen, then out of the mini player.
  void _leaveVideoOnly() => _tv
      ? unawaited(_tvBack())
      : _fullscreen
      ? _setFullscreen(false)
      : _setMini(false);

  void _setFullscreen(bool on) {
    if (on == _fullscreen) return;
    if (on) _setMini(false);
    setState(() => _fullscreen = on);
    widget.window.setFullscreen(on);
  }

  void _toggleFullscreen() => _setFullscreen(!_fullscreen);

  void _stepVariant(int delta) {
    if (player.variantIndex == null) return;
    unawaited(player.stepVariant(delta));
    player.showInfo();
  }

  void _zap(int delta) {
    // From a film you do not end up on a channel by mistake; in a series you
    // move to the adjacent episode.
    if (MediaLibrary.isMedia(player.channel)) {
      if (!_heldKey) unawaited(widget.media?.playNeighbour(delta));
      player.showInfo();
      return;
    }
    final list = lib.visibleChannels;
    if (list.isEmpty) return;
    if (_tv) {
      _zapTv(delta, list);
      return;
    }
    _steps.step(delta, list);
  }

  /// Keyboard and wheel; the remote control has [_zapTv].
  late final _steps = ZapDelay(
    current: () => player.channel,
    open: player.play,
  );

  // ---------------------------------------------------------- TV interface

  bool get _tv => TvScope.of(context);

  /// The list is open over the video. Without a channel it always is.
  bool _tvPanel = false;
  final _browser = GlobalKey<TvBrowserState>();
  final _page = FocusNode(
    debugLabel: tr('Main page', 'Pagina principale'),
    // Only to receive the keys: with no playlists the remote control goes from
    // here to the buttons.
    skipTraversal: true,
  );
  final _videoFocus = FocusNode(debugLabel: 'Video', skipTraversal: true);
  final _controls = FocusNode(
    debugLabel: tr('Player controls', 'Comandi del lettore'),
    canRequestFocus: false,
    skipTraversal: true,
  );

  bool get _browsing => _tvPanel || player.channel == null;

  /// The focus where it is needed: the list takes care of itself when it
  /// appears.
  void _focusTv() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        if (_browser.currentState case final b? when _browsing) {
          b.focus();
        } else {
          _videoFocus.requestFocus();
        }
      })
      // Without a new frame it would never arrive.
      ..ensureVisualUpdate();
  }

  void _showBrowser(bool on) {
    // The list opens on the channel being watched, even if it is not in the
    // group that was open (chosen with the digits, or from the guide).
    final c = player.channel;
    if (on &&
        !_tvPanel &&
        c != null &&
        !MediaLibrary.isMedia(c) &&
        !lib.visibleChannels.any((v) => v.key == c.key)) {
      if (lib.query.isNotEmpty) lib.search('');
      if (!lib.visibleChannels.any((v) => v.key == c.key)) {
        lib.selectGroup(const []);
      }
    }
    setState(() => _tvPanel = on);
    _focusTv();
  }

  /// Enters the control bar.
  void _enterControls() {
    if (player.channel == null) return;
    player.showInfo();
    // The controls exist even with the bar hidden: they can be entered right
    // away.
    _controls.traversalDescendants.firstOrNull?.requestFocus();
  }

  bool _onVideoKey(LogicalKeyboardKey k) {
    final media = MediaLibrary.isMedia(player.channel);
    switch (k) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown
          when media:
        _enterControls();
      case LogicalKeyboardKey.arrowUp:
        _zap(1);
      case LogicalKeyboardKey.arrowDown:
        _zap(-1);
      case LogicalKeyboardKey.arrowLeft:
        media ? _seek(-30) : _showBrowser(true);
      case LogicalKeyboardKey.arrowRight:
        media ? _seek(30) : _enterControls();
      default:
        return false;
    }
    return true;
  }

  void _onVideoOk() {
    if (_typed.isNotEmpty) {
      _goToNumber();
    } else if (player.official != null) {
      unawaited(openOfficialPage(context, player));
    } else if (player.paused || MediaLibrary.isMedia(player.channel)) {
      _playPause();
    } else if (_zapTo != null) {
      _zapNow();
    } else {
      _showBrowser(true);
    }
  }

  /// Channel chosen by scrolling quickly, not opened yet.
  ChannelNode? _zapTo;
  Timer? _zapTimer;
  final _sinceZap = Stopwatch();

  /// The first step changes at once; holding the key scrolls the names, and
  /// only the last one opens: no bursts of connections to the provider.
  void _zapTv(int delta, List<ChannelNode> list) {
    final from = _zapTo ?? player.channel;
    final i = from == null ? -1 : list.indexWhere((c) => c.key == from.key);
    final next = list[nextIndex(i, delta, list.length)];
    final fast =
        _zapTo != null ||
        _sinceZap.isRunning &&
            _sinceZap.elapsed < const Duration(milliseconds: 600);
    _sinceZap
      ..reset()
      ..start();
    if (!fast) {
      player.play(next);
      return;
    }
    setState(() => _zapTo = next);
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 500), _zapNow);
  }

  void _zapNow() {
    _zapTimer?.cancel();
    final to = _zapTo;
    if (to == null || !mounted) return;
    setState(() => _zapTo = null);
    if (to.key != player.channel?.key) player.play(to);
  }

  DateTime? _wantedOut;

  /// Back on the remote control: closes what is on top, one thing at a time.
  /// From the video you exit by pressing it twice.
  bool get _statsOpen => player.showStats.value && player.channel != null;

  /// Link of the channel being watched. With parental control it asks for the
  /// PIN, like the playlists: from there a blocked channel could be opened
  /// elsewhere.
  void _showLink() {
    final channel = player.channel;
    if (channel == null) return;
    unawaited(
      _guarded(
        context,
        parental,
        _playlistsLocked,
        () => showChannelLink(
          context,
          channel,
          variant: player.variant,
          resolved: player.resolvedUrl,
        ),
      ),
    );
  }

  Future<void> _tvBack() async {
    if (_typed.isNotEmpty) {
      _numberTimer?.cancel();
      setState(() => _typed = '');
      return;
    }
    if (_browsing && (_browser.currentState?.back() ?? false)) return;
    if (_statsOpen) {
      player.showStats.value = false;
      return;
    }
    if (_controls.hasFocus) {
      player.toggleInfo();
      _videoFocus.requestFocus();
      return;
    }
    final now = DateTime.now();
    if (_wantedOut == null ||
        now.difference(_wantedOut!) > const Duration(seconds: 3)) {
      _wantedOut = now;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(
              tr(
                'Press Back again to exit',
                'Premi ancora Indietro per uscire',
              ),
            ),
          ),
        );
      return;
    }
    // As with Home, nothing is closed (`MainActivity.popSystemNavigator`):
    // that takes "Exit Palinsestra", in the menu.
    if (Platform.isAndroid) return SystemNavigator.pop();
    await _leaveApp();
  }

  Future<void> _leaveApp() async {
    if (widget.tools != null) {
      _quit(); // already asks by itself whether a recording is in progress
      return;
    }
    if ((recorder?.active ?? false) && !await _confirmExit()) return;
    await SystemNavigator.pop();
  }

  Future<void> _searchTv() async {
    final text = await askName(
      context,
      title: tr('Search a channel', 'Cerca un canale'),
      initial: lib.query,
      label: tr('Name, group or number', 'Nome, gruppo o numero'),
    );
    if (text == null || !mounted) return;
    lib
      ..selectGroup(const [])
      ..search(text);
    widget.settings.addRecentSearch(text);
    _showBrowser(true);
    _browser.currentState?.showChannels();
  }

  /// Window actions, meaningless on a TV.
  static const _desktopOnly = {
    AppAction.fullscreen,
    AppAction.miniPlayer,
    AppAction.alwaysOnTop,
    AppAction.detach,
    AppAction.groupsColumn,
    AppAction.channelsColumn,
    AppAction.quickMenu,
    AppAction.help,
  };

  /// First what is useful while watching TV, then everything else.
  void _openQuickMenu() => unawaited(
    showTvMenu(
      context,
      title: player.channel?.name ?? 'Palinsestra',
      entries: () {
        final all = _menus();
        final commands = {
          for (final g in all)
            for (final c in g.commands) ?c.action: c,
        };
        final channel = player.channel;
        final live = channel != null && !MediaLibrary.isMedia(channel);
        return [
          ?commands[AppAction.guide],
          MenuCommand(
            tr('List of channels', 'Elenco dei canali'),
            () => _showBrowser(true),
          ),
          MenuCommand(tr('Search a channel…', 'Cerca un canale…'), _searchTv),
          if (player.previous case final p?)
            MenuCommand(
              tr('Back to ${p.name}', 'Torna a ${p.name}'),
              _lastChannel,
            ),
          if (live)
            MenuCommand(
              tr('In the favourites', 'Tra i preferiti'),
              _toggleCurrentFavorite,
              checked: lib.isFavoriteHere(channel.key),
            ),
          ?commands[AppAction.record],
          ?commands[AppAction.recordings],
          ?commands[AppAction.movies],
          ?commands[AppAction.tracks],
          ?commands[AppAction.stats],
          if (channel != null)
            MenuCommand(tr('Show link', 'Mostra link'), _showLink),
          MenuGroup(tr('Tiles (PiP)', 'Riquadri (PiP)'), [
            ?commands[AppAction.pip],
            ?commands[AppAction.pipSwap],
            ?commands[AppAction.pipClose],
          ]),
          MenuCommand(
            tr('Manage playlists and channels', 'Gestisci playlist e canali'),
            _openManage,
          ),
          MenuCommand(tr('Settings', 'Impostazioni'), _openSettings),
          MenuGroup(tr('All the functions', 'Tutte le funzioni'), [
            for (final g in usableEntries(all, without: _desktopOnly)) g,
            MenuCommand(
              tr('Remote control keys', 'Tasti del telecomando'),
              () => _openSettings(SettingsSection.keys),
            ),
          ]),
          MenuCommand(tr('Exit Palinsestra', 'Esci da Palinsestra'), _leaveApp),
        ];
      },
    ),
  );

  Widget _tvBrowser() => Positioned.fill(
    child: TvBrowser(
      key: _browser,
      library: lib,
      playback: player,
      locked: (c) =>
          lib.library != null && parental.requiresPin(c, lib.library!) ||
          ServerLocks.shared.closes(c.primary.entry),
      onWatch: (c) {
        if (c.key != player.channel?.key) player.play(c);
        _showBrowser(false);
      },
      onChannelMenu: (c, at) => _showChannelMenu(
        context,
        at,
        channel: c,
        library: lib,
        parental: parental,
        recorder: recorder,
        vpn: widget.tools?.vpn,
        onWatch: ([v]) {
          player.play(c, variant: v);
          _showBrowser(false);
        },
        onPip: widget.pip == null ? null : () => _addPip(c),
      ),
      onGroupMenu: (g, at) => _showGroupMenu(
        context,
        at,
        group: g,
        library: lib,
        parental: parental,
        vpn: widget.tools?.vpn,
      ),
      onMenu: _openQuickMenu,
      onManage: _openManage,
      onSearch: _searchTv,
      onClose: player.channel == null ? null : () => _showBrowser(false),
    ),
  );

  /// "Watch" on a reminder: the channel, if it is still in the library.
  void _watchReminder(Reminder r) {
    final channel = _reminderChannel(r);
    if (channel == null) {
      // The reminder stays: the playlist may be on its way.
      _sayAboutReminder(
        tr(
          '“${r.channelName}” is not in your playlists now',
          '"${r.channelName}" adesso non è nelle tue playlist',
        ),
      );
      return;
    }
    widget.reminders.dismiss(r);
    player.play(channel);
  }

  /// The same from the notice, which can be above another page.
  Future<void> _watchFromNotice(Reminder r) async {
    if (_reminderChannel(r) != null) {
      if (!await _backHome()) {
        _sayAboutReminder(
          tr(
            'Close this page first, then press Watch',
            'Chiudi prima questa pagina, poi premi Guarda',
          ),
        );
        return;
      }
      if (_tv) _showBrowser(false);
    }
    _watchReminder(r);
  }

  void _sayAboutReminder(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Closes what is open above the main page one step at a time, like Back: a
  /// page with something to lose asks first, and then it stays (`false`).
  Future<bool> _backHome() async {
    final navigator = Navigator.of(context);
    Route<void> top() {
      late Route<void> found;
      navigator.popUntil((r) {
        found = r;
        return true;
      });
      return found;
    }

    var steps = 0;
    for (var page = top(); !page.isFirst;) {
      await navigator.maybePop();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return false;
      final now = top();
      // Still there, under a question or after going back inside it.
      if (page.isActive && (now != page || ++steps > 3)) return false;
      if (now != page) steps = 0;
      page = now;
    }
    return mounted;
  }

  ChannelNode? _reminderChannel(Reminder r) => lib.library?.root.allChannels
      .where((c) => c.key.value == r.channelKey)
      .firstOrNull;

  bool _canRecordReminder(Reminder r) => switch (_reminderChannel(r)) {
    final c? => recorder?.canRecord(c) ?? false,
    _ => false,
  };

  /// "Record" on a reminder: the whole programme, without watching it.
  Future<void> _recordReminder(Reminder r) async {
    final channel = _reminderChannel(r), recorder = this.recorder;
    if (channel == null || recorder == null) return;
    if (!await allowedToRecord(recorder, channel)) return;
    final now = DateTime.now();
    final start = r.start.isAfter(now) ? r.start : now;
    // Without an end in the guide, two hours.
    final stop = r.stop ?? r.start.add(const Duration(hours: 2));
    String text;
    try {
      final problem = await recorder.spaceProblem();
      if (problem == null) {
        final conflict = recorder.conflict(channel, start, stop);
        final job = await recorder.record(
          channel,
          start: start,
          stop: stop,
          title: r.title,
        );
        widget.reminders.dismiss(r);
        text = [
          tr(
            'Recording “${job.title}” until ${formatTime(job.to)}',
            'Registro "${job.title}" fino alle ${formatTime(job.to)}',
          ),
          ?conflict,
        ].join('. ');
      } else {
        text = problem;
      }
    } on Object {
      text = tr(
        'Cannot write to ${recorder.directory}',
        'Non riesco a scrivere in ${recorder.directory}',
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Goes back to the channel watched before (and pressing again, to this one).
  void _lastChannel() {
    if (player.previous case final p?) player.play(p);
  }

  /// Pause and resume: without a channel it resumes the last one.
  void _playPause() {
    if (player.channel != null) {
      player.setPaused(!player.paused);
      player.showInfo();
    } else if (player.previous case final p?) {
      player.play(p);
    }
  }

  void _seek(int seconds) {
    player.seekBy(Duration(seconds: seconds));
    player.showInfo();
  }

  /// The channel moves to a separate window: here it stops, so only one
  /// connection remains.
  Future<void> _detach() async {
    final channel = player.channel, windows = widget.windows;
    if (channel == null ||
        windows == null ||
        player.official != null ||
        MediaLibrary.isMedia(channel)) {
      return;
    }
    await player.stop();
    try {
      await windows.open(channel);
    } on Object {
      if (!mounted) return;
      // Another one may have been chosen while the window did not arrive.
      if (player.channel == null) unawaited(player.play(channel));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Could not open a window', 'Non riesco ad aprire una finestra'),
          ),
        ),
      );
    }
  }

  /// Screen on while watching.
  late final KeepAwake _awake;

  /// The multiview is open or about to: asked twice, it opens once.
  bool _multiviewOpen = false;

  /// Its tiles, while they are on screen.
  MultiviewSession? _multiview;

  Future<void> _openMultiview() async {
    if (_multiviewOpen) return;
    if (widget.multiview case final support?) {
      _multiviewOpen = true;
      _awake.multiview = true;
      // Its tiles are enough: no double connections.
      await widget.pip?.closeAll();
      if (!mounted) return;
      try {
        await showMultiview(
          context,
          library: lib,
          playback: player,
          support: support,
          settings: widget.settings,
          onSession: (s) => _multiview = s,
        );
      } finally {
        _awake.multiview = false;
        _multiviewOpen = false;
      }
    }
  }

  /// Grid guide, with the channel being watched in a frame.
  void _openGuide() => showGuide(
    context,
    library: lib,
    playback: player,
    reminders: widget.reminders,
    video: widget.video,
    recorder: recorder,
  );

  void _openTracks() {
    if (player.channel != null) {
      showTracksDialog(context, player, settings: widget.settings);
    }
  }

  /// Next fit, written for a moment: with the key alone one could not tell
  /// which is active.
  void _cycleAspect() {
    if (player.channel == null) return;
    player.cycleAspect();
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Picture: ${player.aspect.value.label}',
              'Immagine: ${player.aspect.value.label}',
            ),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _toggleCurrentFavorite() {
    final c = player.channel;
    if (c != null && !MediaLibrary.isMedia(c)) lib.toggleFavorite(c);
  }

  void _showFavoriteList(int n) {
    final lists = lib.favoriteLists;
    if (n < lists.length) lib.selectFavorites(lists[n].id);
  }

  static const _plainDigits = [
    (LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0),
    (LogicalKeyboardKey.digit1, LogicalKeyboardKey.numpad1),
    (LogicalKeyboardKey.digit2, LogicalKeyboardKey.numpad2),
    (LogicalKeyboardKey.digit3, LogicalKeyboardKey.numpad3),
    (LogicalKeyboardKey.digit4, LogicalKeyboardKey.numpad4),
    (LogicalKeyboardKey.digit5, LogicalKeyboardKey.numpad5),
    (LogicalKeyboardKey.digit6, LogicalKeyboardKey.numpad6),
    (LogicalKeyboardKey.digit7, LogicalKeyboardKey.numpad7),
    (LogicalKeyboardKey.digit8, LogicalKeyboardKey.numpad8),
    (LogicalKeyboardKey.digit9, LogicalKeyboardKey.numpad9),
  ];

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  /// What each customisable action does.
  VoidCallback _handler(AppAction a) => switch (a) {
    AppAction.channelUp => () => _zap(1),
    AppAction.channelDown => () => _zap(-1),
    AppAction.variantNext => () => _stepVariant(1),
    AppAction.variantPrevious => () => _stepVariant(-1),
    AppAction.lastChannel => _lastChannel,
    AppAction.playPause => _playPause,
    AppAction.rewind => () => _seek(-10),
    AppAction.forward => () => _seek(10),
    AppAction.live => () {
      player.goLive();
      player.showInfo();
    },
    AppAction.record => _toggleRecord,
    AppAction.recordings => _openRecordings,
    AppAction.movies => () => _openMedia?.call(),
    AppAction.stop => () {
      player.stop();
      if (_tv) _focusTv();
    },
    AppAction.guide => _openGuide,
    AppAction.favorite => _toggleCurrentFavorite,
    AppAction.fullscreen => _toggleFullscreen,
    AppAction.quickMenu => _openQuickMenu,
    AppAction.miniPlayer => _toggleMini,
    AppAction.stats => () => player.showStats.value = !player.showStats.value,
    AppAction.tracks => _openTracks,
    AppAction.aspect => _cycleAspect,
    AppAction.mute => player.toggleMute,
    AppAction.volumeUp => () => player.changeVolume(5),
    AppAction.volumeDown => () => player.changeVolume(-5),
    AppAction.info => player.toggleInfo,
    AppAction.pip => _shrink,
    AppAction.pipSwap => _swapPip,
    AppAction.pipClose => _closePip,
    AppAction.alwaysOnTop => _toggleOnTop,
    AppAction.screenshot => () => takeScreenshot(context, player),
    AppAction.multiview => _openMultiview,
    AppAction.detach => _detach,
    AppAction.groupsColumn ||
    AppAction.channelsColumn when _tv => () => _showBrowser(!_tvPanel),
    AppAction.groupsColumn => _toggleGroups,
    AppAction.channelsColumn => _toggleChannels,
    AppAction.help => () => showShortcutsHelp(context, widget.settings),
  };

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      // Fixed: Ctrl+…, digits, Enter, Esc and "?".
      const SingleActivator(LogicalKeyboardKey.keyD, control: true): _once(
        _toggleCurrentFavorite,
      ),
      const SingleActivator(LogicalKeyboardKey.digit0, control: true): () =>
          lib.selectGroup(const []),
      for (var i = 0; i < _digits.length; i++)
        SingleActivator(_digits[i], control: true): () => _showFavoriteList(i),
      const SingleActivator(LogicalKeyboardKey.escape): _once(_leaveVideoOnly),
      for (final (i, (key, pad)) in _plainDigits.indexed) ...{
        UnlessTyping(SingleActivator(key)): _once(() => _digit(i)),
        UnlessTyping(SingleActivator(pad)): _once(() => _digit(i)),
      },
      if (_typed.isNotEmpty) ...{
        const UnlessTyping(SingleActivator(LogicalKeyboardKey.enter)):
            _goToNumber,
        const UnlessTyping(SingleActivator(LogicalKeyboardKey.numpadEnter)):
            _goToNumber,
      },
      const UnlessTyping(CharacterActivator('?')): _once(
        () => showShortcutsHelp(context, widget.settings),
      ),
      // Those of the menus: with ⌘ the macOS bar takes care of them.
      if (windowMenuBar)
        for (final MapEntry(:key, :value) in _menuKeys.entries)
          SingleActivator(key, control: true): _once(value),
      // Customisable (Settings › Keyboard and remote control); letters do not
      // trigger while typing.
      for (final a in AppAction.values)
        for (final k in widget.settings.keysOf(a))
          isTypingKey(k)
              ? UnlessTyping(SingleActivator(k))
              : SingleActivator(k): _repeating.contains(a)
              ? _handler(a)
              : _once(_handler(a)),
    },
    child: ValueListenableBuilder(
      valueListenable: player.showStats,
      builder: (context, _, page) => PopScope(
        // Back (remote control, Android) leaves full screen first.
        canPop: !_fullscreen && !_mini && !_tv && !_statsOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          // On phones Back closes the technical info first.
          if (_statsOpen && !_tv) {
            player.showStats.value = false;
          } else {
            _leaveVideoOnly();
          }
        },
        child: page!,
      ),
      child: Focus(
        focusNode: _page,
        autofocus: true,
        child: _chrome(
          Scaffold(
            key: _scaffold,
            // Narrow window (phone, half screen): the groups are in a drawer
            // that opens from the channel list button.
            drawer: _wide(context) || _fullscreen || _mini || _tv
                ? null
                : Drawer(
                    child: SafeArea(
                      child: Builder(
                        builder: (context) => ListenableBuilder(
                          listenable: lib,
                          builder: (context, _) => _GroupPanel(
                            library: lib,
                            vpn: widget.tools?.vpn,
                            parental: parental,
                            onPicked: () => Navigator.of(context).maybePop(),
                            onPlaylists: _openPlaylists,
                            onExport: _export,
                          ),
                        ),
                      ),
                    ),
                  ),
            body: ListenableBuilder(
              listenable: Listenable.merge([
                lib,
                player,
                widget.settings,
                _steps,
              ]),
              builder: (context, _) {
                final tv = _tv;
                final aside = _settingsOpen
                    ? settingsPanelWidth(
                        MediaQuery.sizeOf(context).width,
                        player,
                      )
                    : null;
                Widget pane = PlayerPane(
                  key: _playerKey,
                  controls: _controls,
                  onControlsHidden: tv ? _videoFocus.requestFocus : null,
                  guide: _guide,
                  settings: widget.settings,
                  pip: widget.pip,
                  onPip: _shrink,
                  onTop: _onTop,
                  onToggleOnTop: AppFolders.mobile ? null : _toggleOnTop,
                  playback: player,
                  video: widget.video,
                  fullscreen: _fullscreen || tv,
                  onToggleFullscreen: _toggleFullscreen,
                  mini: _mini,
                  // iPhone and iPad need the system player: it is not there.
                  onToggleMini: Platform.isIOS ? null : _toggleMini,
                  window: widget.window,
                  gestures: widget.settings.touchGestures,
                  touchLock: AppFolders.mobile,
                  onZap: _zap,
                  wheelZaps: widget.settings.wheelZaps,
                  onDetach:
                      widget.windows == null ||
                          MediaLibrary.isMedia(player.channel)
                      ? null
                      : _detach,
                  recorder: recorder,
                  media: widget.media,
                  // With a mouse there is a keyboard, and the bar stays short.
                  extra: TouchScope.of(context) ? _touchButtons() : const [],
                  leading: tv ? _tvButtons() : const [],
                  vpn: widget.tools?.vpn,
                  onLink: _showLink,
                  menu: tv ? null : _videoMenu,
                  coverLeft: _edgeOpen && _edgeEnabled(aside)
                      ? _edgeWidth(context) + _edgeNotch - _paneLeft
                      : 0,
                  statsBelow:
                      !_fullscreen &&
                      !_mini &&
                      !tv &&
                      MediaQuery.sizeOf(context).width < 700,
                );
                if (tv) {
                  pane = RemoteTarget(
                    key: const Key('tv-video'),
                    focusNode: _videoFocus,
                    onKey: _onVideoKey,
                    onTap: _onVideoOk,
                    onLongPress: _openQuickMenu,
                    // With the list open the controls underneath do not count.
                    child: ExcludeFocus(excluding: _browsing, child: pane),
                  );
                }
                final Widget body;
                if ((_fullscreen || _mini || tv) && !(tv && lib.isEmpty)) {
                  // Always inside a Padding: the video is not recreated.
                  body = Padding(
                    padding: EdgeInsets.only(left: aside ?? 0),
                    child: pane,
                  );
                } else if (lib.isEmpty) {
                  final page = Column(
                    children: [
                      if (widget.tools?.updater case final updater?)
                        UpdateNotice(updater: updater),
                      Expanded(
                        child: _EmptyState(
                          library: lib,
                          vpn: widget.tools?.vpn,
                          onVpn: _openVpn,
                          onRemote: _openRemote,
                        ),
                      ),
                    ],
                  );
                  return _clear(page);
                } else {
                  body = _mainLayout(pane, aside);
                }
                // Always the same Stack: the video is not recreated while a
                // number is typed.
                final page = Stack(
                  children: [
                    Positioned.fill(
                      child: EdgePanel(
                        key: _edge,
                        enabled: _edgeEnabled(aside),
                        width: _edgeWidth(context) + _edgeNotch,
                        onOpen: (on) => setState(() => _edgeOpen = on),
                        panel: (context) => SafeArea(
                          right: false,
                          child: _edgeContent(context),
                        ),
                        child: body,
                      ),
                    ),
                    if (tv && _browsing) _tvBrowser(),
                    ReminderNotice(
                      reminders: widget.reminders,
                      listOpen: _browsing,
                      notice: (r) => _ReminderBanner(
                        reminder: r,
                        reminders: widget.reminders,
                        onWatch: _watchFromNotice,
                        canRecord: _canRecordReminder,
                        onRecord: _recordReminder,
                      ),
                    ),
                    if (_zapTo ?? _steps.pending case final c?)
                      Positioned(
                        // Below the buttons in the corner.
                        top: tv ? TvScope.margin.top : 72,
                        right: tv ? TvScope.margin.right : 72,
                        child: _NumberEntry(
                          typed: _guide.number(c) ?? '',
                          message: c.name,
                        ),
                      ),
                    if (_typed.isNotEmpty)
                      Positioned(
                        top: tv ? TvScope.margin.top : 72,
                        right: tv ? TvScope.margin.right : 72,
                        child: _NumberEntry(
                          typed: _typed,
                          message: _numberMessage,
                        ),
                      ),
                  ],
                );
                return _clear(
                  page,
                  videoAbove: MediaQuery.sizeOf(context).width < 700,
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  /// [page] clear of the system bars and of the notch, which phones draw over
  /// it; only the full-screen video goes underneath. With [videoAbove] the strip
  /// under the clock is black, like the video. Always the same shape: the video
  /// is not recreated.
  Widget _clear(Widget page, {bool videoAbove = false}) {
    final inset = !_fullscreen && !_mini && !_tv;
    final top = MediaQuery.paddingOf(context).top;
    final black = inset && videoAbove && top > 0;
    final light = black || Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion(
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: light ? Brightness.light : Brightness.dark,
        statusBarBrightness: light ? Brightness.dark : Brightness.light,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: black ? BorderSide(width: top) : BorderSide.none),
        ),
        child: SafeArea(
          left: inset,
          top: inset,
          right: inset,
          bottom: inset,
          child: page,
        ),
      ),
    );
  }

  /// Title bar and menus around the page.
  Widget _chrome(Widget page) {
    final videoOnly = _fullscreen || _mini;
    return TitleBarSync(
      window: widget.window,
      playback: player,
      programme: () => switch (player.channel) {
        final c? => _guide.nowNext(c)?.now?.title,
        _ => null,
      },
      videoOnly: videoOnly,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          lib,
          player,
          player.aspect,
          player.showStats,
          player.sleepTimer,
          widget.settings,
          parental,
          ?widget.pip,
          ?recorder,
          ?widget.tools?.vpn,
          ?widget.tools?.updater,
        ]),
        builder: (context, page) => AppMenuBar(
          menus: systemMenuBar || windowMenuBar ? _menus() : const [],
          visible: !videoOnly,
          child: page!,
        ),
        child: page,
      ),
    );
  }

  Future<void> _addPlaylist() => _guarded(
    context,
    parental,
    _playlistsLocked,
    () => showAddSourceDialog(context, lib),
  );

  /// Playlists to manage with the phone (where possible: see `main.dart`).
  VoidCallback? get _openRemote => switch (widget.remote) {
    final r? => () => _guarded(
      context,
      parental,
      _playlistsLocked,
      () => showRemoteDialog(context, r),
    ),
    _ => null,
  };

  /// Everything that can be managed from another device, with the remote
  /// control.
  VoidCallback? get _openManage => switch (widget.remote) {
    final r? => () => _guarded(
      context,
      parental,
      _playlistsLocked,
      () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => DeviceListsPage(
            call: r.call,
            groups: lib.sourceGroups,
            own: () => lib.ownFiles,
            entries: [
              if (widget.tools?.vpn != null)
                (icon: Icons.shield_outlined, label: 'VPN', open: _openVpn),
              (
                icon: Icons.phonelink,
                label: tr(
                  'Manage from your phone or computer',
                  'Gestisci dal telefono o dal computer',
                ),
                open: () => unawaited(showRemoteDialog(context, r)),
              ),
              if (widget.devices case final d?)
                (
                  icon: Icons.connected_tv,
                  label: tr(
                    'TVs and other devices, synchronisation',
                    'TV e altri dispositivi, sincronia',
                  ),
                  open: () => unawaited(openDevicesPage(context, d)),
                ),
              (
                icon: Icons.playlist_play,
                label: tr(
                  'Files, guides and other playlist options',
                  'File, guide e altre opzioni delle playlist',
                ),
                open: () => unawaited(showPlaylistManager(context, lib)),
              ),
            ],
          ),
        ),
      ),
    ),
    _ => null,
  };

  /// TVs and other devices with Palinsestra, to manage from here.
  VoidCallback? get _openDevices => switch (widget.devices) {
    final d? => () => _guarded(
      context,
      parental,
      _playlistsLocked,
      () => openDevicesPage(context, d),
    ),
    _ => null,
  };

  Future<void> _openPlaylists() => _guarded(
    context,
    parental,
    _playlistsLocked,
    () => showPlaylistManager(context, lib, onManage: _openManage),
  );

  /// Exports to a file [source] or, without it, the one the user chooses.
  Future<void> _export([PlaylistSource? source]) => _guarded(
    context,
    parental,
    _playlistsLocked,
    () => source == null
        ? exportSomePlaylist(context, lib)
        : showExportDialog(context, lib, source),
  );

  /// The settings are open: the video steps aside.
  bool _settingsOpen = false;

  Future<void> _openSettings([SettingsSection? section]) => _guarded(
    context,
    parental,
    section == SettingsSection.vpn ? _vpnLocked : _settingsLocked,
    () async {
      // They would not fit in the mini player's small window.
      if (_mini) _leaveVideoOnly();
      setState(() => _settingsOpen = true);
      try {
        await showSettings(
          context,
          SettingsScope(
            widget.settings,
            parental: parental,
            library: lib,
            reminders: widget.reminders,
            recorder: recorder,
            tools: widget.tools,
            sync: widget.sync,
            remote: widget.remote,
            devices: widget.devices,
          ),
          playback: player,
          section: section,
        );
      } finally {
        if (mounted) setState(() => _settingsOpen = false);
      }
    },
  );

  Future<void> _openVpn() => _openSettings(SettingsSection.vpn);

  void _refreshPlaylists() {
    if (!lib.loading) unawaited(lib.refreshNow());
  }

  /// The cursor in the search, whatever is on screen.
  void _focusSearch() {
    if (lib.isEmpty) return;
    if (_tv) {
      unawaited(_searchTv());
      return;
    }
    _leaveVideoOnly();
    widget.settings.showChannels = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  Future<void> _askNumber() async {
    if (TouchScope.of(context)) {
      final channel = await askChannelByNumber(context, lib);
      if (channel != null) await player.play(channel);
      return;
    }
    final text = await askName(
      context,
      title: tr('Go to the channel', 'Vai al canale'),
      label: tr('Number', 'Numero'),
    );
    if (text == null || !mounted) return;
    final n = int.tryParse(text);
    final channel = n == null ? null : lib.channelByNumber(n);
    if (channel != null) {
      await player.play(channel);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'No channel with the number $text',
            'Nessun canale con il numero $text',
          ),
        ),
      ),
    );
  }

  /// What can only be done from the keyboard in full screen, for those using
  /// their fingers. First buttons of the bar on TV, written out: the guide must
  /// not have to be hunted for.
  List<Widget> _tvButtons() => [
    for (final (key, icon, label, action) in [
      ('osd-guide', Icons.grid_on, tr('TV guide', 'Guida TV'), _openGuide),
      (
        'osd-channels',
        Icons.list,
        tr('Channels', 'Canali'),
        () => _showBrowser(true),
      ),
      (
        'osd-stats',
        Icons.analytics_outlined,
        tr('Technical info', 'Info tecniche'),
        () => player.showStats.value = !player.showStats.value,
      ),
      ('osd-link', Icons.link, 'Link', _showLink),
      ('osd-menu', Icons.more_horiz, tr('More', 'Altro'), _openQuickMenu),
    ])
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilledButton.tonalIcon(
          key: Key(key),
          // The chosen one is light: from the couch the border alone is hard to
          // see.
          style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? const Color(0xFF7FDCC0)
                  : Colors.white12,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? const Color(0xFF06261D)
                  : Colors.white,
            ),
          ),
          onPressed: action,
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
  ];

  List<Widget> _touchButtons() {
    Widget button(
      String key,
      String tooltip,
      IconData icon,
      VoidCallback onPressed,
    ) => IconButton(
      key: Key(key),
      tooltip: tooltip,
      color: Colors.white,
      onPressed: onPressed,
      icon: Icon(icon),
    );
    // Episodes already have their own buttons.
    if (MediaLibrary.isMedia(player.channel)) return const [];
    // Previous and next channel are already in the bar, with − and +.
    return [
      button(
        'touch-number',
        tr('Go to the channel number', 'Vai al numero del canale'),
        Icons.dialpad,
        _askNumber,
      ),
    ];
  }

  Future<void> _newFavoriteList() async {
    final name = await askName(context, title: tr('New list', 'Nuova lista'));
    if (name != null) {
      lib.selectFavorites(await lib.createFavoriteList(name));
    }
  }

  void _quit() => unawaited(widget.tools?.quit());

  /// Menu shortcuts with Ctrl (⌘ on macOS).
  late final _menuKeys = <LogicalKeyboardKey, VoidCallback>{
    LogicalKeyboardKey.keyO: _addPlaylist,
    LogicalKeyboardKey.keyR: _refreshPlaylists,
    LogicalKeyboardKey.keyF: _focusSearch,
    LogicalKeyboardKey.comma: _openSettings,
    LogicalKeyboardKey.keyQ: _quit,
  };

  /// Everything the app can do, in a single place.
  List<MenuGroup> _menus() {
    const line = MenuLine();
    final settings = widget.settings, pip = widget.pip, tools = widget.tools;
    final channel = player.channel;
    final watching = channel != null;
    // A film is not a channel: no favourites, numbers or variants.
    final live = MediaLibrary.isMedia(channel) ? null : channel;
    final tiles = pip?.tiles ?? const <PipTile>[];
    final hasPlaylists = !lib.isEmpty;
    final timer = player.sleepTimer;
    final programmeEnd = watching ? _guide.nowNext(channel)?.now?.stop : null;

    /// A keyboard action, with the key chosen by the user.
    MenuCommand act(
      AppAction a,
      String label, {
      bool on = true,
      bool? checked,
      bool anywhere = false,
      LogicalKeyboardKey? shortcut,
      String? hint,
    }) => MenuCommand(
      label,
      on ? _handler(a) : null,
      checked: checked,
      hint: hint ?? keyboardHint(settings.keysOf(a)),
      shortcut: shortcut,
      action: a,
      anywhere: anywhere,
    );
    MenuCommand flag(String label, bool value, ValueChanged<bool> set) =>
        MenuCommand(label, () => set(!value), checked: value);
    MenuCommand withKey(
      String label,
      LogicalKeyboardKey key, {
      bool on = true,
    }) => MenuCommand(label, on ? _menuKeys[key] : null, shortcut: key);

    final about = MenuCommand(
      tr('About Palinsestra', 'Informazioni su Palinsestra'),
      () => showPalinsestraAbout(context),
    );
    final updates = MenuCommand(switch (tools?.updater?.stage) {
      UpdateStage.available => tr(
        'Updates… (there is a new version)',
        'Aggiornamenti… (c\'è una versione nuova)',
      ),
      UpdateStage.building => tr(
        'Updates… (in progress)',
        'Aggiornamenti… (in corso)',
      ),
      UpdateStage.ready => tr(
        'Updates… (ready: restart)',
        'Aggiornamenti… (pronta: riavvia)',
      ),
      _ => tr('Updates…', 'Aggiornamenti…'),
    }, () => openUpdates(context, tools?.updater, addon: tools?.addon));
    final preferences = withKey(
      tr('Settings…', 'Impostazioni…'),
      LogicalKeyboardKey.comma,
    );

    return [
      if (systemMenuBar)
        MenuGroup('Palinsestra', [
          about,
          updates,
          line,
          preferences,
          line,
          ...macAppEntries,
        ]),
      MenuGroup('&File', [
        withKey(
          tr('Add playlist…', 'Aggiungi playlist…'),
          LogicalKeyboardKey.keyO,
        ),
        MenuCommand(
          tr('Link a Palinsestra server…', 'Collega un server Palinsestra…'),
          () => _guarded(
            context,
            parental,
            _playlistsLocked,
            () => showAddServerDialog(context, lib),
          ),
        ),
        MenuCommand(
          tr('Export a playlist…', 'Esporta una playlist…'),
          hasPlaylists ? _export : null,
        ),
        line,
        MenuCommand(
          tr('Playlist manager…', 'Gestore playlist…'),
          _openPlaylists,
        ),
        if (_openManage case final open?)
          MenuCommand(
            tr(
              'Playlist settings and LCN numbers…',
              'Impostazioni e numeri LCN delle playlist…',
            ),
            open,
          ),
        if (_openRemote case final open?)
          MenuCommand(
            tr(
              'Manage from another device…',
              'Gestisci da un altro dispositivo…',
            ),
            open,
          ),
        if (_openDevices case final open?)
          MenuCommand(
            tr('TVs and other devices…', 'TV e altri dispositivi…'),
            open,
          ),
        if (widget.devices?.installer case final installer?)
          MenuCommand(
            tr(
              'Install on a TV or a phone…',
              'Installa su una TV o un telefono…',
            ),
            () => openInstallPage(context, installer),
          ),
        withKey(
          tr('Update the playlists', 'Aggiorna le playlist'),
          LogicalKeyboardKey.keyR,
          on: hasPlaylists && !lib.loading,
        ),
        MenuCommand(
          tr('Duplicate cleanup…', 'Pulizia doppioni…'),
          hasPlaylists
              ? () => _guarded(
                  context,
                  parental,
                  _playlistsLocked,
                  () => showDuplicates(context, lib),
                )
              : null,
        ),
        MenuGroup(tr('Playlist profiles', 'Profili di playlist'), [
          for (final p in lib.profiles)
            MenuCommand(
              p.name,
              () => applyProfileWithUndo(context, lib, p),
              checked: p.id == lib.activeSourceProfile?.id,
            ),
          if (lib.profiles.isNotEmpty) line,
          MenuCommand(
            tr(
              'Save the active playlists as a profile…',
              'Salva le playlist attive come profilo…',
            ),
            hasPlaylists ? () => saveNewProfile(context, lib) : null,
          ),
          MenuCommand(
            tr('Manage profiles…', 'Gestisci profili…'),
            lib.profiles.isEmpty
                ? null
                : () => showProfilesDialog(context, lib),
          ),
        ]),
        MenuCommand(
          tr('TV guides (XMLTV)…', 'Guide TV (XMLTV)…'),
          () => showGuidesDialog(context, lib),
        ),
        line,
        MenuCommand(
          tr(
            'Backup, restore and WorldLiveTV…',
            'Backup, ripristino e WorldLiveTV…',
          ),
          tools == null || !tools.computer
              ? null
              : () => _openSettings(SettingsSection.backup),
        ),
        if (!systemMenuBar) ...[
          line,
          preferences,
          withKey(
            tr('Exit', 'Esci'),
            LogicalKeyboardKey.keyQ,
            on: tools?.computer ?? false,
          ),
        ],
      ]),
      if (systemMenuBar) macEditMenu,
      MenuGroup(tr('&Channels', '&Canali'), [
        withKey(
          tr('Search…', 'Cerca…'),
          LogicalKeyboardKey.keyF,
          on: hasPlaylists,
        ),
        MenuCommand(
          tr('Go to number…', 'Vai al numero…'),
          hasPlaylists ? _askNumber : null,
          hint: '0…9',
        ),
        line,
        act(
          AppAction.channelUp,
          tr('Next channel', 'Canale successivo'),
          on: hasPlaylists,
        ),
        act(
          AppAction.channelDown,
          tr('Previous channel', 'Canale precedente'),
          on: hasPlaylists,
        ),
        act(
          AppAction.variantNext,
          tr('Next variant', 'Variante successiva'),
          on: player.variantIndex != null,
        ),
        act(
          AppAction.variantPrevious,
          tr('Previous variant', 'Variante precedente'),
          on: player.variantIndex != null,
        ),
        act(
          AppAction.lastChannel,
          tr('Last channel watched', 'Ultimo canale guardato'),
          on: player.previous != null,
        ),
        line,
        act(
          AppAction.favorite,
          tr(
            'Current channel in the favourites',
            'Canale in visione nei preferiti',
          ),
          on: live != null,
          checked: live != null && lib.isFavoriteHere(live.key),
          shortcut: LogicalKeyboardKey.keyD,
        ),
        MenuGroup(tr('Show', 'Mostra'), [
          MenuCommand(
            tr('All channels', 'Tutti i canali'),
            () => lib.selectGroup(const []),
            checked: lib.favoriteListId == null && lib.groupPath.isEmpty,
            shortcut: LogicalKeyboardKey.digit0,
          ),
          for (final (i, l) in lib.favoriteLists.indexed)
            MenuCommand(
              l.name,
              () => lib.selectFavorites(l.id),
              checked: lib.favoriteListId == l.id,
              shortcut: i < _digits.length ? _digits[i] : null,
            ),
          line,
          MenuCommand(
            tr('New favourites list…', 'Nuova lista di preferiti…'),
            _newFavoriteList,
          ),
        ]),
        MenuGroup(tr('Sort', 'Ordina'), [
          for (final MapEntry(:key, :value) in _sortLabels.entries)
            MenuCommand(
              value,
              () => lib.setChannelSort(key),
              checked: lib.channelSort == key,
            ),
          line,
          MenuCommand(
            tr('Edit order by hand', 'Modifica ordine a mano'),
            lib.canReorder ? () => lib.setReordering(!lib.reordering) : null,
            checked: lib.reordering,
          ),
          MenuCommand(
            tr('Number the listed channels…', 'Numera i canali in elenco…'),
            hasPlaylists ? () => showNumberInOrder(context, lib) : null,
          ),
          MenuCommand(
            tr('Remove the numbers I gave', 'Togli i numeri dati da me'),
            lib.numbers.isEmpty ? null : () => clearNumbers(context, lib),
          ),
          line,
          MenuCommand(
            tr('History of the order…', 'Cronologia dell\'ordine…'),
            () => _guarded(
              context,
              parental,
              _playlistsLocked,
              () => showVersionHistory(context, lib, HistoryScope.order),
            ),
          ),
        ]),
        MenuGroup(tr('Filter', 'Filtra'), [
          flag(
            tr('Only channels with a guide', 'Solo canali con la guida'),
            lib.filterGuide,
            (v) => lib.setFilters(withGuide: v),
          ),
          flag(
            tr('Only favourites', 'Solo preferiti'),
            lib.filterFavorites,
            (v) => lib.setFilters(favoritesOnly: v),
          ),
          flag(
            tr(
              'Without those broken at the last check',
              "Senza quelli guasti all'ultimo controllo",
            ),
            lib.filterWorking,
            (v) => lib.setFilters(working: v),
          ),
          if (lib.sources.length > 1) ...[
            line,
            MenuCommand(
              tr('All playlists', 'Tutte le playlist'),
              () => lib.setFilters(clearSource: true),
              checked: lib.filterSource == null,
            ),
            for (final s in lib.sources)
              MenuCommand(
                tr('Only ${s.name}', 'Solo ${s.name}'),
                () => lib.setFilters(source: s.id),
                checked: lib.filterSource == s.id,
              ),
          ],
          line,
          MenuCommand(
            tr('Remove the filters', 'Togli i filtri'),
            lib.hasFilters ? lib.clearFilters : null,
          ),
        ]),
        line,
        MenuGroup(
          tr(
            'Variants of the current channel',
            'Varianti del canale in visione',
          ),
          [
            if (live != null && !live.isFlat)
              for (final (i, v) in live.variants.indexed)
                MenuCommand(
                  '${i + 1}. ${v.label} (${v.source.name})',
                  () => player.play(live, variant: v),
                  checked: identical(player.variant, v),
                ),
          ],
        ),
        MenuCommand(
          tr('Number of the current channel…', 'Numero del canale in visione…'),
          live == null ? null : () => showNumberDialog(context, lib, live),
        ),
        MenuCommand(
          tr('VPN of the current channel…', 'VPN del canale in visione…'),
          switch (tools?.vpn) {
            final vpn?
                when live != null &&
                    vpn.profiles.isNotEmpty &&
                    live.primary.route.isNotEmpty =>
              () => _guarded(
                context,
                parental,
                _vpnLocked,
                () => showVpnChoice(
                  context,
                  vpn,
                  label: live.name,
                  route: live.primary.route,
                  sources: lib.sources,
                  among: lib.visibleChannels,
                ),
              ),
            _ => switch (live == null ? null : serverVpnOf(live)) {
              final server? => () => _guarded(
                context,
                parental,
                _vpnLocked,
                () async {
                  if (await showServerVpnChoice(
                        context,
                        server,
                        label: live!.name,
                        among: lib.visibleChannels,
                      ) &&
                      player.channel?.key == live.key) {
                    // Whoever is watching restarts from the new route.
                    await player.play(live);
                  }
                },
              ),
              _ => null,
            },
          },
        ),
        MenuCommand(
          tr(
            'Information about the current channel',
            'Informazioni sul canale in visione',
          ),
          live == null ? null : () => _showChannelInfo(context, live, lib),
        ),
        MenuCommand(
          tr('Link of the current channel…', 'Link del canale in visione…'),
          player.channel == null ? null : _showLink,
        ),
      ]),
      MenuGroup(tr('&Playback', '&Riproduzione'), [
        act(
          AppAction.playPause,
          player.ended
              ? tr('Watch again', 'Riguarda')
              : watching && !player.paused
              ? tr('Pause', 'Pausa')
              : tr('Resume', 'Riprendi'),
          on: watching || player.previous != null,
          anywhere: true,
        ),
        act(
          AppAction.stop,
          tr('Stop the channel', 'Ferma il canale'),
          on: watching,
          anywhere: true,
        ),
        line,
        act(
          AppAction.rewind,
          tr('Back 10 seconds', 'Indietro di 10 secondi'),
          on: watching,
        ),
        act(
          AppAction.forward,
          tr('Forward 10 seconds', 'Avanti di 10 secondi'),
          on: watching,
        ),
        act(
          AppAction.live,
          tr('Back to live', 'Torna in diretta'),
          on: watching,
        ),
        line,
        act(
          AppAction.mute,
          tr('Mute', 'Muto'),
          checked: player.muted,
          anywhere: true,
        ),
        act(
          AppAction.volumeUp,
          tr('Turn the volume up', 'Alza il volume'),
          anywhere: true,
        ),
        act(
          AppAction.volumeDown,
          tr('Turn the volume down', 'Abbassa il volume'),
          anywhere: true,
        ),
        MenuGroup(tr('Audio output', 'Uscita audio'), [
          for (final o in AudioOutput.values)
            MenuCommand(
              o.label,
              () => settings.audioOutput = o,
              checked: settings.audioOutput == o,
            ),
          line,
          if (fullAudio) ...[
            flag(
              tr('Levelled volume', 'Volume livellato'),
              settings.volumeNormalization,
              (v) => settings.volumeNormalization = v,
            ),
            flag(
              tr(
                'Dolby and DTS to the AV receiver',
                'Dolby e DTS al sintoamplificatore',
              ),
              settings.audioPassthrough,
              (v) => settings.audioPassthrough = v,
            ),
          ],
        ]),
        act(
          AppAction.tracks,
          tr('Audio, subtitles and picture…', 'Audio, sottotitoli e immagine…'),
          on: watching,
        ),
        MenuGroup(DataSaver.title, [
          MenuCommand(
            tr('Off: the best quality', 'Spento: la qualità migliore'),
            () => settings.qualityLimit = null,
            checked: settings.qualityLimit == null,
          ),
          for (final max in DataSaver.choices)
            MenuCommand(
              DataSaver.name(max),
              () => settings.qualityLimit = max,
              checked: settings.qualityLimit == max,
            ),
          if (settings.metered != null) ...[
            line,
            flag(
              tr('Only on metered networks', 'Solo sulle reti a consumo'),
              settings.saverOnMetered,
              (v) => settings.saverOnMetered = v,
            ),
          ],
        ]),
        line,
        MenuGroup(tr('Sleep timer', 'Timer di spegnimento'), [
          for (final m in sleepChoices)
            MenuCommand(
              tr('In $m minutes', 'Tra $m minuti'),
              () => timer.start(Duration(minutes: m)),
            ),
          MenuCommand(
            tr('At the end of the programme', 'A fine programma'),
            programmeEnd != null && programmeEnd.isAfter(DateTime.now())
                ? () => timer.startAt(programmeEnd)
                : null,
          ),
          MenuCommand(
            tr('You choose…', 'Scegli tu…'),
            () => askSleepMinutes(context, timer),
          ),
          line,
          if (SleepTimer.canCloseApp)
            flag(
              tr('At the end close the app', "Alla fine chiudi l'app"),
              timer.action == SleepAction.closeApp,
              (v) => timer.action = v
                  ? SleepAction.closeApp
                  : SleepAction.stopPlayback,
            ),
          MenuCommand(
            tr('Cancel the timer', 'Annulla il timer'),
            timer.active ? timer.cancel : null,
          ),
        ]),
      ]),
      MenuGroup(tr('P&rogrammes', '&Programmi'), [
        act(AppAction.guide, tr('TV guide', 'Guida TV'), on: hasPlaylists),
        act(
          AppAction.movies,
          tr('Films and series', 'Film e serie'),
          on: _openMedia != null,
        ),
        line,
        act(
          AppAction.record,
          live != null && recorder?.recordingOf(live) != null
              ? tr('Stop the recording', 'Ferma la registrazione')
              : tr('Record the channel…', 'Registra il canale…'),
          on: live != null && (recorder?.canRecord(live) ?? false),
        ),
        act(
          AppAction.recordings,
          tr('Recordings', 'Registrazioni'),
          on: recorder != null,
        ),
        MenuCommand(
          tr('New automatic recording…', 'Nuova registrazione automatica…'),
          switch (recorder) {
            final r? => () => showRuleDialog(context, r, channel: live),
            _ => null,
          },
        ),
      ]),
      MenuGroup(tr('&View', '&Vista'), [
        act(
          AppAction.groupsColumn,
          tr('Groups column', 'Colonna dei gruppi'),
          on: hasPlaylists,
          checked: _wide(context) && settings.showGroups,
        ),
        act(
          AppAction.channelsColumn,
          tr('Channels column', 'Colonna dei canali'),
          on: hasPlaylists,
          checked: settings.showChannels,
        ),
        line,
        act(AppAction.quickMenu, tr('Quick menu', 'Menù rapido')),
        act(
          AppAction.info,
          tr('Channel bar', 'Barra del canale'),
          on: watching,
        ),
        act(
          AppAction.stats,
          tr('Technical info', 'Info tecniche'),
          on: watching,
          checked: player.showStats.value,
        ),
        MenuGroup(tr('Picture', 'Immagine'), [
          for (final a in VideoAspect.values)
            MenuCommand(
              a.label,
              () => player.aspect.value = a,
              checked: player.aspect.value == a,
            ),
          line,
          act(
            AppAction.aspect,
            tr('Next fit', 'Adattamento successivo'),
            on: watching,
          ),
          line,
          if (fullVideo)
            flag(
              tr('Deinterlacing', 'Deinterlacciamento'),
              settings.deinterlace,
              (v) => settings.deinterlace = v,
            ),
          flag(
            tr('Hardware decoding', 'Decodifica hardware'),
            settings.hardwareDecoding,
            (v) => settings.hardwareDecoding = v,
          ),
        ]),
        act(
          AppAction.screenshot,
          tr('Save the frame', 'Salva il fotogramma'),
          on: watching,
        ),
        line,
        act(
          AppAction.fullscreen,
          tr('Full screen', 'Schermo intero'),
          on: hasPlaylists,
          checked: _fullscreen,
        ),
        act(
          AppAction.miniPlayer,
          tr('Mini player', 'Mini lettore'),
          on: hasPlaylists,
          checked: _mini,
        ),
        act(
          AppAction.alwaysOnTop,
          tr('Always on top', 'Sempre in primo piano'),
          checked: _onTop,
        ),
        act(
          AppAction.detach,
          tr('Channel in a separate window', 'Canale in una finestra a parte'),
          on: live != null && widget.windows != null,
        ),
        line,
        MenuGroup(tr('Tiles (PiP)', 'Riquadri (PiP)'), [
          act(
            AppAction.pip,
            tr(
              'Shrink the channel into a tile',
              'Riduci il canale in un riquadro',
            ),
            on: live != null && pip != null,
          ),
          act(
            AppAction.pipSwap,
            tr('Swap with the main channel', 'Scambia con il canale grande'),
            on: tiles.isNotEmpty,
          ),
          act(
            AppAction.pipClose,
            tr('Close the last tile', "Chiudi l'ultimo riquadro"),
            on: tiles.isNotEmpty,
          ),
          MenuCommand(
            tr('Close all the tiles', 'Chiudi tutti i riquadri'),
            tiles.isEmpty ? null : () => pip!.closeAll(),
          ),
          line,
          for (final c in PipCorner.values)
            MenuCommand(
              c.label,
              () => settings.pipCorner = c,
              checked: settings.pipCorner == c,
            ),
          line,
          for (final s in PipSize.values)
            MenuCommand(
              s.label,
              () => settings.pipSize = s,
              checked: settings.pipSize == s,
            ),
        ]),
        act(
          AppAction.multiview,
          'Multiview',
          on: hasPlaylists && widget.multiview != null,
        ),
        line,
        MenuGroup(tr('TV interface', 'Interfaccia per la TV'), [
          for (final m in TvUi.values)
            MenuCommand(
              m.label,
              () => settings.tvUi = m,
              checked: settings.tvUi == m,
            ),
        ]),
        MenuGroup(tr('Touch mode', 'Modalità touch'), [
          for (final m in TouchUi.values)
            MenuCommand(
              m.label,
              () => settings.touchUi = m,
              checked: settings.touchUi == m,
            ),
        ]),
        MenuGroup(tr('Theme', 'Tema'), [
          for (final (mode, label) in [
            (ThemeMode.dark, tr('Dark', 'Scuro')),
            (ThemeMode.light, tr('Light', 'Chiaro')),
            (ThemeMode.system, tr('Like the system', 'Come il sistema')),
          ])
            MenuCommand(
              label,
              () => settings.themeMode = mode,
              checked: settings.themeMode == mode,
            ),
        ]),
      ]),
      MenuGroup(tr('&Tools', '&Strumenti'), [
        MenuCommand('VPN…', tools?.vpn == null ? null : _openVpn),
        MenuCommand(
          tr('Parental control…', 'Controllo parentale…'),
          () => _openSettings(SettingsSection.people),
        ),
        MenuCommand(
          tr('Block right away with the PIN', 'Blocca subito con il PIN'),
          parental.enabled && parental.unlocked || ServerLocks.shared.any
              ? _lockNow
              : null,
        ),
        line,
        MenuGroup(tr('User', 'Utente'), [
          for (final u in settings.users)
            MenuCommand(
              u.name,
              () => settings.switchUser(u.id),
              checked: u.id == settings.user.id,
            ),
        ]),
        MenuCommand(
          tr('Customise the shortcuts…', 'Personalizza le scorciatoie…'),
          () => _openSettings(SettingsSection.keys),
        ),
      ]),
      if (systemMenuBar) macWindowMenu,
      MenuGroup(tr('&Help', '&Aiuto'), [
        act(
          AppAction.help,
          tr(
            'Keyboard and remote control shortcuts',
            'Scorciatoie da tastiera e telecomando',
          ),
          hint: '?',
        ),
        if (!systemMenuBar) ...[line, updates, about],
      ]),
    ];
  }

  late final _guide = PlayerGuide(
    nowNext: (c) => lib.nowNext(player.variant ?? c.primary),
    number: _numberOf,
  );

  /// Channel number: given by the user or `tvg-chno`, otherwise the position in
  /// the list, if typing it on the keyboard or remote control opens the channel.
  String? _numberOf(ChannelNode channel) {
    if (lib.numberOf(channel) case final n?) {
      return n == n.roundToDouble()
          ? '${n.round()}'
          : '$n'.replaceAll('.', ',');
    }
    final list = lib.visibleChannels;
    if (!identical(list, _places.list)) _places = (list: list, of: {});
    return _places.of.putIfAbsent(channel.key, () {
      final n = list.indexWhere((c) => c.key == channel.key) + 1;
      final found = n > 0 ? lib.channelByNumber(n) : null;
      return found?.key == channel.key ? '$n' : null;
    });
  }

  /// Kept as long as the list is the same: the number is asked at every draw.
  ({List<ChannelNode>? list, Map<ChannelKey, String?> of}) _places = (
    list: null,
    of: {},
  );

  final _scaffold = GlobalKey<ScaffoldState>();

  /// The player moves, it is not recreated, with full screen and when the phone
  /// turns: a protected channel would be opened again.
  final _playerKey = GlobalKey();
  final _searchFocus = FocusNode(
    debugLabel: tr('Search channel', 'Cerca canale'),
  );

  /// Three columns (groups, channels, video) only if there is room.
  static bool _wide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1000;

  // ----------------------------------------------- list from the edge

  final _edge = GlobalKey<EdgePanelState>();
  bool _edgeOpen = false;

  /// Below this width only the channels fit.
  static const _edgeBoth = 760.0;

  /// Only where the list is not already on screen.
  bool _edgeEnabled(double? aside) {
    if (_tv || _mini || aside != null || lib.isEmpty) return false;
    // Nothing on top of the official players, not even the list from the edge.
    if (player.official != null) return false;
    if (_fullscreen) return true;
    final s = widget.settings;
    return MediaQuery.sizeOf(context).width >= 700 &&
        !s.showChannels &&
        !(_wide(context) && s.showGroups);
  }

  static double _edgeWidth(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width >= _edgeBoth ? 571 : (width - 60).clamp(200, 340);
  }

  /// In full screen the list from the edge starts beside the notch.
  double get _edgeNotch => _fullscreen ? MediaQuery.paddingOf(context).left : 0;

  /// Where the video begins: in full screen at the edge, otherwise after the
  /// strip of the hidden columns.
  double get _paneLeft => _fullscreen ? 0 : 49;

  /// Groups and channels over the video.
  Widget _edgeContent(BuildContext context) {
    final channels = _channelPanel(open: null, hide: null);
    if (MediaQuery.sizeOf(context).width < _edgeBoth) return channels;
    final settings = widget.settings;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 230,
          child: _GroupPanel(
            library: lib,
            vpn: widget.tools?.vpn,
            parental: parental,
            onPlaylists: _openPlaylists,
            onExport: _export,
            // In full screen there is nowhere to pin it.
            onPin: _fullscreen
                ? null
                : () {
                    settings
                      ..showGroups = true
                      ..showChannels = true;
                  },
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: channels),
      ],
    );
  }

  /// Right click on the video: what can be done now with what is being watched.
  /// The entries are those of the menus at the top of the window.
  ContextItems _videoMenu(Offset at) {
    final all = _menus();
    final commands = {
      for (final g in all)
        for (final c in g.commands) ?c.action: c,
    };
    MenuGroup? group(String label) {
      for (final g in all) {
        for (final e in g.entries) {
          if (e is MenuGroup && e.label == label) return e;
        }
      }
      return null;
    }

    const line = MenuLine();
    final channel = player.channel;
    if (channel == null) {
      return contextEntries(context, at, [
        ?commands[AppAction.playPause],
        ?commands[AppAction.guide],
        ?commands[AppAction.movies],
        ?commands[AppAction.recordings],
        line,
        MenuCommand(tr('Add playlist…', 'Aggiungi playlist…'), _addPlaylist),
        MenuCommand(
          tr('Playlist manager…', 'Gestore playlist…'),
          _openPlaylists,
        ),
        MenuCommand(tr('Settings…', 'Impostazioni…'), _openSettings),
      ]);
    }
    return contextEntries(context, at, [
      ?commands[AppAction.playPause],
      ?commands[AppAction.stop],
      ?commands[AppAction.live],
      line,
      if (!MediaLibrary.isMedia(channel)) ...[
        ?commands[AppAction.channelUp],
        ?commands[AppAction.channelDown],
        ?commands[AppAction.lastChannel],
        ?group(
          tr(
            'Variants of the current channel',
            'Varianti del canale in visione',
          ),
        ),
        line,
        ?commands[AppAction.favorite],
        ?commands[AppAction.record],
      ],
      ?commands[AppAction.guide],
      line,
      ?commands[AppAction.tracks],
      ?group(tr('Picture', 'Immagine')),
      ?group(tr('Sleep timer', 'Timer di spegnimento')),
      ?commands[AppAction.screenshot],
      line,
      ?commands[AppAction.fullscreen],
      MenuGroup(tr('Window and tiles', 'Finestra e riquadri'), [
        ?commands[AppAction.miniPlayer],
        ?commands[AppAction.pip],
        ?commands[AppAction.detach],
        ?commands[AppAction.alwaysOnTop],
      ]),
      line,
      ?commands[AppAction.stats],
      MenuCommand(tr('Show link…', 'Mostra link…'), _showLink),
      MenuCommand(tr('Settings…', 'Impostazioni…'), _openSettings),
    ]);
  }

  /// In a narrow window the column does not fit: the drawer opens. In full
  /// screen, and in place of the columns, the list comes from the edge.
  void _toggleGroups() {
    if (_fullscreen) return _edge.currentState?.toggle();
    final scaffold = _scaffold.currentState;
    if (_wide(context) || scaffold == null || !scaffold.hasDrawer) {
      widget.settings.showGroups = !widget.settings.showGroups;
    } else if (scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    } else {
      scaffold.openDrawer();
    }
  }

  void _toggleChannels() => _fullscreen
      ? _edge.currentState?.toggle()
      : widget.settings.showChannels = !widget.settings.showChannels;

  Widget _channelPanel({
    required VoidCallback? open,
    required VoidCallback? hide,
  }) => _ChannelPanel(
    library: lib,
    onLcn: _openManage,
    playback: player,
    settings: widget.settings,
    parental: parental,
    reminders: widget.reminders,
    recorder: widget.recorder,
    tools: widget.tools,
    onRecordings: widget.recorder == null ? null : _openRecordings,
    onMedia: _openMedia,
    onGuide: _openGuide,
    onMultiview: widget.multiview == null ? null : _openMultiview,
    onPip: widget.pip == null ? null : _addPip,
    searchFocus: _searchFocus,
    onSettings: _openSettings,
    onVpn: _openVpn,
    onPlaylists: _openPlaylists,
    onOpenGroups: open,
    onHide: hide,
    menu: _listMenu,
  );

  /// Right click in the list, outside the channels.
  ContextItems _listMenu(Offset at) {
    MenuGroup? group(String label) {
      for (final g in _menus()) {
        for (final e in g.entries) {
          if (e is MenuGroup && e.label == label) return e;
        }
      }
      return null;
    }

    return contextEntries(context, at, [
      ?group(tr('Sort', 'Ordina')),
      ?group(tr('Filter', 'Filtra')),
      const MenuLine(),
      MenuCommand(
        tr('Update the playlists', 'Aggiorna le playlist'),
        lib.loading ? null : lib.refreshNow,
      ),
      MenuCommand(tr('Add playlist…', 'Aggiungi playlist…'), _addPlaylist),
      MenuCommand(tr('Playlist manager…', 'Gestore playlist…'), _openPlaylists),
    ]);
  }

  /// [aside]: space taken by the settings in place of the columns.
  Widget _mainLayout(Widget pane, double? aside) {
    final window = MediaQuery.sizeOf(context);
    final width = window.width, bars = MediaQuery.paddingOf(context);
    // Phone: video above (16:9) and channels below. Medium window: channels and
    // video side by side, the groups in the drawer. Wide: three columns.
    // Columns can be hidden: a thin strip remains to get them back.
    final phone = width < 700, wide = _wide(context);
    final picture = (width - bars.horizontal) * 9 / 16;
    final settings = widget.settings;
    final groups = wide && settings.showGroups;
    final channels = _channelPanel(
      open: groups ? null : _toggleGroups,
      hide: phone ? null : _toggleChannels,
    );
    if (phone) {
      return Column(
        children: [
          // Always the same shape: the video is not recreated.
          SizedBox(
            height: switch (player.official) {
              final v? =>
                officialStripHeight + max(v.service.smallest.$2, picture),
              _ => min(picture, window.height - bars.vertical - 1),
            },
            child: pane,
          ),
          const Divider(height: 1),
          Expanded(
            // On the video, small here, the technical info would not be
            // readable.
            child: ValueListenableBuilder(
              valueListenable: player.showStats,
              builder: (context, _, list) => Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeFocus(
                    excluding: _statsOpen,
                    child: Offstage(offstage: _statsOpen, child: list),
                  ),
                  if (_statsOpen)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: StreamInfoPanel(
                        playback: player,
                        vpn: widget.tools?.vpn,
                        onLink: _showLink,
                      ),
                    ),
                ],
              ),
              child: channels,
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        if (aside != null)
          SizedBox(width: aside - bars.left)
        else if (groups) ...[
          SizedBox(
            width: 230,
            child: _GroupPanel(
              library: lib,
              vpn: widget.tools?.vpn,
              parental: parental,
              onHide: _toggleGroups,
              onPlaylists: _openPlaylists,
              onExport: _export,
              // Once a group is chosen, its channels are what one wants to see.
              onPicked: () => settings.showChannels = true,
            ),
          ),
          const VerticalDivider(width: 1),
        ],
        if (aside != null)
          const SizedBox.shrink()
        else if (settings.showChannels)
          SizedBox(width: 340, child: channels)
        else
          SizedBox(
            width: 48,
            child: Column(
              children: [
                const SizedBox(height: 8),
                IconButton(
                  key: const Key('show-channels'),
                  tooltip: tr('Show the channels (C)', 'Mostra i canali (C)'),
                  onPressed: _toggleChannels,
                  icon: const Icon(Icons.format_list_bulleted),
                ),
                if (!groups)
                  IconButton(
                    key: const Key('show-groups'),
                    tooltip: tr('Show the groups (B)', 'Mostra i gruppi (B)'),
                    onPressed: _toggleGroups,
                    icon: const Icon(Icons.folder_outlined),
                  ),
              ],
            ),
          ),
        const VerticalDivider(width: 1),
        // With the key the video stays the same when the columns change.
        Expanded(key: const ValueKey('player'), child: pane),
      ],
    );
  }
}

/// Discreet notice of an upcoming reminder: no popup on the video, read by
/// screen readers.
class _ReminderBanner extends StatelessWidget {
  const _ReminderBanner({
    required this.reminder,
    required this.reminders,
    required this.onWatch,
    required this.canRecord,
    required this.onRecord,
  });

  final Reminder reminder;
  final Reminders reminders;
  final void Function(Reminder) onWatch;
  final bool Function(Reminder) canRecord;
  final void Function(Reminder) onRecord;

  static String _hm(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) {
      final r = reminder;
      return Semantics(
        liveRegion: true,
        container: true,
        child: Material(
          key: const Key('reminder-banner'),
          color: Colors.black87,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.notifications_active,
                          color: Colors.amberAccent,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            tr(
                              'At ${_hm(r.start)} on ${r.channelName}: ${r.title}',
                              'Alle ${_hm(r.start)} su ${r.channelName}: '
                                  '${r.title}',
                            ),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => reminders.dismiss(r),
                          child: Text(tr('Ignore', 'Ignora')),
                        ),
                        if (canRecord(r))
                          TextButton(
                            key: const Key('reminder-record'),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => onRecord(r),
                            child: Text(tr('Record', 'Registra')),
                          ),
                        FilledButton(
                          key: const Key('reminder-watch'),
                          onPressed: () => onWatch(r),
                          child: Text(tr('Watch', 'Guarda')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Timings for typing the channel number.
abstract final class HomePageNumbers {
  /// Pause after the last digit before changing channel.
  static const delay = Duration(milliseconds: 1500);
}

/// Channel number being typed, at the top of the video.
class _NumberEntry extends StatelessWidget {
  const _NumberEntry({required this.typed, this.message});

  final String typed;
  final String? message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(8),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              typed,
              key: const Key('channel-number'),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: Colors.white,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              message ??
                  tr(
                    'Channel number… (Enter to go right away)',
                    'Canale numero… (Invio per andare subito)',
                  ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// List of the shortcuts (`?` key).
Future<void> showShortcutsHelp(
  BuildContext context, [
  AppSettings? settings,
]) => showDialog<void>(
  context: context,
  builder: (context) {
    String keys(AppAction a) => [
      for (final k in settings?.keysOf(a) ?? defaultKeyBindings[a]!) keyName(k),
    ].join(' / ');
    final rows = [
      (
        '0 … 9',
        tr(
          'Go to the channel with that number (Enter not to wait)',
          'Vai al canale con quel numero (Invio per non aspettare)',
        ),
      ),
      for (final a in AppAction.values)
        if (keys(a).isNotEmpty) (keys(a), a.label),
      (tr('Double click', 'Doppio clic'), tr('Full screen', 'Schermo intero')),
      (
        tr('Esc / Back', 'Esc / Indietro'),
        tr('Leave full screen', 'Esci dallo schermo intero'),
      ),
      (
        tr('Wheel, middle button', 'Rotella, tasto centrale'),
        tr(
          'Volume (or channels, by choice) and mute',
          'Volume (o canali, a scelta) e muto',
        ),
      ),
      (
        'Ctrl+D',
        tr(
          'Current channel in/out of the favourites',
          'Canale in visione nei/fuori dai preferiti',
        ),
      ),
      ('Ctrl+1 … Ctrl+9', tr('Favourites list 1…9', 'Lista di preferiti 1…9')),
      ('Ctrl+0', tr('All channels', 'Tutti i canali')),
      ('?', tr('This list', 'Questo elenco')),
      ('Editor: Ctrl+Z / Ctrl+Y', tr('Undo / redo', 'Annulla / ripeti')),
      ('Editor: Ctrl+F', tr('Search', 'Cerca')),
      (
        tr('Editor: Del', 'Editor: Canc'),
        tr('Delete the chosen channels', 'Elimina i canali scelti'),
      ),
    ];
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(
        tr(
          'Keyboard and remote control shortcuts',
          'Scorciatoie da tastiera e telecomando',
        ),
      ),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (keys, what) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Wrap(
                  spacing: 16,
                  children: [
                    SizedBox(
                      width: 190,
                      child: Text(keys, style: t.labelLarge),
                    ),
                    Text(what),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(
              tr(
                'One-letter and one-digit shortcuts do not trigger while you type '
                    'in a text field.',
                'Le scorciatoie di una lettera o di una cifra non scattano '
                    'mentre scrivi in un campo di testo.',
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close', 'Chiudi')),
        ),
      ],
    );
  },
);

/// Shortcut that does not trigger while the focus is in a text field: so "g"
/// and "f" can be typed in the search.
class UnlessTyping extends ShortcutActivator {
  const UnlessTyping(this.inner);

  final ShortcutActivator inner;

  static bool get typing {
    final c = FocusManager.instance.primaryFocus?.context;
    return c != null &&
        (c.widget is EditableText ||
            c.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  @override
  Iterable<LogicalKeyboardKey>? get triggers => inner.triggers;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      !typing && inner.accepts(event, state);

  @override
  String debugDescribeKeys() => inner.debugDescribeKeys();

  // Two equal activators are the same shortcut (keys of the map).
  @override
  bool operator ==(Object other) =>
      other is UnlessTyping && other.inner == inner;

  @override
  int get hashCode => Object.hash(UnlessTyping, inner);
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.library,
    this.vpn,
    this.onVpn,
    this.onRemote,
  });

  final LibraryController library;

  /// From here it can be turned on even before downloading the first playlist.
  final VpnController? vpn;
  final VoidCallback? onVpn;

  /// On TVs, typing a link with the remote control is awkward.
  final VoidCallback? onRemote;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.live_tv_outlined, size: 72),
          const SizedBox(height: 16),
          // Saved playlists still being read: "no playlists" would be false.
          Text(
            library.starting
                ? tr('Opening your playlists…', 'Apro le tue playlist…')
                : tr('No playlists', 'Nessuna playlist'),
            style: t.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'M3U link or file, Xtream Codes, FTP, WebDAV or Palinsestra server.',
              'Link o file M3U, Xtream Codes, FTP, WebDAV o server Palinsestra.',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            autofocus: TvScope.of(context),
            onPressed: () => showAddSourceDialog(context, library),
            icon: const Icon(Icons.add),
            label: Text(tr('Add playlist', 'Aggiungi playlist')),
          ),
          if (onRemote case final open?) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('empty-remote'),
              onPressed: open,
              icon: const Icon(Icons.phonelink_outlined),
              label: Text(tr('Use another device', 'Usa un altro dispositivo')),
            ),
          ],
          if (vpn case final v?) ...[
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: v,
              builder: (context, _) => TextButton.icon(
                key: const Key('empty-vpn'),
                onPressed: onVpn,
                icon: Icon(vpnIcon(v.state)),
                label: Text(
                  v.profiles.isEmpty
                      ? tr('Use a VPN…', 'Usa una VPN…')
                      : 'VPN: ${vpnStatusText(v)}',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupPanel extends StatelessWidget {
  const _GroupPanel({
    required this.library,
    required this.parental,
    this.vpn,
    this.onPicked,
    this.onHide,
    this.onPin,
    this.onPlaylists,
    this.onExport,
  });

  /// Pins the panel that appeared from the edge.
  final VoidCallback? onPin;
  final VoidCallback? onPlaylists;
  final void Function(PlaylistSource source)? onExport;

  final VpnController? vpn;
  final ParentalControl parental;

  final LibraryController library;

  /// After choosing a group or a list (closes the drawer).
  final VoidCallback? onPicked;

  /// Hides the column (`null` in the drawer).
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context) {
    void menu(BuildContext context, GroupNode g, Offset at) => unawaited(
      _showGroupMenu(
        context,
        at,
        group: g,
        library: library,
        parental: parental,
        vpn: vpn,
        onPlaylists: onPlaylists,
        onExport: onExport,
      ),
    );
    Widget tile(GroupNode g, int depth) {
      final subs = library.subgroups(g);
      final closed = library.isClosed(g);
      // Right click or long press: move up/down or back to playlist order (from
      // the remote control too, without dragging).
      final item = Builder(
        builder: (context) => GestureDetector(
          excludeFromSemantics: true,
          onSecondaryTapUp: (d) => menu(context, g, d.globalPosition),
          child: ListTile(
            key: ValueKey('group-${g.pathKey}'),
            dense: true,
            contentPadding: EdgeInsets.only(
              left: subs.isEmpty ? 16.0 + depth * 14 : 4.0 + depth * 14,
              right: 8,
            ),
            horizontalTitleGap: 0,
            minLeadingWidth: 0,
            selected: library.isShownAsSelected(g),
            // Playlist or group with other groups inside: it can be collapsed.
            leading: subs.isEmpty
                ? null
                : IconButton(
                    key: ValueKey('fold-${g.pathKey}'),
                    tooltip: closed
                        ? tr('Open ${g.name}', 'Apri ${g.name}')
                        : tr('Close ${g.name}', 'Chiudi ${g.name}'),
                    onPressed: () => library.toggleGroup(g),
                    icon: Icon(
                      closed ? Icons.chevron_right : Icons.expand_more,
                      size: 20,
                    ),
                  ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    g.name,
                    overflow: TextOverflow.ellipsis,
                    style: g.unit == null
                        ? null
                        : const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                VpnBadge.group(g, vpn),
              ],
            ),
            trailing: Text('${g.allChannels.length}'),
            onTap: () {
              library.selectGroup(g.path);
              onPicked?.call();
            },
            onLongPress: () {
              final box = context.findRenderObject()! as RenderBox;
              menu(context, g, box.localToGlobal(box.size.center(Offset.zero)));
            },
          ),
        ),
      );
      if (closed || (subs.isEmpty && g.unit == null)) return item;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          item,
          // The key and the symbol tell it apart from a group called "All".
          if (g.unit != null)
            ListTile(
              key: ValueKey('everything-${g.pathKey}'),
              dense: true,
              contentPadding: EdgeInsets.only(
                left: 16.0 + (depth + 1) * 14,
                right: 8,
              ),
              horizontalTitleGap: 8,
              minLeadingWidth: 0,
              leading: const Icon(Icons.format_list_numbered, size: 20),
              title: Text(tr('All', 'Tutti')),
              trailing: Text('${library.everythingOf(g).length}'),
              selected: library.isEverythingOf(g),
              onTap: () {
                library.selectEverything(g);
                onPicked?.call();
              },
            ),
          for (final s in subs) tile(s, depth + 1),
        ],
      );
    }

    final favoriteSelected = library.favoriteListId;
    final foldable = library.foldableGroups.toList();
    final allClosed = foldable.every(library.isClosed);
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.apps),
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          horizontalTitleGap: 12,
          title: Text(tr('All channels', 'Tutti i canali')),
          trailing: switch ((onPin, onHide)) {
            (final pin?, _) => IconButton(
              key: const Key('pin-lists'),
              tooltip: tr(
                'Keep groups and channels always visible',
                'Tieni sempre visibili gruppi e canali',
              ),
              onPressed: pin,
              icon: const Icon(Icons.push_pin_outlined),
            ),
            (_, final hide?) => IconButton(
              key: const Key('hide-groups'),
              tooltip: tr('Hide the groups (B)', 'Nascondi i gruppi (B)'),
              onPressed: hide,
              icon: const Icon(Icons.keyboard_double_arrow_left),
            ),
            _ => null,
          },
          selected: favoriteSelected == null && library.groupPath.isEmpty,
          onTap: () {
            library.selectGroup(const []);
            onPicked?.call();
          },
        ),
        const Divider(height: 1),
        ListTile(
          dense: true,
          title: Text(
            tr('Favourites', 'Preferiti'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          trailing: IconButton(
            tooltip: tr('New favourites list', 'Nuova lista di preferiti'),
            icon: const Icon(Icons.add, size: 20),
            onPressed: () async {
              final name = await askName(
                context,
                title: tr('New list', 'Nuova lista'),
              );
              if (name != null) {
                library.selectFavorites(await library.createFavoriteList(name));
              }
            },
          ),
        ),
        for (final l in library.favoriteLists)
          ContextArea(
            longPress: true,
            items: () => [
              for (final (action, label) in _FavoriteListMenu.actions)
                contextItem(
                  label,
                  () => unawaited(
                    _FavoriteListMenu.run(context, library, l, action),
                  ),
                ),
            ],
            child: ListTile(
              key: ValueKey('fav-${l.id}'),
              dense: true,
              leading: const Icon(Icons.star, size: 20),
              title: Text(l.name, overflow: TextOverflow.ellipsis),
              selected: favoriteSelected == l.id,
              onTap: () {
                library.selectFavorites(l.id);
                onPicked?.call();
              },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${library.favoritesOf(l.id).length}'),
                  _FavoriteListMenu(library: library, list: l),
                ],
              ),
            ),
          ),
        const Divider(height: 1),
        if (foldable.isNotEmpty)
          ListTile(
            dense: true,
            title: Text(
              library.topGroups.any((g) => g.unit != null)
                  ? tr('Playlists and groups', 'Playlist e gruppi')
                  : tr('Groups', 'Gruppi'),
              style: Theme.of(context).textTheme.labelLarge,
            ),
            trailing: IconButton(
              key: const Key('fold-all'),
              tooltip: allClosed
                  ? tr('Open all', 'Apri tutto')
                  : tr('Close all', 'Chiudi tutto'),
              onPressed: () => library.setAllClosed(!allClosed),
              icon: Icon(
                allClosed ? Icons.unfold_more : Icons.unfold_less,
                size: 20,
              ),
            ),
          ),
        for (final g in library.topGroups) tile(g, 0),
      ],
    );
  }
}

/// Menu of a group: order and VPN.
Future<void> _showGroupMenu(
  BuildContext context,
  Offset at, {
  required GroupNode group,
  required LibraryController library,
  required ParentalControl parental,
  required VpnController? vpn,
  VoidCallback? onPlaylists,
  void Function(PlaylistSource source)? onExport,
}) async {
  final g = group;
  final folds = library.subgroups(g).isNotEmpty;
  final parent = library.library?.group(g.path.sublist(0, g.path.length - 1));
  if (parent == null) return;
  final siblings = library.subgroups(parent);
  final i = siblings.indexWhere((x) => x.key == g.key);
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final action = await showMenu<VoidCallback>(
    context: context,
    position: RelativeRect.fromRect(
      at & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: [
      if (folds) ...[
        PopupMenuItem(
          key: const Key('group-fold'),
          value: () => library.toggleGroup(g),
          child: Text(
            library.isClosed(g) ? tr('Open', 'Apri') : tr('Close', 'Chiudi'),
          ),
        ),
        PopupMenuItem(
          value: () => library.setAllClosed(true),
          child: Text(tr('Close all', 'Chiudi tutto')),
        ),
        PopupMenuItem(
          value: () => library.setAllClosed(false),
          child: Text(tr('Open all', 'Apri tutto')),
        ),
        const PopupMenuDivider(),
      ],
      PopupMenuItem(
        key: const Key('group-up'),
        enabled: i > 0,
        value: () => library.moveGroup(g, -1),
        child: Text(tr('Move up', 'Sposta su')),
      ),
      PopupMenuItem(
        key: const Key('group-down'),
        enabled: i >= 0 && i < siblings.length - 1,
        value: () => library.moveGroup(g, 1),
        child: Text(tr('Move down', 'Sposta giù')),
      ),
      PopupMenuItem(
        key: const Key('group-reset'),
        enabled: library.hasGroupOrder(parent),
        value: () => library.resetGroupOrder(parent),
        child: Text(tr('Playlist order', 'Ordine della playlist')),
      ),
      ?_vpnMenuItem(
        context,
        vpn,
        parental,
        label: g.name,
        route: RouteTarget.routeOf(g),
        library: library,
        among: g.allChannels.toList(),
      ),
      if (g.unit == null)
        if (g.allChannels.firstOrNull case final first?)
          if (serverVpnOf(first) case final server?)
            PopupMenuItem(
              key: const Key('group-server-vpn'),
              value: () => _guarded(
                context,
                parental,
                _vpnLocked,
                () => showServerVpnChoice(
                  context,
                  server,
                  label: g.name,
                  group: true,
                  among: g.allChannels.toList(),
                ),
              ),
              child: Text(tr('Server VPN…', 'VPN del server…')),
            ),
      if (g.unit != null) ...[
        const PopupMenuDivider(),
        if (library.sources.where((s) => s.id == g.unit).firstOrNull
            case final s? when onExport != null)
          PopupMenuItem(
            key: const Key('group-export'),
            value: () => onExport(s),
            child: Text(tr('Export to file…', 'Esporta su file…')),
          ),
        PopupMenuItem(
          enabled: !library.loading,
          value: library.refreshNow,
          child: Text(tr('Update the playlists', 'Aggiorna le playlist')),
        ),
        if (onPlaylists != null)
          PopupMenuItem(
            value: onPlaylists,
            child: Text(tr('Playlist manager…', 'Gestore playlist…')),
          ),
      ],
    ],
  );
  action?.call();
}

/// Above "All", until an LCN is chosen for the playlist.
class _LcnHint extends StatelessWidget {
  const _LcnHint({required this.order, required this.onOpen});

  final AllOrder order;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            order == AllOrder.number
                ? tr(
                    'In order by the playlist numbers',
                    'In ordine coi numeri della playlist',
                  )
                : tr('In the playlist order', 'Nell\'ordine della playlist'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        TextButton(
          key: const Key('choose-lcn'),
          onPressed: onOpen,
          child: Text(tr('TV order (LCN)…', 'Ordine della TV (LCN)…')),
        ),
      ],
    ),
  );
}

class _ChannelPanel extends StatelessWidget {
  const _ChannelPanel({
    required this.library,
    required this.playback,
    required this.settings,
    required this.parental,
    required this.reminders,
    required this.onGuide,
    required this.searchFocus,
    required this.onSettings,
    required this.onVpn,
    required this.onPlaylists,
    this.recorder,
    this.tools,
    this.onRecordings,
    this.onMedia,
    this.onOpenGroups,
    this.onHide,
    this.onMultiview,
    this.onPip,
    this.onLcn,
    required this.menu,
  });

  /// Chooses the country and region of the TV numbers (if the app offers it).
  final VoidCallback? onLcn;

  /// Right click outside the channels.
  final ContextItems Function(Offset at) menu;

  /// Opens a channel in a tile (if the app offers it).
  final ValueChanged<ChannelNode>? onPip;

  final LocalRecorder? recorder;
  final AppTools? tools;
  final FocusNode searchFocus;
  final VoidCallback onSettings;
  final VoidCallback onVpn;
  final VoidCallback onPlaylists;
  final VoidCallback? onRecordings;
  final VoidCallback? onMedia;

  /// Opens multiview (if the app offers it).
  final VoidCallback? onMultiview;

  /// Shows the groups: the drawer in narrow windows, the column in wide ones if
  /// it is hidden.
  final VoidCallback? onOpenGroups;

  /// Hides this column (`null` on phones).
  final VoidCallback? onHide;

  final LibraryController library;
  final PlaybackController playback;
  final AppSettings settings;
  final ParentalControl parental;
  final Reminders reminders;
  final VoidCallback onGuide;

  bool _locked(ChannelNode c) {
    final lib = library.library;
    return lib != null && parental.requiresPin(c, lib) ||
        ServerLocks.shared.closes(c.primary.entry);
  }

  @override
  Widget build(BuildContext context) {
    final channels = library.visibleChannels;
    final current = playback.channel?.key;
    final problem = library.credentialProblem;
    final column = Column(
      children: [
        if (tools?.updater case final updater?) UpdateNotice(updater: updater),
        if (tools?.vpn case final vpn?) _VpnNotice(vpn: vpn),
        if (problem != null)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.errorContainer,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                const Icon(Icons.key_off, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    problem,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        // Written out: among so many icons it would not be found.
        if (onOpenGroups case final open? when onHide != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('open-groups'),
                onPressed: open,
                icon: const Icon(Icons.folder_outlined),
                label: Text(tr('Show the groups (B)', 'Mostra i gruppi (B)')),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
          // Narrow panel (or enlarged text): the search goes on its own row and
          // the buttons below, so nobody gets squashed.
          child: LayoutBuilder(
            builder: (context, constraints) {
              final search = _SearchField(
                library: library,
                settings: settings,
                focus: searchFocus,
              );
              final buttons = <Widget>[
                // On phones space is scarce: the icon is enough.
                if (onOpenGroups case final open? when onHide == null)
                  IconButton(
                    key: const Key('open-groups'),
                    tooltip: tr('Show the groups (B)', 'Mostra i gruppi (B)'),
                    onPressed: open,
                    icon: const Icon(Icons.folder_outlined),
                  ),
                if (onHide case final hide?)
                  IconButton(
                    key: const Key('hide-channels'),
                    tooltip: tr(
                      'Hide the channels (C)',
                      'Nascondi i canali (C)',
                    ),
                    onPressed: hide,
                    icon: const Icon(Icons.keyboard_double_arrow_left),
                  ),
                _SortMenu(library: library),
                _FilterMenu(library: library),
                if (library.canReorder)
                  IconButton(
                    tooltip: tr('Edit order', 'Modifica ordine'),
                    isSelected: library.reordering,
                    onPressed: () => library.setReordering(!library.reordering),
                    icon: const Icon(Icons.swap_vert),
                  ),
                IconButton(
                  tooltip: tr('Guide (G)', 'Guida (G)'),
                  onPressed: onGuide,
                  icon: const Icon(Icons.calendar_view_week),
                ),
                if (onMedia case final open?)
                  IconButton(
                    key: const Key('open-media'),
                    tooltip: tr('Films and series (N)', 'Film e serie (N)'),
                    onPressed: open,
                    icon: const Icon(Icons.movie_outlined),
                  ),
                if (onRecordings case final open?)
                  IconButton(
                    key: const Key('open-recordings'),
                    tooltip: tr('Recordings (H)', 'Registrazioni (H)'),
                    onPressed: open,
                    icon: const Icon(Icons.video_library_outlined),
                  ),
                if (onMultiview case final open?)
                  IconButton(
                    key: const Key('open-multiview'),
                    tooltip: 'Multiview (V)',
                    onPressed: open,
                    icon: const Icon(Icons.grid_view),
                  ),
                IconButton(
                  tooltip: tr('Update playlists', 'Aggiorna playlist'),
                  onPressed: library.loading ? null : library.refreshNow,
                  icon: library.loading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
                if (tools?.vpn case final vpn?)
                  _VpnButton(
                    vpn: vpn,
                    playback: playback,
                    library: library,
                    parental: parental,
                    onOpen: onVpn,
                  ),
                IconButton(
                  tooltip: tr('Settings', 'Impostazioni'),
                  onPressed: onSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
                if (tools?.computer ?? false)
                  UpdateButton(updater: tools?.updater, addon: tools?.addon),
                IconButton(
                  tooltip: tr('Information', 'Informazioni'),
                  onPressed: () => showPalinsestraAbout(context),
                  icon: const Icon(Icons.info_outline),
                ),
                if (library.profiles.isNotEmpty) ProfileMenu(library: library),
                if (settings.users.length > 1) UserMenu(settings: settings),
                IconButton(
                  tooltip: 'Playlist',
                  onPressed: onPlaylists,
                  icon: Badge(
                    isLabelVisible: library.errors.isNotEmpty,
                    child: const Icon(Icons.playlist_play),
                  ),
                ),
              ];
              if (constraints.maxWidth >= 560 &&
                  constraints.maxWidth >= buttons.length * 48 + 140) {
                return Row(
                  children: [
                    Expanded(child: search),
                    ...buttons,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  search,
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: buttons,
                  ),
                ],
              );
            },
          ),
        ),
        if (library.reordering) _ReorderBar(library: library),
        if (onLcn case final open?
            when channels.isNotEmpty &&
                library.query.isEmpty &&
                library.everythingOrder != null &&
                library.everythingOrder != AllOrder.lcn)
          _LcnHint(order: library.everythingOrder!, onOpen: open),
        Expanded(
          child: channels.isEmpty && library.failures.isNotEmpty
              ? _FailedLists(library: library, onPlaylists: onPlaylists)
              : channels.isEmpty
              ? Center(
                  child: Text(
                    library.loading
                        ? tr('Loading…', 'Caricamento…')
                        : library.favoriteListId != null
                        ? tr(
                            'No channels in this list.\nUse the star or Ctrl+D to add some.',
                            'Nessun canale in questa lista.\n'
                                'Usa la stella o Ctrl+D per aggiungerne.',
                          )
                        : tr('No channels', 'Nessun canale'),
                    textAlign: TextAlign.center,
                  ),
                )
              : library.reordering
              ? ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: channels.length,
                  itemExtent: TouchScope.of(context) ? 72 : 60,
                  onReorderItem: library.reorder,
                  itemBuilder: (context, i) => ListTile(
                    key: ObjectKey(channels[i]),
                    leading: ChannelLogo(
                      urls: logosOf(channels[i].primary),
                      name: channels[i].name,
                    ),
                    title: Text(
                      channels[i].name,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // Arrows besides dragging: needed by keyboard, remote
                    // control and those who cannot drag (WCAG 2.5.7).
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr(
                            'Move ${channels[i].name} up',
                            'Sposta su ${channels[i].name}',
                          ),
                          icon: const Icon(Icons.arrow_upward),
                          onPressed: i == 0
                              ? null
                              : () => library.reorder(i, i - 1),
                        ),
                        IconButton(
                          tooltip: tr(
                            'Move ${channels[i].name} down',
                            'Sposta giù ${channels[i].name}',
                          ),
                          icon: const Icon(Icons.arrow_downward),
                          onPressed: i == channels.length - 1
                              ? null
                              : () => library.reorder(i, i + 1),
                        ),
                        ReorderableDragStartListener(
                          index: i,
                          child: SizedBox.square(
                            // For a finger the icon alone is too small.
                            dimension: TouchScope.of(context) ? 56 : 24,
                            child: Icon(
                              Icons.drag_handle,
                              semanticLabel: tr(
                                'Drag to reorder',
                                'Trascina per riordinare',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : _ChannelList(
                  library: library,
                  channels: channels,
                  playback: playback,
                  onLink: (c, v) => _guarded(
                    context,
                    parental,
                    _playlistsLocked,
                    () => showChannelLink(context, c, variant: v),
                  ),
                  tile: (channel, open, onVariants) => _ChannelTile(
                    channel: channel,
                    library: library,
                    recorder: recorder,
                    vpn: tools?.vpn,
                    parental: parental,
                    locked: _locked(channel),
                    selected: channel.key == current,
                    onTap: () => playback.play(channel),
                    onPip: onPip == null ? null : () => onPip!(channel),
                    onPlayVariant: (v) => playback.play(channel, variant: v),
                    variantsOpen: open,
                    onVariants: onVariants,
                  ),
                ),
        ),
      ],
    );
    return ContextArea(itemsAt: menu, child: column);
  }
}

/// In place of the empty list: why the playlists did not arrive, and what can
/// be done.
class _FailedLists extends StatelessWidget {
  const _FailedLists({required this.library, required this.onPlaylists});

  final LibraryController library;
  final VoidCallback onPlaylists;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tr('No channels', 'Nessun canale'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final (source, why) in library.failures) ...[
            const SizedBox(height: 12),
            Text(
              tr(
                '“${source.name}” could not be loaded.\n$why',
                '"${source.name}" non si è caricata.\n$why',
              ),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            key: const Key('failed-retry'),
            onPressed: library.refreshNow,
            icon: const Icon(Icons.refresh),
            label: Text(tr('Try again', 'Riprova')),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            key: const Key('failed-playlists'),
            onPressed: onPlaylists,
            icon: const Icon(Icons.playlist_play),
            label: Text(tr('Playlist manager', 'Gestore playlist')),
          ),
        ],
      ),
    ),
  );
}

/// Channel list: those with several variants expand in place, and each variant
/// can be watched with one click.
class _ChannelList extends StatefulWidget {
  const _ChannelList({
    required this.library,
    required this.channels,
    required this.playback,
    required this.tile,
    required this.onLink,
  });

  final LibraryController library;
  final List<ChannelNode> channels;
  final PlaybackController playback;
  final Widget Function(ChannelNode c, bool open, VoidCallback onVariants) tile;

  /// Shows the link of a variant.
  final void Function(ChannelNode c, ChannelVariant v) onLink;

  @override
  State<_ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<_ChannelList> with TouchRows {
  final _open = <ChannelKey>{};

  @override
  final rows = ScrollController();
  @override
  double get mouseRow => 60;
  @override
  double get touchRow => 72;

  @override
  void dispose() {
    rows.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = <(ChannelNode, int?)>[
      for (final c in widget.channels) ...[
        (c, null),
        if (!c.isFlat && _open.contains(c.key))
          for (var i = 0; i < c.variants.length; i++) (c, i),
      ],
    ];
    return ListView.builder(
      controller: rows,
      itemCount: items.length,
      itemExtent: row,
      itemBuilder: (context, i) => switch (items[i]) {
        (final c, final n?) => _variantTile(context, c, n),
        (final c, _) => widget.tile(
          c,
          _open.contains(c.key),
          () => setState(
            () =>
                _open.contains(c.key) ? _open.remove(c.key) : _open.add(c.key),
          ),
        ),
      },
    );
  }

  Widget _variantTile(BuildContext context, ChannelNode c, int n) {
    final v = c.variants[n], p = widget.playback;
    final watching = p.channel?.key == c.key && p.variant?.key == v.key;
    final tile = ListTile(
      key: ValueKey('variant-${c.key.value}-$n'),
      dense: true,
      contentPadding: const EdgeInsets.only(left: 40, right: 16),
      selected: watching,
      leading: Icon(
        watching ? Icons.play_circle : Icons.subdirectory_arrow_right,
        size: 20,
      ),
      title: Text(
        '${n + 1}. ${v.label}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (watching) tr('Now watching', 'In visione'),
          v.source.name,
          ?v.protection.explanation,
          ?v.service?.label,
          ?SourceBadge.playlistOf(v, widget.library),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => p.play(c, variant: v),
    );
    return ContextArea(
      longPress: true,
      items: () => [
        contextItem(
          tr('Watch this variant', 'Guarda questa variante'),
          () => p.play(c, variant: v),
        ),
        contextItem(
          tr('Show link…', 'Mostra link…'),
          () => widget.onLink(c, v),
        ),
      ],
      child: tile,
    );
  }
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile({
    required this.channel,
    required this.library,
    required this.locked,
    required this.selected,
    required this.onTap,
    required this.onPlayVariant,
    required this.variantsOpen,
    required this.onVariants,
    required this.parental,
    this.recorder,
    this.vpn,
    this.onPip,
  });

  /// Opens the channel in a tile.
  final VoidCallback? onPip;

  final VpnController? vpn;
  final ParentalControl parental;

  final LocalRecorder? recorder;

  final ChannelNode channel;
  final LibraryController library;
  final ValueChanged<ChannelVariant> onPlayVariant;

  /// The variants are expanded under the channel; [onVariants] expands or
  /// collapses them.
  final bool variantsOpen;
  final VoidCallback onVariants;

  /// Asks for the PIN (shown with an icon and in the name read aloud).
  final bool locked;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = library.nowNext(channel.primary)?.now;
    final from = SourceBadge.playlistOf(channel.primary, library);
    final logos = logosOf(channel.primary);
    // Right click or long press: channel menu. No extra nameless accessibility
    // node; the long press goes through the ListTile (and screen readers).
    return GestureDetector(
      excludeFromSemantics: true,
      onSecondaryTapUp: (d) => _menu(context, d.globalPosition),
      child: ListTile(
        onLongPress: () {
          final box = context.findRenderObject()! as RenderBox;
          _menu(context, box.localToGlobal(box.size.center(Offset.zero)));
        },
        selected: selected,
        onTap: onTap,
        leading: ChannelLogo(urls: logos, name: channel.name),
        title: Row(
          children: [
            if (locked)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.lock,
                  size: 16,
                  semanticLabel: tr('Blocked', 'Bloccato'),
                ),
              ),
            if (channel.geoBlocked)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Tooltip(
                  message: tr(
                    'Blocked by country, says the playlist',
                    'Bloccato per Paese, dice la playlist',
                  ),
                  child: const Icon(Icons.public_off, size: 16),
                ),
              ),
            if (library.numberOf(channel) case final n?)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  formatChannelNumber(n),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            Flexible(
              child: Text(channel.name, overflow: TextOverflow.ellipsis),
            ),
            DrmBadge(channel.protection),
            SourceBadge.service(channel.primary),
            VpnBadge.channel(channel, vpn),
          ],
        ),
        subtitle: locked
            ? null
            : now == null && from == null
            ? null
            : Row(
                children: [
                  if (now != null)
                    Flexible(
                      child: Text(now.title, overflow: TextOverflow.ellipsis),
                    ),
                  if (from != null)
                    Transform.translate(
                      // Without a programme it starts where the name does.
                      offset: Offset(now == null ? -6 : 0, 0),
                      child: SourceBadge.playlist(channel.primary, library),
                    ),
                ],
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!channel.isFlat)
              Tooltip(
                message: variantsOpen
                    ? tr('Close the variants', 'Chiudi le varianti')
                    : tr(
                        'Show the ${channel.variants.length} variants',
                        'Mostra le ${channel.variants.length} varianti',
                      ),
                child: TextButton.icon(
                  key: ValueKey('variants-${channel.key.value}'),
                  onPressed: onVariants,
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(48),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: Icon(
                    variantsOpen ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text('${channel.variants.length}'),
                ),
              ),
            _FavoriteButton(library: library, channel: channel),
          ],
        ),
      ),
    );
  }

  void _menu(BuildContext context, Offset at) => unawaited(
    _showChannelMenu(
      context,
      at,
      channel: channel,
      library: library,
      parental: parental,
      recorder: recorder,
      vpn: vpn,
      onWatch: ([v]) => v == null ? onTap() : onPlayVariant(v),
      onPip: onPip,
    ),
  );
}

/// Menu of a channel: watch, record, favourites, number, VPN.
Future<void> _showChannelMenu(
  BuildContext context,
  Offset at, {
  required ChannelNode channel,
  required LibraryController library,
  required ParentalControl parental,
  required LocalRecorder? recorder,
  required VpnController? vpn,
  required void Function([ChannelVariant? variant]) onWatch,
  required VoidCallback? onPip,
}) async {
  final favorite = library.isFavoriteHere(channel.key);
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final action = await showMenu<VoidCallback>(
    context: context,
    position: RelativeRect.fromRect(
      at & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: [
      PopupMenuItem(value: onWatch, child: Text(tr('Watch', 'Guarda'))),
      if (onPip case final open?)
        PopupMenuItem(
          key: const Key('channel-pip'),
          value: open,
          child: Text(
            tr('Watch in a tile (PiP)', 'Guarda in un riquadro (PiP)'),
          ),
        ),
      if (!channel.isFlat)
        for (final (i, v) in channel.variants.indexed)
          PopupMenuItem(
            value: () => onWatch(v),
            child: Text(
              tr(
                'Watch variant ${i + 1}: ${v.label} (${v.source.name})',
                'Guarda la variante ${i + 1}: ${v.label} (${v.source.name})',
              ),
            ),
          ),
      if (recorder case final r? when r.canRecord(channel))
        PopupMenuItem(
          value: () {
            if (context.mounted) toggleRecording(context, r, channel);
          },
          child: Text(
            r.recordingOf(channel) == null
                ? tr('Record…', 'Registra…')
                : tr('Stop the recording', 'Ferma la registrazione'),
          ),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: () => library.toggleFavorite(channel),
        child: Text(
          favorite
              ? tr('Remove from the favourites', 'Togli dai preferiti')
              : tr('Add to the favourites', 'Aggiungi ai preferiti'),
        ),
      ),
      PopupMenuItem(
        key: const Key('menu-number'),
        value: () => showNumberDialog(context, library, channel),
        child: Text(switch (library.numberOf(channel)) {
          final n? => tr(
            'Change number (${formatChannelNumber(n)})…',
            'Cambia numero (${formatChannelNumber(n)})…',
          ),
          _ => tr('Give a number…', 'Assegna un numero…'),
        }),
      ),
      ?_vpnMenuItem(
        context,
        vpn,
        parental,
        label: channel.name,
        route: channel.primary.route,
        library: library,
        among: library.visibleChannels,
      ),
      if (serverVpnOf(channel) case final server?)
        PopupMenuItem(
          key: const Key('menu-server-vpn'),
          value: () => _guarded(
            context,
            parental,
            _vpnLocked,
            () => showServerVpnChoice(
              context,
              server,
              label: channel.name,
              among: library.visibleChannels,
            ),
          ),
          child: Text(switch (ServerVpnMarks.instance.of(server)) {
            final name? => tr('Server VPN: $name…', 'VPN del server: $name…'),
            _ => tr('Server VPN…', 'VPN del server…'),
          }),
        ),
      PopupMenuItem(
        value: () => _showChannelInfo(context, channel, library),
        child: Text(
          tr('Information about the channel', 'Informazioni sul canale'),
        ),
      ),
      PopupMenuItem(
        key: const Key('menu-link'),
        value: () => _guarded(
          context,
          parental,
          _playlistsLocked,
          () => showChannelLink(context, channel),
        ),
        child: Text(tr('Show link…', 'Mostra link…')),
      ),
    ],
  );
  action?.call();
}

String get _vpnLocked =>
    tr('The VPN is protected by the PIN.', 'La VPN è protetta dal PIN.');
String get _playlistsLocked => tr(
  'The playlists are protected by the PIN.',
  'Le playlist sono protette dal PIN.',
);
String get _settingsLocked => tr(
  'The settings are protected by the PIN.',
  'Le impostazioni sono protette dal PIN.',
);

/// With parental control active, settings and playlists ask for the PIN (from
/// there one could remove the blocks or add channels).
Future<void> _guarded(
  BuildContext context,
  ParentalControl parental,
  String reason,
  Future<void> Function() open,
) async {
  if (parental.active && !await askUnlock(context, parental, reason: reason)) {
    return;
  }
  if (context.mounted) await open();
}

/// Menu entry to choose the VPN of a channel or group (`null` if there is
/// none). Protected by the PIN like the VPN window.
PopupMenuItem<VoidCallback>? _vpnMenuItem(
  BuildContext context,
  VpnController? vpn,
  ParentalControl parental, {
  required String label,
  required List<String> route,
  required LibraryController library,
  required List<ChannelNode> among,
}) {
  if (vpn == null || vpn.profiles.isEmpty || route.isEmpty) return null;
  return PopupMenuItem(
    key: const Key('menu-vpn'),
    value: () => _guarded(
      context,
      parental,
      _vpnLocked,
      () => showVpnChoice(
        context,
        vpn,
        label: label,
        route: route,
        sources: library.sources,
        among: among,
      ),
    ),
    child: Text(
      tr(
        'VPN: ${vpn.profileOf(route)?.name ?? 'normal network'}…',
        'VPN: ${vpn.profileOf(route)?.name ?? 'rete normale'}…',
      ),
    ),
  );
}

/// Channel card: name, number, group, guide and sources. Never the stream
/// addresses (they may contain credentials).
Future<void> _showChannelInfo(
  BuildContext context,
  ChannelNode channel,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (context) {
    final e = channel.primary.entry;
    final number = library.numberOf(channel);
    final now = library.nowNext(channel.primary)?.now;
    final rows = [
      if (number != null) (tr('Number', 'Numero'), formatChannelNumber(number)),
      if (e.attribute('group-title') case final g? when g.isNotEmpty)
        (tr('Group', 'Gruppo'), g),
      if (channel.primary.tvgId case final id? when id.isNotEmpty)
        (tr('Guide (tvg-id)', 'Guida (tvg-id)'), id),
      if (now != null) (tr('On air', 'In onda'), now.title),
      (
        channel.isFlat ? tr('Source', 'Sorgente') : tr('Variants', 'Varianti'),
        [
          for (final (i, v) in channel.variants.indexed)
            channel.isFlat
                ? v.source.name
                : '${i + 1}. ${v.label} (${v.source.name})',
        ].join('\n'),
      ),
    ];
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(channel.name),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 130,
                      child: Text(label, style: t.labelLarge),
                    ),
                    Expanded(child: SelectableText(value)),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close', 'Chiudi')),
        ),
      ],
    );
  },
);

/// The channel's star: with a single list (or none) it adds/removes at once;
/// with several lists it opens a menu with a checkbox per list.
class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.library, required this.channel});

  final LibraryController library;
  final ChannelNode channel;

  @override
  Widget build(BuildContext context) {
    final inLists = library.listsContaining(channel.key);
    final icon = Icon(
      inLists.isEmpty ? Icons.star_border : Icons.star,
      color: inLists.isEmpty ? null : Theme.of(context).colorScheme.primary,
    );
    final lists = library.favoriteLists;
    if (lists.length <= 1) {
      return IconButton(
        tooltip: inLists.isEmpty
            ? tr('Add to the favourites', 'Aggiungi ai preferiti')
            : tr('Remove from the favourites', 'Togli dai preferiti'),
        icon: icon,
        onPressed: () => library.toggleFavorite(channel),
      );
    }
    return PopupMenuButton<int>(
      tooltip: tr('Favourites', 'Preferiti'),
      icon: icon,
      onSelected: (id) => inLists.contains(id)
          ? library.removeFavorite(id, channel)
          : library.addFavorite(id, channel),
      itemBuilder: (_) => [
        for (final l in lists)
          CheckedPopupMenuItem(
            value: l.id,
            checked: inLists.contains(l.id),
            child: Text(l.name),
          ),
      ],
    );
  }
}

/// Menu of a favourites list: rename, delete.
class _FavoriteListMenu extends StatelessWidget {
  const _FavoriteListMenu({required this.library, required this.list});

  final LibraryController library;
  final FavoriteList list;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: tr('List options', 'Opzioni della lista'),
    icon: const Icon(Icons.more_vert, size: 18),
    onSelected: (action) => run(context, library, list, action),
    itemBuilder: (_) => [
      for (final (action, label) in actions)
        PopupMenuItem(value: action, child: Text(label)),
    ],
  );

  static List<(String, String)> get actions => [
    ('rename', tr('Rename', 'Rinomina')),
    ('delete', tr('Delete', 'Elimina')),
  ];

  static Future<void> run(
    BuildContext context,
    LibraryController library,
    FavoriteList list,
    String action,
  ) async {
    switch (action) {
      case 'rename':
        final name = await askName(
          context,
          title: tr('Rename list', 'Rinomina lista'),
          initial: list.name,
        );
        if (name != null) await library.renameFavoriteList(list.id, name);
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              tr('Delete “${list.name}”?', 'Eliminare "${list.name}"?'),
            ),
            content: Text(
              tr(
                'Only the list is deleted: the channels stay in the playlists.',
                'Si elimina solo la lista: i canali restano nelle playlist.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel', 'Annulla')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Delete', 'Elimina')),
              ),
            ],
          ),
        );
        if (ok ?? false) await library.deleteFavoriteList(list.id);
    }
  }
}

/// Search field with recent searches (those that then led to watching a
/// channel), recalled from the button with the clock.
class _SearchField extends StatefulWidget {
  const _SearchField({
    required this.library,
    required this.settings,
    required this.focus,
  });

  final FocusNode focus;

  final LibraryController library;
  final AppSettings settings;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final _text = TextEditingController(text: widget.library.query);
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _use(String q) {
    _text.text = q;
    _text.selection = TextSelection.collapsed(offset: q.length);
    _search(q);
  }

  void _search(String q) {
    _wait?.cancel();
    widget.library.search(q);
  }

  /// In a huge library a search is felt: not one for every letter.
  void _typed(String q) {
    if (q.isEmpty || !widget.library.isHuge) return _search(q);
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 150), () => _search(q));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.settings, _text]),
    builder: (context, _) {
      final recent = widget.settings.recentSearches;
      final Widget? suffix = _text.text.isNotEmpty
          ? IconButton(
              tooltip: tr('Clear the search', 'Svuota la ricerca'),
              onPressed: () => _use(''),
              icon: const Icon(Icons.close),
            )
          : recent.isEmpty
          ? null
          : PopupMenuButton<String?>(
              key: const Key('recent-searches'),
              tooltip: tr('Recent searches', 'Ricerche recenti'),
              icon: const Icon(Icons.history),
              onSelected: (q) =>
                  q == null ? widget.settings.clearRecentSearches() : _use(q),
              itemBuilder: (_) => [
                for (final q in recent) PopupMenuItem(value: q, child: Text(q)),
                const PopupMenuDivider(),
                PopupMenuItem<String?>(
                  value: null,
                  child: Text(
                    tr(
                      'Clear the recent searches',
                      'Cancella le ricerche recenti',
                    ),
                  ),
                ),
              ],
            );
      return TextField(
        focusNode: widget.focus,
        controller: _text,
        decoration: InputDecoration(
          hintText: tr(
            'Search channel, group or number',
            'Cerca canale, gruppo o numero',
          ),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: suffix,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: _typed,
        onSubmitted: _search,
      );
    },
  );
}

/// View filters: source, only with guide, only favourites. With an active
/// filter the icon is filled and the tooltip says so.
class _FilterMenu extends StatelessWidget {
  const _FilterMenu({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final active = library.hasFilters;
    final sources = library.sources;
    return MenuAnchor(
      menuChildren: [
        CheckboxMenuButton(
          key: const Key('filter-guide'),
          value: library.filterGuide,
          onChanged: (v) => library.setFilters(withGuide: v ?? false),
          child: Text(
            tr('Only channels with a guide', 'Solo canali con la guida'),
          ),
        ),
        CheckboxMenuButton(
          key: const Key('filter-favorites'),
          value: library.filterFavorites,
          onChanged: (v) => library.setFilters(favoritesOnly: v ?? false),
          child: Text(tr('Only favourites', 'Solo preferiti')),
        ),
        CheckboxMenuButton(
          key: const Key('filter-working'),
          value: library.filterWorking,
          onChanged: (v) => library.setFilters(working: v ?? false),
          // The state comes from the health check in the playlist manager.
          child: Text(
            tr(
              'Without those broken at the last check',
              "Senza quelli guasti all'ultimo controllo",
            ),
          ),
        ),
        if (sources.length > 1) ...[
          const Divider(),
          RadioMenuButton<String?>(
            value: null,
            groupValue: library.filterSource,
            onChanged: (_) => library.setFilters(clearSource: true),
            child: Text(tr('All playlists', 'Tutte le playlist')),
          ),
          for (final s in sources)
            RadioMenuButton<String?>(
              key: Key('filter-source-${s.id}'),
              value: s.id,
              groupValue: library.filterSource,
              onChanged: (_) => library.setFilters(source: s.id),
              child: Text(tr('Only ${s.name}', 'Solo ${s.name}')),
            ),
        ],
        if (active) ...[
          const Divider(),
          MenuItemButton(
            key: const Key('filter-clear'),
            leadingIcon: const Icon(Icons.filter_alt_off),
            onPressed: library.clearFilters,
            child: Text(tr('Remove the filters', 'Togli i filtri')),
          ),
        ],
      ],
      builder: (context, menu, _) => IconButton(
        key: const Key('channel-filter'),
        tooltip: active
            ? tr('Filters (active)', 'Filtri (attivi)')
            : tr('Filters', 'Filtri'),
        isSelected: active,
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: const Icon(Icons.filter_alt_outlined),
        selectedIcon: const Icon(Icons.filter_alt),
      ),
    );
  }
}

Map<ChannelSort, String> get _sortLabels => {
  ChannelSort.playlist: tr('Playlist order', 'Ordine della playlist'),
  ChannelSort.name: tr('Alphabetical (A-Z)', 'Alfabetico (A-Z)'),
  ChannelSort.number: tr('By channel number', 'Per numero di canale'),
};

/// Sorting menu of the view; playlist order by default.
class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final current = library.channelSort;
    return PopupMenuButton<Object>(
      key: const Key('channel-sort'),
      // The tooltip also says which sorting is active (not just the icon).
      tooltip: tr(
        'Sort: ${_sortLabels[current]}',
        'Ordina: ${_sortLabels[current]}',
      ),
      icon: const Icon(Icons.sort),
      // Target of at least 48×48 in the compact bar too.
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      onSelected: (choice) => switch (choice) {
        final ChannelSort sort => library.setChannelSort(sort),
        'number' => showNumberInOrder(context, library),
        _ => clearNumbers(context, library),
      },
      itemBuilder: (_) => [
        for (final MapEntry(:key, :value) in _sortLabels.entries)
          CheckedPopupMenuItem(
            value: key,
            checked: key == current,
            child: Text(value),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          key: const Key('number-in-order'),
          value: 'number',
          child: Text(
            tr('Number the listed channels…', 'Numera i canali in elenco…'),
          ),
        ),
        if (library.numbers.isNotEmpty)
          PopupMenuItem(
            key: const Key('clear-numbers'),
            value: 'clear',
            child: Text(
              tr('Remove the numbers I gave', 'Togli i numeri dati da me'),
            ),
          ),
      ],
    );
  }
}

/// Bar of the "edit order" mode.
class _ReorderBar extends StatelessWidget {
  const _ReorderBar({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.secondaryContainer,
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
    // Text above and buttons below: in the narrow panel (and with enlarged
    // text) a single row is not enough.
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Drag the channels or use the arrows to reorder them',
            'Trascina i canali o usa le frecce per riordinarli',
          ),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
        ),
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            if (library.canResetOrder)
              TextButton(
                onPressed: library.resetOrder,
                child: Text(tr('Playlist order', 'Ordine della playlist')),
              ),
            TextButton(
              onPressed: () => library.setReordering(false),
              child: Text(tr('Done', 'Fine')),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Asks for a name (new list, rename, profile). `null` if cancelled or empty.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
  String? label,
  Key? fieldKey,
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => _NameDialog(
      title: title,
      initial: initial,
      label: label ?? tr('Name', 'Nome'),
      fieldKey: fieldKey,
    ),
  );
  final v = name?.trim();
  return v == null || v.isEmpty ? null : v;
}

/// The text field lives as long as the dialog, closing animation included
/// (freeing it right after `showDialog` would break it).
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.label,
    this.fieldKey,
  });

  final String title;
  final String initial;
  final String label;
  final Key? fieldKey;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: widget.fieldKey,
      controller: _text,
      autofocus: true,
      decoration: InputDecoration(labelText: widget.label),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('OK'),
      ),
    ],
  );
}

/// Shield of the channel being watched: full only if it goes through a VPN. It
/// opens what one wants to know and do at once. It is not there until a VPN is
/// imported.
class _VpnButton extends StatelessWidget {
  const _VpnButton({
    required this.vpn,
    required this.playback,
    required this.library,
    required this.parental,
    required this.onOpen,
  });

  final VpnController vpn;
  final PlaybackController playback;
  final LibraryController library;
  final ParentalControl parental;
  final VoidCallback onOpen;

  /// Which VPNs are connected, and what for.
  String _text(ChannelNode? channel, VpnProfile? through) {
    if (!vpn.enabled) {
      return tr(
        'The VPNs are off: everything uses the normal network.',
        'Le VPN sono spente: tutto usa la rete normale.',
      );
    }
    final up = [
      for (final p in vpn.profiles)
        if (vpn.stateOf(p.id) == VpnState.up) p,
    ];
    return [
      ?vpn.problem,
      if (channel != null)
        through == null
            ? tr(
                '${channel.name} uses the normal network.',
                '${channel.name} usa la rete normale.',
              )
            : tr(
                '${channel.name} goes through ${through.name}. '
                    '${vpnProfileText(vpn, through)}.',
                '${channel.name} passa da ${through.name}. '
                    '${vpnProfileText(vpn, through)}.',
              ),
      for (final p in up)
        if (p.id != through?.id)
          tr(
            '${p.name} is still connected: if nothing uses it, it disconnects by '
                'itself in half a minute.',
            '${p.name} è ancora collegata: se non serve più, si scollega da '
                'sola in mezzo minuto.',
          ),
      if (up.isEmpty && through == null)
        tr('No VPN is connected.', 'Nessuna VPN è collegata.'),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([vpn, playback]),
    builder: (context, _) {
      if (vpn.profiles.isEmpty && vpn.problem == null) {
        return const SizedBox.shrink();
      }
      final channel = playback.channel;
      final route = (playback.variant ?? channel?.primary)?.route ?? const [];
      final through = !vpn.enabled || route.isEmpty
          ? null
          : vpn.profileOf(route);
      final state = through == null ? VpnState.off : vpn.stateOf(through.id);
      final bad = switch (vpn.state) {
        VpnState.down || VpnState.failed => true,
        _ => false,
      };
      final colors = Theme.of(context).colorScheme;
      final text = _text(channel, through);
      Future<void> guarded(Future<void> Function() act) =>
          _guarded(context, parental, _vpnLocked, act);
      return PopupMenuButton<VoidCallback>(
        key: const Key('open-vpn'),
        tooltip: 'VPN: $text',
        icon: Icon(
          vpnIcon(bad ? vpn.state : state),
          color: bad
              ? colors.error
              : state == VpnState.up
              ? colors.primary
              : null,
        ),
        onSelected: (act) => act(),
        itemBuilder: (_) => [
          PopupMenuItem(
            enabled: false,
            child: Text(text, style: TextStyle(color: colors.onSurface)),
          ),
          if (channel != null && channel.primary.route.isNotEmpty)
            PopupMenuItem(
              key: const Key('vpn-quick-channel'),
              value: () => unawaited(
                guarded(
                  () => showVpnChoice(
                    context,
                    vpn,
                    label: channel.name,
                    route: channel.primary.route,
                    sources: library.sources,
                    among: library.visibleChannels,
                  ),
                ),
              ),
              child: Text(
                tr('VPN for ${channel.name}…', 'VPN per ${channel.name}…'),
              ),
            ),
          for (final p in vpn.profiles)
            if (vpn.stateOf(p.id) case VpnState.up || VpnState.connecting)
              PopupMenuItem(
                key: Key('vpn-quick-off-${p.name}'),
                value: () => vpn.disconnect(p.id),
                child: Text(
                  tr('Disconnect ${p.name} now', 'Scollega subito ${p.name}'),
                ),
              ),
          PopupMenuItem(
            key: const Key('vpn-quick-switch'),
            value: () => unawaited(guarded(() => vpn.setEnabled(!vpn.enabled))),
            child: Text(
              vpn.enabled
                  ? tr('Turn the VPNs off', 'Spegni le VPN')
                  : tr('Turn the VPNs on', 'Accendi le VPN'),
            ),
          ),
          PopupMenuItem(
            key: const Key('vpn-quick-all'),
            value: onOpen,
            child: Text(tr('All the VPNs…', 'Tutte le VPN…')),
          ),
        ],
      );
    },
  );
}

/// Notice above the channels when a VPN in use does not work.
class _VpnNotice extends StatelessWidget {
  const _VpnNotice({required this.vpn});

  final VpnController vpn;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vpn,
    builder: (context, _) {
      if (vpn.problem == null &&
          vpn.state != VpnState.down &&
          vpn.state != VpnState.failed) {
        return const SizedBox.shrink();
      }
      final colors = Theme.of(context).colorScheme;
      return Container(
        width: double.infinity,
        color: colors.errorContainer,
        padding: const EdgeInsets.all(8),
        child: Semantics(
          liveRegion: true,
          child: Text(
            'VPN: ${vpnStatusText(vpn)}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onErrorContainer),
          ),
        ),
      );
    },
  );
}

/// Channel logo (`tvg-logo`) or, if it is missing or does not load, the
/// initials.
class ChannelLogo extends StatelessWidget {
  const ChannelLogo({super.key, required this.urls, required this.name});

  /// The next one is tried when one does not load.
  final List<String> urls;
  final String name;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    final web = urls.where((u) => u.startsWith('http')).toList();
    final fallback = CircleAvatar(child: Text(initials));
    if (web.isEmpty) return fallback;
    final u = web.first;
    // Without our logo cache Flutter would download them, and it knows nothing
    // about the VPN.
    if (LogoCache.instance == null && NetworkOptions.tunnel != null) {
      return fallback;
    }
    return SizedBox.square(
      dimension: 40,
      child: Image(
        // Decoded small: thousands of logos in a list weigh a lot.
        image: ResizeImage(
          switch (LogoCache.instance) {
            final cache? => LogoImage(cache, u),
            _ => NetworkImage(u),
          },
          width: 160,
          height: 160,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => web.length == 1
            ? fallback
            : ChannelLogo(urls: web.sublist(1), name: name),
      ),
    );
  }
}
