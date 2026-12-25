// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:library_core/library_core.dart' show ChannelNode;
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../local_recorder.dart';
import '../media_library.dart';
import '../playback.dart';
import '../sleep_timer.dart';
import '../stream_stats.dart';
import '../window.dart';
import 'drm_surface.dart';
import 'home_page.dart' show ChannelLogo;
import 'record_now.dart';
import 'screenshot.dart';
import 'touch_gestures.dart';
import 'tracks_dialog.dart';
import 'transport_bar.dart';

/// Video con barra informazioni (canale, variante, programma in onda e
/// successivo). Doppio clic = solo video.
class PlayerPane extends StatefulWidget {
  const PlayerPane({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
    required this.fullscreen,
    required this.onToggleFullscreen,
    this.mini = false,
    this.onToggleMini,
    this.onDetach,
    this.onZap,
    this.window,
    this.gestures = true,
    this.touchLock = false,
    this.wheelZaps = false,
    this.recorder,
    this.media,
  });

  /// Registrazione su questo computer (senza: niente pulsante).
  final LocalRecorder? recorder;
  final MediaLibrary? media;

  /// Canale successivo (+1) o precedente (−1).
  final ValueChanged<int>? onZap;

  /// Per la luminosità dello schermo (telefoni e tablet).
  final WindowControl? window;

  /// Gesti col dito sul video.
  final bool gestures;

  /// Pulsante che blocca i tocchi a schermo intero.
  final bool touchLock;

  /// Rotella sul video: zapping invece del volume.
  final bool wheelZaps;

  final LibraryController library;
  final PlaybackController playback;
  final WidgetBuilder video;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  /// Mini lettore sempre in primo piano (`null` = pulsante nascosto).
  final bool mini;
  final VoidCallback? onToggleMini;

  /// Apre il canale in una finestra a parte (`null` = pulsante nascosto).
  final VoidCallback? onDetach;

  @override
  State<PlayerPane> createState() => _PlayerPaneState();
}

class _PlayerPaneState extends State<PlayerPane> {
  Timer? _clock;

