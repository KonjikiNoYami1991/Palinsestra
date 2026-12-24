// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../detached.dart';
import '../keep_awake.dart';
import '../key_bindings.dart';
import '../playback.dart';
import '../settings.dart';
import '../window.dart';
import 'focus_ring.dart';
import 'home_page.dart' show UnlessTyping;
import 'player_pane.dart' show VolumeButton;
import 'screenshot.dart';
import 'theme.dart';
import 'drm_surface.dart';
import 'tracks_dialog.dart';
import 'transport_bar.dart';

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
    themeMode: link.settings.themeMode,
    theme: palinsestraTheme(Brightness.light),
    darkTheme: palinsestraTheme(Brightness.dark),
    builder: (context, child) => FocusRing(child: child!),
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
  bool _shown = true;
  Timer? _hide;
  Timer? _clock;
  String? _now;
  ChannelKey? _asked;

  @override
  void initState() {
    super.initState();
    _awake;
    player.addListener(_onPlayer);
    player.infoRequests.addListener(_poke);
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => _askNow());
    unawaited(player.play(widget.link.first));
    _poke();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _clock?.cancel();
    player.removeListener(_onPlayer);
    player.infoRequests.removeListener(_poke);
    _awake.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onPlayer() {
    if (player.channel?.key != _asked) {
      _now = null;
      unawaited(_askNow());
      _poke();
    }
    if (mounted) setState(() {});
  }

  /// Chiede alla finestra principale che cosa c'è in onda.
  Future<void> _askNow() async {
    final c = player.channel;
    _asked = c?.key;
    if (c == null) return;
    var title = await widget.link.nowOn(c);
    if (title == null) {
      // La guida può essere ancora in arrivo: si richiede una volta sola.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || player.channel?.key != c.key) return;
      title = await widget.link.nowOn(c);
    }
    if (mounted && player.channel?.key == c.key) setState(() => _now = title);
  }

  void _poke() {
    _hide?.cancel();
    if (!_shown && mounted) setState(() => _shown = true);
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _shown = false);
    });
  }

  bool get _visible =>
      _shown ||
      _list ||
      player.state != PlaybackState.playing ||
      (MediaQuery.maybeAccessibleNavigationOf(context) ?? false);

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

  /// Solo le azioni che qui hanno un senso.
  VoidCallback? _handler(AppAction a) => switch (a) {
    AppAction.channelUp => () => _zap(1),
    AppAction.channelDown => () => _zap(-1),
    AppAction.lastChannel => () {
      if (player.previous case final p?) player.play(p);
    },
    AppAction.playPause => () => player.setPaused(!player.paused),
    AppAction.rewind => () => player.seekBy(const Duration(seconds: -10)),
    AppAction.forward => () => player.seekBy(const Duration(seconds: 10)),
    AppAction.live => player.goLive,
    AppAction.fullscreen => () => _setFullscreen(!_fullscreen),
    AppAction.tracks => () => showTracksDialog(context, player),
    AppAction.aspect => player.cycleAspect,
    AppAction.mute => player.toggleMute,
    AppAction.volumeUp => () => player.changeVolume(5),
    AppAction.volumeDown => () => player.changeVolume(-5),
    AppAction.info => _poke,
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
                : SingleActivator(k): () {
              run();
              _poke();
            },
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Row(
          children: [
            Expanded(child: _player(context)),
            if (_list) SizedBox(width: 300, child: _channels(context)),
          ],
        ),
      ),
    ),
  );

  final _barKey = GlobalKey();

  Widget _player(BuildContext context) => MouseRegion(
    cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
    onHover: (_) => _poke(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          label: 'Video: tocca per mostrare i controlli',
          child: GestureDetector(
            onTap: _poke,
            onDoubleTap: () => _setFullscreen(!_fullscreen),
            child: VideoSlot(
              onTop: player.videoOnTop,
              controls: _visible,
              bar: _barKey,
              child: widget.video(context),
            ),
          ),
        ),
        if (player.state == PlaybackState.opening)
          const Center(child: CircularProgressIndicator()),
        Positioned(
          key: _barKey,
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedOpacity(
            opacity: _visible ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(ignoring: !_visible, child: _bar(context)),
          ),
        ),
      ],
    ),
  );

  Widget _bar(BuildContext context) {
    final t = Theme.of(context).textTheme;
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
    return Container(
      color: Colors.black87,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              player.channel?.name ?? '',
              style: t.titleMedium?.copyWith(color: Colors.white),
              overflow: TextOverflow.ellipsis,
            ),
            if (_now case final now?)
              Text(now, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (player.message case final m?)
              Semantics(liveRegion: true, child: Text(m)),
            TransportBar(playback: player, visible: _visible),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                button(
                  'detached-previous',
                  'Canale precedente (PagSu)',
                  Icons.skip_previous,
                  () => _zap(-1),
                ),
                button(
                  'detached-next',
                  'Canale successivo (PagGiù)',
                  Icons.skip_next,
                  () => _zap(1),
                ),
                button(
                  'detached-list',
                  _list ? 'Chiudi la lista dei canali' : 'Lista dei canali',
                  Icons.list,
                  () => _setList(!_list),
                ),
                VolumeButton(playback: player),
                button(
                  'detached-tracks',
                  'Audio, sottotitoli e immagine (T)',
                  Icons.subtitles_outlined,
                  () => showTracksDialog(context, player),
                ),
                button(
                  'detached-fullscreen',
                  _fullscreen
                      ? 'Esci dallo schermo intero (Esc)'
                      : 'Schermo intero (F)',
                  _fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                  () => _setFullscreen(!_fullscreen),
                ),
                button(
                  'detached-back',
                  'Riporta nella finestra principale (W)',
                  Icons.input,
                  _giveBack,
                ),
              ],
            ),
          ],
        ),
      ),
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
                    itemBuilder: (context, i) => ListTile(
                      title: Text(all[i].name, overflow: TextOverflow.ellipsis),
                      selected: all[i].key == player.channel?.key,
                      onTap: () => player.play(all[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
