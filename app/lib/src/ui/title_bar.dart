// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../playback.dart';
import '../window.dart';
import 'app_menu.dart';

/// Tiene la barra del titolo del sistema d'accordo con l'app: canale e
/// programma in onda, colori del tema. La barra resta quella vera, con i
/// pulsanti e i gesti di ogni sistema.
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

  /// Titolo del programma in onda, se la guida lo conosce.
  final String? Function() programme;

  /// Solo il video in finestra: la barra diventa nera come lui.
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
    // Il programma in onda cambia anche senza eventi.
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
