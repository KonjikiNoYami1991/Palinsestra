// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart' show NowNext;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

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

/// Una finestra staccata: un canale con i suoi controlli, il suo zapping e la
/// sua lista.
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

  /// Chiude questa finestra.
  final Future<void> Function() onClose;

  @override
  Widget build(BuildContext context) => MaterialApp(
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
    player.addListener(_onPlayer);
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
    player.removeListener(_onPlayer);
    _awake.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onPlayer() {
    if (player.channel?.key != _asked) {
      _now = null;
      unawaited(_askNow());
    }
    if (mounted) setState(() {});
  }

  /// Chiede alla finestra principale che cosa c'è in onda.
  Future<void> _askNow() async {
    final c = player.channel;
    _asked = c?.key;
    if (c == null) return;
    var guide = await widget.link.nowOn(c);
    if (guide == null) {
      // La guida può essere ancora in arrivo: si richiede una volta sola.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || player.channel?.key != c.key) return;
      guide = await widget.link.nowOn(c);
    }
    if (mounted && player.channel?.key == c.key) setState(() => _now = guide);
  }

  void _zap(int delta) {
    final all = widget.link.channels;
    if (all.isEmpty) return;
    final i = all.indexWhere((c) => c.key == player.channel?.key);
    unawaited(player.play(all[(i + delta) % all.length]));
  }

  void _setFullscreen(bool on) {
    if (on == _fullscreen) return;
    setState(() => _fullscreen = on);
    unawaited(widget.window.setFullscreen(on));
  }

  void _setList(bool on) {
    if (!on) _search.clear();
    setState(() => _list = on);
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

  /// Solo le azioni che qui hanno un senso.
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

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): _escape,
      for (final a in AppAction.values)
        if (_handler(a) case final run?)
          for (final k in settings.keysOf(a))
            isTypingKey(k)
                    ? UnlessTyping(SingleActivator(k))
                    : SingleActivator(k):
                run,
    },
    child: Focus(
      autofocus: true,
      child: _chrome(
        Scaffold(
          backgroundColor: Colors.black,
          body: Row(
            children: [
              Expanded(child: _player(context)),
              if (_list) SizedBox(width: 300, child: _channels(context)),
            ],
          ),
        ),
      ),
    ),
  );

  /// Barra del titolo e, su macOS, i menù nella barra di sistema: altrove la
  /// finestra è piccola e bastano i comandi sul video.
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
      MenuGroup('Canali', [
        act(AppAction.channelUp, 'Canale successivo'),
        act(AppAction.channelDown, 'Canale precedente'),
        act(
          AppAction.variantNext,
          'Variante successiva',
          on: player.variantIndex != null,
        ),
        act(
          AppAction.lastChannel,
          'Ultimo canale guardato',
          on: player.previous != null,
        ),
        MenuCommand('Lista dei canali', () => _setList(!_list), checked: _list),
        line,
        act(AppAction.detach, 'Riporta nella finestra principale'),
      ]),
      MenuGroup('Riproduzione', [
        act(
          AppAction.playPause,
          watching && !player.paused ? 'Pausa' : 'Riprendi',
          on: watching || player.previous != null,
        ),
        act(AppAction.stop, 'Ferma il canale', on: watching),
        line,
        act(AppAction.rewind, 'Indietro di 10 secondi', on: watching),
        act(AppAction.forward, 'Avanti di 10 secondi', on: watching),
        act(AppAction.live, 'Torna in diretta', on: watching),
        line,
        act(AppAction.mute, 'Muto', checked: player.muted),
        act(AppAction.volumeUp, 'Alza il volume'),
        act(AppAction.volumeDown, 'Abbassa il volume'),
        act(AppAction.tracks, 'Audio, sottotitoli e immagine…', on: watching),
      ]),
      MenuGroup('Vista', [
        act(AppAction.info, 'Barra del canale', on: watching),
        act(
          AppAction.stats,
          'Info tecniche',
          on: watching,
          checked: player.showStats.value,
        ),
        MenuCommand('Mostra link…', watching ? _showLink : null),
        act(AppAction.aspect, 'Adattamento successivo', on: watching),
        act(AppAction.screenshot, 'Salva il fotogramma', on: watching),
        line,
        act(AppAction.fullscreen, 'Schermo intero', checked: _fullscreen),
        act(AppAction.alwaysOnTop, 'Sempre in primo piano', checked: _onTop),
      ]),
      macWindowMenu,
    ];
  }

  /// Link del canale in visione, con le stesse regole della finestra principale.
  Future<void> _showLink() async {
    final channel = player.channel;
    if (channel == null) return;
    final locked = await widget.link.locked();
    if (!mounted) return;
    if (locked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Il controllo parentale è attivo: il link si vede dalla finestra '
            'principale, con il PIN.',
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

  /// Gli stessi comandi della finestra principale.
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
          if (const {'Canali', 'Riproduzione', 'Vista'}.contains(g.label)) ...[
            const MenuLine(),
            if (g.label == 'Canali') ...g.entries else g,
          ],
      ]),
      extra: [
        button('detached-link', 'Mostra link', Icons.link, _showLink),
        button(
          'detached-list',
          _list ? 'Chiudi la lista dei canali' : 'Lista dei canali',
          Icons.list,
          () => _setList(!_list),
        ),
        button(
          'detached-back',
          'Riporta nella finestra principale (W)',
          Icons.input,
          _giveBack,
        ),
      ],
    );
  }

  Widget _channels(BuildContext context) {
    final search = ChannelSearch(_search.text);
    final all = search.isEmpty
        ? widget.link.channels
        : widget.link.channels.where((c) => search.score(c) != null).toList();
    return Material(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              key: const Key('detached-search'),
              controller: _search,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (all.firstOrNull case final c?) player.play(c);
              },
              decoration: const InputDecoration(
                labelText: 'Cerca canale',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: all.isEmpty
                ? const Center(child: Text('Nessun canale'))
                : ListView.builder(
                    itemCount: all.length,
                    itemBuilder: (context, i) => ContextArea(
                      longPress: true,
                      items: () => [
                        contextItem('Guarda', () => player.play(all[i])),
                        if (!all[i].isFlat)
                          for (final (n, v) in all[i].variants.indexed)
                            contextItem(
                              'Guarda la variante ${n + 1}: ${v.label}',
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
