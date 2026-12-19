// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../playback.dart';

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
  });

  final LibraryController library;
  final PlaybackController playback;
  final WidgetBuilder video;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  State<PlayerPane> createState() => _PlayerPaneState();
}

class _PlayerPaneState extends State<PlayerPane> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Il programma in onda cambia anche senza eventi: si ridisegna ogni 30 s.
    _clock = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.playback;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onDoubleTap: widget.onToggleFullscreen,
            child: p.channel == null
                ? const Center(
                    child: Text(
                      'Scegli un canale',
                      style: TextStyle(color: Colors.white70),
                    ),
                  )
                : widget.video(context),
          ),
          if (p.state == PlaybackState.opening)
            const Center(child: CircularProgressIndicator()),
          if (p.channel != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _InfoBar(library: widget.library, playback: p),
            ),
          Positioned(
            top: 4,
            right: 4,
            // Fondo scuro: il pulsante resta leggibile su qualsiasi video.
            child: IconButton(
              tooltip: widget.fullscreen
                  ? 'Esci dallo schermo intero (Esc)'
                  : 'Schermo intero (F)',
              color: Colors.white,
              style: IconButton.styleFrom(backgroundColor: Colors.black54),
              onPressed: widget.onToggleFullscreen,
              icon: Icon(
                widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoBar extends StatelessWidget {
  const _InfoBar({required this.library, required this.playback});

  final LibraryController library;
  final PlaybackController playback;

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
                Expanded(
                  child: Text(
                    channel.name,
                    style: t.titleLarge?.copyWith(color: Colors.white),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!channel.isFlat)
                  Text(
                    '${variant.source.name} · '
                    '${channel.variants.indexOf(variant) + 1}/'
                    '${channel.variants.length}'
                    // Scritto, non solo colorato: si vede che è un ripiego.
                    '${failoverAt == null ? '' : ' · ripiego alle ${_Programme._hm(failoverAt)}'}',
                  ),
                const SizedBox(width: 12),
                _VolumeButton(playback: playback),
              ],
            ),
            if (epg?.now case final now?) _Programme(now, current: true),
            if (epg?.next case final next?) _Programme(next, current: false),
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

class _VolumeButton extends StatelessWidget {
  const _VolumeButton({required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const ExcludeSemantics(
        child: Icon(Icons.volume_up, color: Colors.white70, size: 20),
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
