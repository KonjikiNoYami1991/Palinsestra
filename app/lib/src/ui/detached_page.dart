// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart' show NowNext;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../detached.dart';
import '../keep_awake.dart';
import '../key_bindings.dart';
import '../playback.dart';
import '../settings.dart';
import '../window.dart';
import 'app_menu.dart';
import 'context_menu.dart';
import 'channel_link_dialog.dart';
import 'focus_ring.dart';
import 'home_page.dart' show UnlessTyping;
import 'on_top_help.dart';
import 'player_pane.dart';
import 'screenshot.dart';
import 'theme.dart';
import 'touch_scope.dart';
import 'title_bar.dart';
import 'tracks_dialog.dart';
import 'zap_delay.dart';

/// A detached window: a channel with its own controls, its own zapping and its
/// own list.
class DetachedApp extends StatelessWidget {
  const DetachedApp({
    super.key,
    required this.link,
    required this.playback,
    required this.video,
    required this.window,
    required this.onClose,
  });

  final DetachedLink link;
  final PlaybackController playback;
  final WidgetBuilder video;
  final WindowControl window;

  /// Closes this window.
  final Future<void> Function() onClose;

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: Locale(language),
    supportedLocales: const [Locale('it'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    title: 'Palinsestra',
    debugShowCheckedModeBanner: false,
    themeMode: NativeWindow.themeFor(link.settings.themeMode),
    theme: palinsestraTheme(Brightness.light),
    darkTheme: palinsestraTheme(Brightness.dark),
    builder: (context, child) => TouchScope(
      mode: link.settings.touchUi,
      child: FocusRing(child: child!),
    ),
    home: DetachedPage(
      link: link,
      playback: playback,
      video: video,
      window: window,
      onClose: onClose,
    ),
  );
}

class DetachedPage extends StatefulWidget {
  const DetachedPage({
    super.key,
    required this.link,
    required this.playback,
    required this.video,
    required this.window,
    required this.onClose,
  });

  final DetachedLink link;
  final PlaybackController playback;
  final WidgetBuilder video;
  final WindowControl window;
  final Future<void> Function() onClose;

  @override
  State<DetachedPage> createState() => _DetachedPageState();
}

class _DetachedPageState extends State<DetachedPage> {
  PlaybackController get player => widget.playback;
  AppSettings get settings => widget.link.settings;

  late final KeepAwake _awake = KeepAwake(widget.window, player);
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Search');
  final _page = FocusNode(debugLabel: 'Page');
  late final _steps = ZapDelay(
    current: () => player.channel,
    open: (c) => unawaited(player.play(c)),
  );
  bool _list = false;
  bool _fullscreen = false;
  bool _onTop = false;
  Timer? _clock;
  NowNext? _now;
  ChannelKey? _asked;

  @override
  void initState() {
    super.initState();
    _awake;
    player
      ..gate = _allowed
      ..addListener(_onPlayer);
    widget.link.addListener(_onBlocked);
    FocusManager.instance.addListener(_keepFocus);
    widget.window.onLeftFullscreen(() {
      if (mounted) _setFullscreen(false);
    });
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => _askNow());
    player.infoBarTimeout = settings.infoBarSeconds == 0
        ? null
        : Duration(seconds: settings.infoBarSeconds);
    unawaited(player.play(widget.link.first));
  }

  @override
  void dispose() {
    _clock?.cancel();
    FocusManager.instance.removeListener(_keepFocus);
    widget.link.removeListener(_onBlocked);
    player.removeListener(_onPlayer);
    if (player.gate == _allowed) player.gate = null;
    _steps.dispose();
    _awake.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _page.dispose();
    super.dispose();
  }

  void _onPlayer() {
    if (player.channel?.key != _asked) {
      _now = null;
      unawaited(_askNow());
    }
    if (mounted) setState(() {});
  }

  /// Out of a text field (a click elsewhere) the focus stays above the page,
  /// where its keys are not heard.
  void _keepFocus() {
    if (_page.enclosingScope?.hasPrimaryFocus ?? false) _page.requestFocus();
  }

  /// Parental control, which lives in the main window.
  Future<bool> _allowed(ChannelNode c) async {
    if (widget.link.allows(c)) return true;
    _sayBlocked(c);
    return false;
  }

