// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../playback.dart';
import '../window.dart';
import 'app_menu.dart';

/// Keeps the system's title bar in agreement with the app: channel and
/// programme on air, theme colours. The bar remains the real one, with each
/// system's buttons and gestures.
class TitleBarSync extends StatefulWidget {
  const TitleBarSync({
    super.key,
    required this.window,
    required this.playback,
    required this.programme,
    required this.videoOnly,
    required this.child,
  });

  final WindowControl window;
  final PlaybackController playback;

  /// Title of the programme on air, if the guide knows it.
  final String? Function() programme;

  /// Only the video in the window: the bar turns black like it.
  final bool videoOnly;
  final Widget child;

  @override
  State<TitleBarSync> createState() => _TitleBarSyncState();
}

class _TitleBarSyncState extends State<TitleBarSync> {
  WindowTitleBar? _sent;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_send);
    // The programme on air changes even without events.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => _send());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _send();
  }

  @override
  void didUpdateWidget(TitleBarSync old) {
    super.didUpdateWidget(old);
    _send();
  }

  @override
  void dispose() {
    _clock?.cancel();
    widget.playback.removeListener(_send);
    super.dispose();
  }

  void _send() {
    if (!mounted) return;
    final theme = Theme.of(context);
    final p = widget.playback;
    final bar = WindowTitleBar(
      title: p.channel?.name,
      subtitle: p.channel == null ? null : p.replayTitle ?? widget.programme(),
      background: widget.videoOnly ? Colors.black : titleBarColor(context),
      foreground: widget.videoOnly ? Colors.white : theme.colorScheme.onSurface,
      dark: widget.videoOnly || theme.brightness == Brightness.dark,
    );
    if (bar == _sent) return;
    _sent = bar;
    unawaited(widget.window.setTitleBar(bar));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