  // Barra e pulsanti sopra il video: visibili dopo un cambio di canale, un
  // movimento del mouse, un tocco o il tasto Info; poi si nascondono.
  bool _shown = true;
  bool _hovering = false;
  Timer? _hide;
  String? _channelKey;
  bool _locked = false;
  final _bar = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_onPlayback);
    widget.playback.infoRequests.addListener(_poke);
    widget.playback.idleCheck.addListener(_onIdle);
    _channelKey = widget.playback.channel?.key.value;
    _poke();
    // Il programma in onda cambia anche senza eventi: si ridisegna ogni 30 s.
    _clock = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _hide?.cancel();
    widget.playback.removeListener(_onPlayback);
    widget.playback.infoRequests.removeListener(_poke);
    widget.playback.idleCheck.removeListener(_onIdle);
    super.dispose();
  }

  @override
  void didUpdateWidget(PlayerPane old) {
    super.didUpdateWidget(old);
    // Col tasto Indietro si esce sempre: niente schermo bloccato in finestra.
    if (!widget.fullscreen) _locked = false;
  }

  void _onPlayback() {
    final key = widget.playback.channel?.key.value;
    if (key != _channelKey) {
      _channelKey = key;
      _poke();
    }
  }

  void _onIdle() {
    if (mounted) setState(() {});
  }

  void _poke() {
    _hide?.cancel();
    if (!_shown && mounted) setState(() => _shown = true);
    final after = widget.playback.infoBarTimeout;
    if (after != null) {
      _hide = Timer(after, () {
        if (mounted) setState(() => _shown = false);
      });
    }
  }

  void _toggleOverlay() {
    if (_overlayVisible) {
      _hide?.cancel();
      setState(() => _shown = false);
    } else {
      _poke();
    }
  }

  /// Sempre visibili mentre il canale apre o è in errore, col puntatore
  /// sopra, e per chi usa un lettore di schermo (niente controlli che
  /// spariscono sotto le dita).
  bool get _overlayVisible =>
      _shown ||
      _hovering ||
      widget.playback.idleCheck.asking ||
      widget.playback.state != PlaybackState.playing ||
      (MediaQuery.maybeAccessibleNavigationOf(context) ?? false);

  Widget _overlay(Widget child, {bool unlock = false}) {
    final shown = _overlayVisible && _locked == unlock;
    return AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(ignoring: !shown, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.playback;
    final visible = _overlayVisible;
    return MouseRegion(
      // Mouse fermo sul video: spariscono anche il puntatore e i controlli.
      cursor: visible ? MouseCursor.defer : SystemMouseCursors.none,
      onHover: (_) => _poke(),
      child: Listener(
        // Rotella sul video: volume (in su = più forte).
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent || widget.playback.channel == null) {
            return;
          }
          final up = e.scrollDelta.dy < 0;
          if (widget.onZap case final zap? when widget.wheelZaps) {
            zap(up ? -1 : 1);
          } else {
            widget.playback.changeVolume(up ? 5 : -5);
          }
          _poke();
        },
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                label: p.channel == null
                    ? null
                    : 'Video: tocca per mostrare o nascondere i controlli',
                child: TouchGestures(
                  playback: p,
                  enabled: widget.gestures && !_locked,
                  window: widget.window,
                  onTap: _toggleOverlay,
                  onDoubleTap: _locked ? _poke : widget.onToggleFullscreen,
                  onZap: widget.onZap,
                  child: p.channel == null
                      ? const Center(
                          child: Text(
                            'Scegli un canale',
                            style: TextStyle(color: Colors.white70),
                          ),
                        )
                      : ValueListenableBuilder(
                          valueListenable: p.showStats,
                          builder: (context, stats, _) => VideoSlot(
                            onTop: p.videoOnTop,
                            controls: visible || _locked && _shown,
                            bar: _bar,
                            top: 56,
                            left: stats ? 340 : 0,
                            child: widget.video(context),
                          ),
                        ),
                ),
              ),
              if (p.state == PlaybackState.opening)
                const Center(child: CircularProgressIndicator()),
              if (p.channel != null)
                Positioned(
                  key: _bar,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: MouseRegion(
                    onEnter: (_) => setState(() => _hovering = true),
                    onExit: (_) => setState(() => _hovering = false),
                    child: _overlay(
                      _InfoBar(
                        library: widget.library,
                        playback: p,
                        recorder: widget.recorder,
                        media: widget.media,
                        visible: visible,
                      ),
                    ),
                  ),
                ),
              if (p.channel != null)
                Positioned(
                  top: 4,
                  left: 4,
                  child: _overlay(_StatsOverlay(playback: p)),
                ),
              Positioned(
                top: 4,
                right: 4,
                // Fondo scuro: il pulsante resta leggibile su qualsiasi video.
                child: _overlay(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (p.channel != null) ...[
                        IconButton(
                          key: const Key('player-screenshot'),
                          tooltip: 'Salva il fotogramma (S)',
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                          onPressed: () => takeScreenshot(context, p),
                          icon: const Icon(Icons.photo_camera_outlined),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (widget.touchLock &&
                          widget.fullscreen &&
                          p.channel != null) ...[
                        IconButton(
                          key: const Key('player-lock'),
                          tooltip: 'Blocca i tocchi',
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                          onPressed: () {
                            setState(() => _locked = true);
                            _poke();
                          },
                          icon: const Icon(Icons.lock_open),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (widget.onDetach case final detach?
                          when p.channel != null &&
                              !widget.mini &&
                              !widget.fullscreen) ...[
                        IconButton(
                          key: const Key('player-detach'),
                          tooltip: 'Apri in una finestra a parte (W)',
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                          onPressed: detach,
                          icon: const Icon(Icons.open_in_new),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (widget.onToggleMini case final toggle?
                          when !widget.fullscreen) ...[
                        IconButton(
                          key: const Key('player-mini'),
                          tooltip: widget.mini
                              ? 'Torna alla finestra normale (Esc)'
                              : 'Mini lettore in primo piano (P)',
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                          onPressed: toggle,
                          icon: Icon(
                            widget.mini
                                ? Icons.open_in_full
                                : Icons.picture_in_picture_alt,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      IconButton(
                        tooltip: widget.fullscreen
                            ? 'Esci dallo schermo intero (Esc)'
                            : 'Schermo intero (F)',
                        color: Colors.white,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                        ),
                        onPressed: widget.onToggleFullscreen,
                        icon: Icon(
                          widget.fullscreen
                              ? Icons.fullscreen_exit
                              : Icons.fullscreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_locked)
                Positioned(
                  top: 4,
                  right: 4,
                  child: _overlay(
                    unlock: true,
                    FilledButton.icon(
                      key: const Key('player-unlock'),
                      onPressed: () {
                        setState(() => _locked = false);
                        _poke();
                      },
                      icon: const Icon(Icons.lock),
                      label: const Text('Sblocca i tocchi'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoBar extends StatelessWidget {
  const _InfoBar({
    required this.library,
    required this.playback,
    required this.recorder,
    required this.media,
    required this.visible,
  });

  final MediaLibrary? media;

  final LocalRecorder? recorder;
  final bool visible;

  final LibraryController library;
  final PlaybackController playback;

  /// Numero del canale: dato dall'utente o `tvg-chno`, altrimenti la posizione nella lista
  /// (lo stesso che si digita da tastiera o telecomando).
  String? _number(ChannelNode channel) {
    if (library.numberOf(channel) case final n?) {
      return n == n.roundToDouble()
          ? '${n.round()}'
          : '$n'.replaceAll('.', ',');
    }
    final i = library.visibleChannels.indexWhere((c) => c.key == channel.key);
    return i < 0 ? null : '${i + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final channel = playback.channel!;
    final variant = playback.variant ?? channel.primary;
    final epg = library.nowNext(variant);
    final t = Theme.of(context).textTheme;
    final message = playback.message;
    final failoverAt = playback.failoverAt;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // Sfumatura solo nella fascia alta: sotto il testo il fondo è
          // scuro quanto basta per il contrasto su qualsiasi video.
          colors: [Colors.transparent, Colors.black87, Colors.black87],
          stops: [0, 0.35, 1],
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: ChannelLogo(
                    url: channel.primary.entry.attribute('tvg-logo'),
                    name: channel.name,
                  ),
                ),
                const SizedBox(width: 12),
                if (_number(channel) case final n?)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      n,
                      style: t.titleLarge?.copyWith(
                        color: Colors.white70,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    channel.name,
                    style: t.titleLarge?.copyWith(color: Colors.white),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!channel.isFlat)
                  Flexible(
                    child: Text(
                      '${variant.source.name} · '
                      '${channel.variants.indexOf(variant) + 1}/'
                      '${channel.variants.length}'
                      // Scritto, non solo colorato: si vede che è un ripiego.
                      '${failoverAt == null ? '' : ' · ripiego alle ${_Programme._hm(failoverAt)}'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const SizedBox(width: 12),
                IconButton(
                  key: const Key('player-tracks'),
                  tooltip: 'Audio, sottotitoli e immagine (T)',
                  color: Colors.white,
                  onPressed: () => showTracksDialog(context, playback),
                  icon: const Icon(Icons.subtitles_outlined),
                ),
                _SleepButton(
                  timer: playback.sleepTimer,
                  programmeEnd: epg?.now?.stop,
                ),
                VolumeButton(playback: playback),
              ],
            ),
            _SleepStatus(timer: playback.sleepTimer),
            if (playback.replayTitle case final title?)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Icon(Icons.replay, size: 16, color: Colors.white70),
                  Text(
                    'Replay: ${title.isEmpty ? '(senza titolo)' : title}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  TextButton(
                    key: const Key('replay-live'),
                    onPressed: () => playback.play(channel),
                    child: const Text('Torna alla diretta'),
                  ),
                ],
              ),
            if (playback.idleCheck.asking)
              Semantics(
                liveRegion: true,
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    const Icon(
                      Icons.visibility,
                      size: 16,
                      color: Colors.amberAccent,
                    ),
                    const Text(
                      'Stai ancora guardando? Senza risposta la riproduzione '
                      'si ferma tra un minuto.',
                      style: TextStyle(color: Colors.amberAccent),
                    ),
                    TextButton(
                      key: const Key('still-watching'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: playback.idleCheck.activity,
                      child: const Text('Sì, continua'),
                    ),
                  ],
                ),
              ),
            if (epg?.now case final now?) _Programme(now, current: true),
            if (epg?.next case final next?) _Programme(next, current: false),
            if (playback.state == PlaybackState.playing)
              TransportBar(
                playback: playback,
                visible: visible,
                trailing: switch (recorder) {
                  _ when MediaLibrary.isMedia(channel) => _EpisodeButtons(
                    media: media,
                  ),
                  final r? when r.canRecord(channel) => _RecordButton(
                    recorder: r,
                    channel: channel,
                  ),
                  _ => null,
                },
              ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  message,
                  style: TextStyle(
                    color: playback.state == PlaybackState.failed
                        ? Colors.redAccent
                        : Colors.amberAccent,
                  ),
                ),
              ),
            if (playback.state == PlaybackState.failed &&
                playback.retryAt != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('player-retry'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: playback.retryNow,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Riprova ora'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Registra il canale in visione, o ferma la registrazione.
/// Episodio prima e dopo (niente, per un film).
class _EpisodeButtons extends StatelessWidget {
  const _EpisodeButtons({required this.media});

  final MediaLibrary? media;

  @override
  Widget build(BuildContext context) {
    final m = media;
    if (m == null) return const SizedBox.shrink();
    final before = m.neighbour(-1), after = m.neighbour(1);
    return Wrap(
      children: [
        if (before != null)
          IconButton(
            key: const Key('player-episode-before'),
            tooltip: 'Episodio precedente',
            color: Colors.white,
            onPressed: () => m.playNeighbour(-1),
            icon: const Icon(Icons.skip_previous),
          ),
        if (after case final e?)
          TextButton.icon(
            key: const Key('player-episode-after'),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => m.playNeighbour(1),
            icon: const Icon(Icons.skip_next),
            label: Text('Prossimo: S${e.season} E${e.number}'),
          ),
      ],
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.recorder, required this.channel});

  final LocalRecorder recorder;
  final ChannelNode channel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: recorder,
    builder: (context, _) {
      final on = recorder.recordingOf(channel) != null;
      return TextButton.icon(
        key: const Key('player-record'),
        style: TextButton.styleFrom(foregroundColor: Colors.white),
        onPressed: () => toggleRecording(context, recorder, channel),
        icon: Icon(
          on ? Icons.stop : Icons.fiber_manual_record,
          color: Colors.redAccent,
        ),
        label: Text(on ? 'Ferma la registrazione' : 'Registra'),
      );
    },
  );
}

class _Programme extends StatelessWidget {
  const _Programme(this.p, {required this.current});

  final EpgProgramme p;
  final bool current;

  static String _hm(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final stop = p.stop;
    double? progress;
    if (current && stop != null) {
      final total = stop.difference(p.start).inSeconds;
      final done = DateTime.now().toUtc().difference(p.start).inSeconds;
      if (total > 0) progress = (done / total).clamp(0, 1).toDouble();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              stop == null ? _hm(p.start) : '${_hm(p.start)}–${_hm(stop)}',
              style: const TextStyle(color: Colors.white70),
            ),
          ),
          Expanded(
            child: Text(
              current ? p.title : 'Dopo: ${p.title}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: current ? FontWeight.w600 : FontWeight.normal,
                color: current ? Colors.white : Colors.white70,
              ),
            ),
          ),
          if (progress != null)
            SizedBox(
              width: 120,
              child: LinearProgressIndicator(value: progress),
            ),
        ],
      ),
    );
  }
}

/// Menù del timer di spegnimento.
class _SleepButton extends StatelessWidget {
  const _SleepButton({required this.timer, required this.programmeEnd});

  final SleepTimer timer;

  /// Fine del programma in onda, se la guida la conosce.
  final DateTime? programmeEnd;

  static const _quick = [15, 30, 60, 90];

  Future<void> _custom(BuildContext context) async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => const _MinutesDialog(),
    );
    if (minutes != null) timer.start(Duration(minutes: minutes));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timer,
    builder: (context, _) {
      final end = programmeEnd;
      return PopupMenuButton<String>(
        key: const Key('sleep-timer'),
        tooltip: timer.active
            ? 'Timer di spegnimento: ${formatRemaining(timer.remaining)}'
            : 'Timer di spegnimento',
        icon: Icon(
          timer.active ? Icons.bedtime : Icons.bedtime_outlined,
          color: Colors.white,
        ),
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        onSelected: (v) {
          switch (v) {
            case 'end':
              if (end != null) timer.startAt(end);
            case 'custom':
              unawaited(_custom(context));
            case 'cancel':
              timer.cancel();
            case 'close':
              timer.action = timer.action == SleepAction.closeApp
                  ? SleepAction.stopPlayback
                  : SleepAction.closeApp;
            default:
              timer.start(Duration(minutes: int.parse(v)));
          }
        },
        itemBuilder: (_) => [
          for (final m in _quick)
            PopupMenuItem(value: '$m', child: Text('Tra $m minuti')),
          if (end != null && end.isAfter(DateTime.now().toUtc()))
            PopupMenuItem(
              value: 'end',
              child: Text('A fine programma (${_Programme._hm(end)})'),
            ),
          const PopupMenuItem(value: 'custom', child: Text('Scegli tu…')),
          const PopupMenuDivider(),
          CheckedPopupMenuItem(
            value: 'close',
            checked: timer.action == SleepAction.closeApp,
            child: const Text("Alla fine chiudi l'app"),
          ),
          if (timer.active)
            const PopupMenuItem(
              value: 'cancel',
              child: Text('Annulla il timer'),
            ),
        ],
      );
    },
  );
}

/// Riga del timer nella barra: tempo che manca e, nell'ultimo minuto,
/// "Rimanda" e "Annulla" (avviso discreto, nessun popup sul video).
class _SleepStatus extends StatelessWidget {
  const _SleepStatus({required this.timer});

  final SleepTimer timer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timer,
    builder: (context, _) {
      if (!timer.active) return const SizedBox.shrink();
      final left = formatRemaining(timer.remaining);
      final what = timer.action == SleepAction.closeApp
          ? "l'app si chiude"
          : 'la riproduzione si ferma';
      final text = timer.atProgrammeEnd
          ? 'A fine programma $what (tra $left)'
          : 'Tra $left $what';
      return Semantics(
        liveRegion: timer.warning,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Icon(
              Icons.bedtime,
              size: 16,
              color: timer.warning ? Colors.amberAccent : Colors.white70,
            ),
            Text(
              text,
              style: TextStyle(
                color: timer.warning ? Colors.amberAccent : Colors.white,
              ),
            ),
            if (timer.warning) ...[
              TextButton(
                key: const Key('sleep-snooze'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: timer.snooze,
                child: const Text('Rimanda di 15 min'),
              ),
              TextButton(
                key: const Key('sleep-cancel'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: timer.cancel,
                child: const Text('Annulla'),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// Durata personalizzata in minuti (1–720).
class _MinutesDialog extends StatefulWidget {
  const _MinutesDialog();

  @override
  State<_MinutesDialog> createState() => _MinutesDialogState();
}

class _MinutesDialogState extends State<_MinutesDialog> {
  final _field = TextEditingController(text: '45');

  int? get _value {
    final v = int.tryParse(_field.text.trim());
    return v != null && v >= 1 && v <= 720 ? v : null;
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Timer di spegnimento'),
    content: TextField(
      key: const Key('sleep-minutes'),
      controller: _field,
      autofocus: true,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: 'Minuti',
        helperText: 'Da 1 a 720',
        errorText: _value == null ? 'Scrivi un numero da 1 a 720' : null,
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (_value != null) Navigator.pop(context, _value);
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _value == null ? null : () => Navigator.pop(context, _value),
        child: const Text('Avvia'),
      ),
    ],
  );
}

class VolumeButton extends StatelessWidget {
  const VolumeButton({super.key, required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        key: const Key('player-mute'),
        tooltip: playback.muted ? 'Togli il muto (M)' : 'Muto (M)',
        color: Colors.white,
        onPressed: playback.toggleMute,
        icon: Icon(
          playback.muted || playback.volume == 0
              ? Icons.volume_off
              : Icons.volume_up,
        ),
      ),
      SizedBox(
        width: 110,
        child: Semantics(
          label: 'Volume',
          child: Slider(
            value: playback.volume,
            max: 100,
            divisions: 20,
            semanticFormatterCallback: (v) => '${v.round()}%',
            onChanged: playback.setVolume,
          ),
        ),
      ),
    ],
  );
}

/// Riquadro di diagnosi: risoluzione, codec, bitrate, buffer e tipo di
/// decodifica. Chiuso mostra solo il pulsante; aperto si aggiorna ogni secondo.
class _StatsOverlay extends StatefulWidget {
  const _StatsOverlay({required this.playback});

  final PlaybackController playback;

  @override
  State<_StatsOverlay> createState() => _StatsOverlayState();
}

class _StatsOverlayState extends State<_StatsOverlay> {
  Timer? _poll;
  StreamStats? _stats;

  ValueNotifier<bool> get _open => widget.playback.showStats;

  @override
  void initState() {
    super.initState();
    _open.addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    _open.removeListener(_sync);
    _poll?.cancel();
    super.dispose();
  }

  void _sync() {
    _poll?.cancel();
    _poll = null;
    if (_open.value) {
      _refresh();
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    }
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    try {
      final s = await widget.playback.engine.stats();
      if (mounted && _open.value) setState(() => _stats = s);
    } on Object {
      // Statistiche non disponibili (motore chiuso o flusso finito): si
      // lascia l'ultimo valore letto.
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = _open.value;
    final rows = open
        ? (_stats?.describe() ?? const <(String, String)>[])
        : const <(String, String)>[];
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: const Key('player-stats'),
          tooltip: open ? 'Nascondi statistiche (I)' : 'Statistiche (I)',
          color: Colors.white,
          isSelected: open,
          style: IconButton.styleFrom(backgroundColor: Colors.black54),
          onPressed: () => _open.value = !open,
          icon: const Icon(Icons.analytics_outlined),
          selectedIcon: const Icon(Icons.analytics),
        ),
        if (open)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(10),
            constraints: const BoxConstraints(maxWidth: 320),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Semantics(
              container: true,
              label: 'Statistiche del flusso',
              child: DefaultTextStyle(
                style: (t.bodySmall ?? const TextStyle()).copyWith(
                  color: Colors.white,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                child: rows.isEmpty
                    ? const Text('Statistiche non ancora disponibili')
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (label, value) in rows)
                            Text('$label: $value'),
                        ],
                      ),
              ),
            ),
          ),
      ],
    );
  }
}