  /// The unlock is over, or there is one.
  void _onBlocked() {
    if (player.channel case final c? when !widget.link.allows(c)) {
      unawaited(player.stop());
      _sayBlocked(c);
    }
    if (mounted) setState(() {});
  }

  void _sayBlocked(ChannelNode c) => WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr(
                '“${c.name}” is blocked: to watch it, type the PIN in the main '
                    'window.',
                '"${c.name}" è bloccato: per guardarlo scrivi il PIN nella '
                    'finestra principale.',
              ),
            ),
          ),
        );
    })
    ..ensureVisualUpdate();

  /// Asks the main window what is on air.
  Future<void> _askNow() async {
    final c = player.channel;
    _asked = c?.key;
    if (c == null) return;
    var guide = await widget.link.nowOn(c);
    if (guide == null) {
      // The guide may still be on its way: ask only once more.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || player.channel?.key != c.key) return;
      guide = await widget.link.nowOn(c);
    }
    if (mounted && player.channel?.key == c.key) setState(() => _now = guide);
  }

  void _zap(int delta) => _steps.step(delta, widget.link.allowed);

  void _setFullscreen(bool on) {
    if (on == _fullscreen) return;
    setState(() => _fullscreen = on);
    unawaited(widget.window.setFullscreen(on));
  }

  void _setList(bool on) {
    if (!on) _search.clear();
    setState(() => _list = on);
    if (!on) return _page.requestFocus();
    // The page already has the focus: the field would not take it by itself.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _list) _searchFocus.requestFocus();
    });
  }

  void _escape() => _list ? _setList(false) : _setFullscreen(false);

  Future<void> _giveBack() async {
    if (player.channel case final c?) await widget.link.giveBack(c);
    await widget.onClose();
  }

  void _seek(int seconds) {
    player.seekBy(Duration(seconds: seconds));
    player.showInfo();
  }

  void _toggleOnTop() {
    setState(() => _onTop = !_onTop);
    unawaited(_applyOnTop(_onTop));
  }

  Future<void> _applyOnTop(bool on) async {
    if (await widget.window.setAlwaysOnTop(on) || !on || !mounted) return;
    setState(() => _onTop = false);
    showOnTopHelp(context);
  }

  late final _guide = PlayerGuide(
    nowNext: (c) => c.key == _asked ? _now : null,
    number: (c) => switch (channelNumber(c)) {
      final n? =>
        n == n.roundToDouble() ? '${n.round()}' : '$n'.replaceAll('.', ','),
      _ => null,
    },
  );

  /// Those that keep going while the key is held down; the others would go on
  /// and off.
  static const _repeated = {
    AppAction.channelUp,
    AppAction.channelDown,
    AppAction.variantNext,
    AppAction.variantPrevious,
    AppAction.rewind,
    AppAction.forward,
    AppAction.volumeUp,
    AppAction.volumeDown,
  };

  /// Only the actions that make sense here.
  VoidCallback? _handler(AppAction a) => switch (a) {
    AppAction.channelUp => () => _zap(1),
    AppAction.channelDown => () => _zap(-1),
    AppAction.variantNext => () => unawaited(player.stepVariant(1)),
    AppAction.variantPrevious => () => unawaited(player.stepVariant(-1)),
    AppAction.lastChannel => () {
      if (player.previous case final p?) player.play(p);
    },
    AppAction.playPause => () {
      if (player.channel != null) {
        player.setPaused(!player.paused);
        player.showInfo();
      } else if (player.previous case final p?) {
        player.play(p);
      }
    },
    AppAction.rewind => () => _seek(-10),
    AppAction.forward => () => _seek(10),
    AppAction.live => () {
      player.goLive();
      player.showInfo();
    },
    AppAction.stop => player.stop,
    AppAction.stats => () => player.showStats.value = !player.showStats.value,
    AppAction.alwaysOnTop => _toggleOnTop,
    AppAction.fullscreen => () => _setFullscreen(!_fullscreen),
    AppAction.tracks => () {
      if (player.channel != null) {
        showTracksDialog(context, player, settings: settings);
      }
    },
    AppAction.aspect => player.cycleAspect,
    AppAction.mute => player.toggleMute,
    AppAction.volumeUp => () => player.changeVolume(5),
    AppAction.volumeDown => () => player.changeVolume(-5),
    AppAction.info => player.toggleInfo,
    AppAction.screenshot => () => takeScreenshot(context, player),
    AppAction.detach => _giveBack,
    _ => null,
  };

  static ShortcutActivator _activator(
    LogicalKeyboardKey k, {
    bool repeats = true,
  }) {
    final key = SingleActivator(k, includeRepeats: repeats);
    return isTypingKey(k) ? UnlessTyping(key) : key;
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): _escape,
      for (final a in AppAction.values)
        if (_handler(a) case final run?)
          for (final k in settings.keysOf(a)) ...{
            _activator(k, repeats: _repeated.contains(a)): run,
            // Taken, so that the button with the focus does not get it.
            if (!_repeated.contains(a)) _activator(k): () {},
          },
    },
    child: Focus(
      focusNode: _page,
      autofocus: true,
      child: _chrome(
        Scaffold(
          backgroundColor: Colors.black,
          body: Row(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _player(context),
                    ListenableBuilder(
                      listenable: _steps,
                      builder: (context, _) => switch (_steps.pending) {
                        final c? => _next(c),
                        _ => const SizedBox.shrink(),
                      },
                    ),
                  ],
                ),
              ),
              if (_list) SizedBox(width: 300, child: _channels(context)),
            ],
          ),
        ),
      ),
    ),
  );

  /// Title bar and, on macOS, the menus in the system bar: elsewhere the window
  /// is small and the controls on the video are enough.
  Widget _chrome(Widget page) => TitleBarSync(
    window: widget.window,
    playback: player,
    programme: () => _now?.now?.title,
    videoOnly: true,
    child: !systemMenuBar
        ? page
        : ListenableBuilder(
            listenable: Listenable.merge([
              player,
              player.aspect,
              player.showStats,
              settings,
            ]),
            builder: (context, page) =>
                AppMenuBar(menus: _menus(), child: page!),
            child: page,
          ),
  );

  List<MenuGroup> _menus() {
    const line = MenuLine();
    final watching = player.channel != null;
    MenuCommand act(
      AppAction a,
      String label, {
      bool on = true,
      bool? checked,
    }) => MenuCommand(
      label,
      on ? _handler(a) : null,
      checked: checked,
      hint: keyboardHint(settings.keysOf(a)),
      action: a,
    );
    return [
      const MenuGroup('Palinsestra', macAppEntries),
      macEditMenu,
      MenuGroup(tr('Channels', 'Canali'), [
        act(AppAction.channelUp, tr('Next channel', 'Canale successivo')),
        act(AppAction.channelDown, tr('Previous channel', 'Canale precedente')),
        act(
          AppAction.variantNext,
          tr('Next variant', 'Variante successiva'),
          on: player.variantIndex != null,
        ),
        act(
          AppAction.lastChannel,
          tr('Last channel watched', 'Ultimo canale guardato'),
          on: player.previous != null,
        ),
        MenuCommand(
          tr('Channel list', 'Lista dei canali'),
          () => _setList(!_list),
          checked: _list,
        ),
        line,
        act(
          AppAction.detach,
          tr(
            'Take back to the main window',
            'Riporta nella finestra principale',
          ),
        ),
      ]),
      MenuGroup(tr('Playback', 'Riproduzione'), [
        act(
          AppAction.playPause,
          player.ended
              ? tr('Watch again', 'Riguarda')
              : watching && !player.paused
              ? tr('Pause', 'Pausa')
              : tr('Resume', 'Riprendi'),
          on: watching || player.previous != null,
        ),
        act(
          AppAction.stop,
          tr('Stop the channel', 'Ferma il canale'),
          on: watching,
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
        act(AppAction.mute, tr('Mute', 'Muto'), checked: player.muted),
        act(AppAction.volumeUp, tr('Turn the volume up', 'Alza il volume')),
        act(
          AppAction.volumeDown,
          tr('Turn the volume down', 'Abbassa il volume'),
        ),
        act(
          AppAction.tracks,
          tr('Audio, subtitles and picture…', 'Audio, sottotitoli e immagine…'),
          on: watching,
        ),
      ]),
      MenuGroup(tr('View', 'Vista'), [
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
        MenuCommand(
          tr('Show link…', 'Mostra link…'),
          watching ? _showLink : null,
        ),
        act(
          AppAction.aspect,
          tr('Next fit', 'Adattamento successivo'),
          on: watching,
        ),
        act(
          AppAction.screenshot,
          tr('Save the frame', 'Salva il fotogramma'),
          on: watching,
        ),
        line,
        act(
          AppAction.fullscreen,
          tr('Full screen', 'Schermo intero'),
          checked: _fullscreen,
        ),
        act(
          AppAction.alwaysOnTop,
          tr('Always on top', 'Sempre in primo piano'),
          checked: _onTop,
        ),
      ]),
      macWindowMenu,
    ];
  }

  /// Link of the channel being watched, with the same rules as the main window.
  Future<void> _showLink() async {
    final channel = player.channel;
    if (channel == null) return;
    final locked = await widget.link.locked();
    if (!mounted) return;
    if (locked) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Parental control is active: the link can be seen from the main '
                  'window, with the PIN.',
              'Il controllo parentale è attivo: il link si vede dalla finestra '
                  'principale, con il PIN.',
            ),
          ),
        ),
      );
      return;
    }
    await showChannelLink(
      context,
      channel,
      variant: player.variant,
      resolved: player.resolvedUrl,
    );
  }

  /// The same controls as the main window.
  Widget _player(BuildContext context) {
    Widget button(
      String key,
      String label,
      IconData icon,
      VoidCallback onPressed,
    ) => IconButton(
      key: Key(key),
      tooltip: label,
      color: Colors.white,
      onPressed: onPressed,
      icon: Icon(icon),
    );
    return PlayerPane(
      guide: _guide,
      settings: settings,
      playback: player,
      video: widget.video,
      fullscreen: _fullscreen,
      onToggleFullscreen: () => _setFullscreen(!_fullscreen),
      window: widget.window,
      gestures: settings.touchGestures,
      onZap: _zap,
      wheelZaps: settings.wheelZaps,
      onTop: _onTop,
      onToggleOnTop: _toggleOnTop,
      onLink: _showLink,
      menu: (at) => contextEntries(context, at, [
        for (final g in _menus())
          if ({
            tr('Channels', 'Canali'),
            tr('Playback', 'Riproduzione'),
            tr('View', 'Vista'),
          }.contains(g.label)) ...[
            const MenuLine(),
            if (g.label == tr('Channels', 'Canali')) ...g.entries else g,
          ],
      ]),
      extra: [
        button(
          'detached-link',
          tr('Show link', 'Mostra link'),
          Icons.link,
          _showLink,
        ),
        button(
          'detached-list',
          _list
              ? tr('Close the channel list', 'Chiudi la lista dei canali')
              : tr('Channel list', 'Lista dei canali'),
          Icons.list,
          () => _setList(!_list),
        ),
        button(
          'detached-back',
          tr(
            'Take back to the main window (W)',
            'Riporta nella finestra principale (W)',
          ),
          Icons.input,
          _giveBack,
        ),
      ],
    );
  }

  /// The channel reached with the key held down, about to open.
  Widget _next(ChannelNode c) => Align(
    alignment: Alignment.topRight,
    child: Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          [?_guide.number(c), c.name].join('  '),
          key: const Key('detached-next'),
          style: const TextStyle(color: Colors.white),
        ),
      ),
    ),
  );

  Widget _channels(BuildContext context) {
    final search = ChannelSearch(_search.text);
    final all = search.isEmpty
        ? widget.link.allowed
        : widget.link.allowed.where((c) => search.score(c) != null).toList();
    return Material(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              key: const Key('detached-search'),
              controller: _search,
              focusNode: _searchFocus,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (all.firstOrNull case final c?) player.play(c);
              },
              decoration: InputDecoration(
                labelText: tr('Search channel', 'Cerca canale'),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: all.isEmpty
                ? Center(child: Text(tr('No channels', 'Nessun canale')))
                : ListView.builder(
                    itemCount: all.length,
                    itemBuilder: (context, i) => ContextArea(
                      longPress: true,
                      items: () => [
                        contextItem(
                          tr('Watch', 'Guarda'),
                          () => player.play(all[i]),
                        ),
                        if (!all[i].isFlat)
                          for (final (n, v) in all[i].variants.indexed)
                            contextItem(
                              tr(
                                'Watch variant ${n + 1}: ${v.label}',
                                'Guarda la variante ${n + 1}: ${v.label}',
                              ),
                              () => player.play(all[i], variant: v),
                            ),
                      ],
                      child: ListTile(
                        title: Text(
                          all[i].name,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: all[i].key == player.channel?.key,
                        onTap: () => player.play(all[i]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
