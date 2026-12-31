// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../playback.dart';
import '../tracks.dart';
import '../window.dart';

/// Finger gestures on the video (phones, tablets, touch screens): the mouse
/// stays as it is.
///
/// - drag up or down: brightness on the left, volume on the right;
/// - drag sideways: back and forward in the live TV in memory;
/// - two fingers up or down: channel change;
/// - pinch: picture filling the screen, or whole;
/// - long press: information;
/// - double tap at the sides: 10 seconds back or forward; in the centre, full
///   screen.
class TouchGestures extends StatefulWidget {
  const TouchGestures({
    super.key,
    required this.playback,
    required this.onTap,
    required this.onDoubleTap,
    required this.child,
    this.onZap,
    this.window,
    this.enabled = true,
  });

  final PlaybackController playback;
  final VoidCallback onTap;

  /// Double tap in the centre, or double click anywhere.
  final VoidCallback onDoubleTap;
  final ValueChanged<int>? onZap;

  /// For the brightness; without it, nothing happens on the left.
  final WindowControl? window;

  /// When off, tap and double tap remain.
  final bool enabled;
  final Widget child;

  @override
  State<TouchGestures> createState() => _TouchGesturesState();
}

enum _Drag { none, brightness, volume, seek, zap, zoom }

class _TouchGesturesState extends State<TouchGestures> {
  _Drag _drag = _Drag.none;
  Offset _moved = Offset.zero;
  double _from = 0;

  /// `null` until known, or where it cannot be adjusted.
  double? _brightness;
  Offset _start = Offset.zero;
  TapDownDetails? _double;
  String? _label;
  Timer? _hide;

  /// Minimum movement before deciding which gesture it is.
  static const _slop = 24.0;

  PlaybackController get _player => widget.playback;
  Size get _size => context.size ?? const Size(1, 1);

  @override
  void initState() {
    super.initState();
    unawaited(_readBrightness());
  }

  Future<void> _readBrightness() async =>
      _brightness = await widget.window?.brightness();

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _say(String text) {
    _hide?.cancel();
    setState(() => _label = text);
    _hide = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _label = null);
    });
  }

  void _begin(ScaleStartDetails d) {
    _drag = _Drag.none;
    _moved = Offset.zero;
    _start = d.localFocalPoint;
  }

  void _update(ScaleUpdateDetails d) {
    if (_player.channel == null) return;
    _moved += d.focalPointDelta;
    if (_drag == _Drag.none) {
      if (d.pointerCount >= 2) {
        if ((d.scale - 1).abs() > 0.15) {
          _drag = _Drag.zoom;
          _zoom(d.scale > 1);
        } else if (_moved.dy.abs() > _slop * 2 && widget.onZap != null) {
          _drag = _Drag.zap;
          HapticFeedback.selectionClick();
          widget.onZap!(_moved.dy < 0 ? 1 : -1);
        }
        return;
      }
      if (_moved.distance < _slop) return;
      if (_moved.dx.abs() > _moved.dy.abs()) {
        _drag = _Drag.seek;
      } else if (_start.dx >= _size.width / 2) {
        _drag = _Drag.volume;
        _from = _player.volume;
      } else if (_brightness case final now?) {
        _drag = _Drag.brightness;
        _from = now;
      } else {
        return;
      }
      // It starts from here, without a jump over the distance already covered.
      _moved = Offset.zero;
      HapticFeedback.selectionClick();
    }
    // The full run over the height of the video goes from zero to the maximum.
    final up = -_moved.dy / _size.height;
    switch (_drag) {
      case _Drag.volume:
        final v = (_from + up * 100).clamp(0, 100).toDouble();
        unawaited(_player.setVolume(v));
        _say('Volume ${v.round()}%');
      case _Drag.brightness:
        final b = (_from + up).clamp(0.02, 1).toDouble();
        _brightness = b;
        unawaited(widget.window!.setBrightness(b));
        _say(
          tr(
            'Brightness ${(b * 100).round()}%',
            'Luminosità ${(b * 100).round()}%',
          ),
        );
      case _Drag.seek:
        final s = _seconds;
        _say(s == 0 ? '0 s' : '${s > 0 ? '+' : '−'}${s.abs()} s');
      case _Drag.none || _Drag.zap || _Drag.zoom:
    }
  }

  /// Half a screen sideways = one minute.
  int get _seconds => (_moved.dx / _size.width * 120).round();

  void _end(ScaleEndDetails _) {
    if (_drag == _Drag.seek && _seconds != 0) {
      unawaited(_player.seekBy(Duration(seconds: _seconds)));
    }
    _drag = _Drag.none;
  }

  void _zoom(bool fill) {
    HapticFeedback.selectionClick();
    _player.aspect.value = fill ? VideoAspect.fill : VideoAspect.auto;
    _say(
      tr(
        'Picture: ${_player.aspect.value.label}',
        'Immagine: ${_player.aspect.value.label}',
      ),
    );
  }

  void _doubleTap() {
    final d = _double;
    final third = _size.width / 3;
    final x = d?.localPosition.dx ?? third * 1.5;
    if (!widget.enabled ||
        d?.kind != PointerDeviceKind.touch ||
        _player.channel == null ||
        (x > third && x < third * 2)) {
      widget.onDoubleTap();
      return;
    }
    HapticFeedback.selectionClick();
    final back = x <= third;
    unawaited(_player.seekBy(Duration(seconds: back ? -10 : 10)));
    _say(back ? '−10 s' : '+10 s');
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      GestureDetector(
        onTap: widget.onTap,
        onDoubleTapDown: (d) => _double = d,
        onDoubleTap: _doubleTap,
        // Middle mouse button: mute.
        onTertiaryTapUp: (_) => _player.toggleMute(),
        child: RawGestureDetector(
          gestures: {
            if (widget.enabled) ...{
              ScaleGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
                    () => ScaleGestureRecognizer(
                      supportedDevices: const {PointerDeviceKind.touch},
                    ),
                    (r) => r
                      ..onStart = _begin
                      ..onUpdate = _update
                      ..onEnd = _end,
                  ),
              LongPressGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    LongPressGestureRecognizer
                  >(
                    () => LongPressGestureRecognizer(
                      supportedDevices: const {PointerDeviceKind.touch},
                    ),
                    (r) => r.onLongPress = () {
                      HapticFeedback.selectionClick();
                      _player.showInfo();
                    },
                  ),
            },
          },
          excludeFromSemantics: true,
          child: widget.child,
        ),
      ),
      if (_label case final text?)
        IgnorePointer(
          child: Center(
            child: Container(
              key: const Key('gesture-label'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 18),
              ),
            ),
          ),
        ),
    ],
  );
}
