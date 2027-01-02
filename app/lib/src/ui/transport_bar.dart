// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../playback.dart';

/// Short duration: `1:05`, `1:02:03`.
String formatClock(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  String two(int n) => n.toString().padLeft(2, '0');
  return s < 3600
      ? '${s ~/ 60}:${two(s % 60)}'
      : '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

/// Pause, stop, 10-second jumps, position and back to live. In live TV you move
/// within the part still in memory.
class TransportBar extends StatefulWidget {
  const TransportBar({
    super.key,
    required this.playback,
    required this.visible,
    this.leading = const [],
    this.trailing = const [],
  });

  final PlaybackController playback;

  /// Bar hidden: the engine is not asked for the position.
  final bool visible;

  /// Extra buttons, at the start.
  final List<Widget> leading;

  /// Extra buttons, at the end.
  final List<Widget> trailing;

  @override
  State<TransportBar> createState() => _TransportBarState();
}

class _TransportBarState extends State<TransportBar> {
  bool get _playing => widget.playback.state == PlaybackState.playing;
  late bool _was = _playing;

  Timer? _tick;
  Timeline? _line;

  /// Position while the slider is being dragged, in seconds.
  double? _drag;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(TransportBar old) {
    super.didUpdateWidget(old);
    final playing = _playing;
    if (old.visible != widget.visible || playing != _was) _follow();
    _was = playing;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _follow() {
    _tick?.cancel();
    if (!widget.visible || !_playing) return;
    unawaited(_read());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _read());
  }

  Future<void> _read() async {
    final t = await widget.playback.engine.timeline();
    if (!mounted || (t == null && _line == null)) return;
    setState(() => _line = t);
  }

  Future<void> _do(Future<void> Function() action) async {
    await action();
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.playback;
    // While the channel is opening or in error it can only be stopped.
    final playing = _playing;
    final t = playing ? _line : null;
    final canSeek = t != null && t.end - t.start > const Duration(seconds: 2);
    IconButton button(
      String key,
      String tooltip,
      IconData icon,
      Future<void> Function()? action, {
      VoidCallback? direct,
    }) => IconButton(
      key: Key(key),
      tooltip: tooltip,
      color: Colors.white,
      disabledColor: Colors.white38,
      onPressed: direct ?? (action == null ? null : () => _do(action)),
      icon: Icon(icon),
    );
    final stop = button(
      'player-stop',
      tr('Stop (.)', 'Ferma (.)'),
      Icons.stop,
      // It does not go through [_do]: afterwards, this bar is gone.
      null,
      direct: () => unawaited(p.stop()),
    );
    final buttons = [
      if (playing && p.ended)
        TextButton.icon(
          key: const Key('player-again'),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: p.watchAgain,
          icon: const Icon(Icons.replay),
          label: Text(tr('Watch again', 'Riguarda')),
        )
      else if (playing)
        button(
          'player-pause',
          p.paused
              ? tr('Resume (K)', 'Riprendi (K)')
              : tr('Pause (K)', 'Pausa (K)'),
          p.paused ? Icons.play_arrow : Icons.pause,
          () => p.setPaused(!p.paused),
        ),
      stop,
      if (playing) ...[
        button(
          'player-rewind',
          tr('Back 10 seconds (J)', 'Indietro di 10 secondi (J)'),
          Icons.replay_10,
          canSeek ? () => p.seekBy(const Duration(seconds: -10)) : null,
        ),
        button(
          'player-forward',
          tr('Forward 10 seconds (L)', 'Avanti di 10 secondi (L)'),
          Icons.forward_10,
          canSeek && !p.ended
              ? () => p.seekBy(const Duration(seconds: 10))
              : null,
        ),
      ],
    ];
    final late = t != null && t.live && (p.paused || !t.atLive);
    final label = playing && p.ended
        ? tr('Finished', 'Finito')
        : t == null
        ? null
        : t.live
        ? (late
              ? tr(
                  '${formatClock(t.behind)} behind live',
                  'In differita di ${formatClock(t.behind)}',
                )
              : tr('Live', 'In diretta'))
        : '${formatClock(t.position)} / ${formatClock(t.end)}';
    final end = [
      if (label != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(label, style: const TextStyle(color: Colors.white)),
        ),
      if (late)
        TextButton(
          key: const Key('player-live'),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () => _do(p.goLive),
          child: Text(tr('Back to live', 'Torna in diretta')),
        ),
      ...widget.trailing,
    ];
    final controls = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [...widget.leading, ...buttons, ...end],
    );
    if (!canSeek) return controls;
    final min = t.start.inMilliseconds / 1000;
    final max = t.end.inMilliseconds / 1000;
    // In live TV the slider sits at the end: the seconds already in memory are
    // not a delay.
    final value =
        _drag ?? (late || !t.live ? t.position.inMilliseconds / 1000 : max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // On a row of its own: it fits in every window and with enlarged text.
        Slider(
          key: const Key('player-position'),
          min: min,
          max: max,
          value: value.clamp(min, max),
          semanticFormatterCallback: (v) => t.live
              ? tr(
                  '${formatClock(Duration(seconds: (max - v).round()))} behind live',
                  '${formatClock(Duration(seconds: (max - v).round()))} '
                      'dietro la diretta',
                )
              : formatClock(Duration(seconds: v.round())),
          onChanged: (v) => setState(() => _drag = v),
          onChangeEnd: (v) => _do(() async {
            await p.seekTo(Duration(milliseconds: (v * 1000).round()));
            _drag = null;
          }),
        ),
        controls,
      ],
    );
  }
}
