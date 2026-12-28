// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../playback.dart';
import '../stream_stats.dart';

/// Pannello con le informazioni tecniche del canale, a parte dalla barra: si
/// apre quando serve (tasto I) e resta finché non lo si chiude. Si aggiorna
/// ogni secondo.
class StreamInfoPanel extends StatefulWidget {
  const StreamInfoPanel({super.key, required this.playback});

  static const width = 320.0;

  final PlaybackController playback;

  @override
  State<StreamInfoPanel> createState() => _StreamInfoPanelState();
}

class _StreamInfoPanelState extends State<StreamInfoPanel> {
  late final Timer _poll;
  StreamStats? _stats;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final s = await widget.playback.engine.stats();
      if (mounted) setState(() => _stats = s);
    } on Object {
      // Motore chiuso o flusso finito: si lascia l'ultimo valore letto.
    }
  }

  /// Da dove arriva: senza indirizzi, che possono contenere la password.
  List<(String, String)> get _origin {
    final p = widget.playback;
    final v = p.variant;
    if (v == null) return const [];
    final scheme = Uri.tryParse(v.entry.streamUrl)?.scheme ?? '';
    final all = p.channel!.variants;
    return [
      ('Playlist', v.source.name),
      if (all.length > 1)
        ('Variante', '${all.indexOf(v) + 1} di ${all.length}: ${v.label}'),
      if (scheme.isNotEmpty) ('Protocollo', scheme.toUpperCase()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final name = widget.playback.channel?.name ?? '';
    final flow = _stats?.describe() ?? const <(String, String)>[];
    final origin = _origin;
    Widget row((String, String) r) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: Text(r.$1, style: const TextStyle(color: Colors.white70)),
            ),
            Expanded(child: Text(r.$2)),
          ],
        ),
      ),
    );
    return Material(
      key: const Key('stream-info'),
      color: const Color(0xF0101418),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.white24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        label: 'Informazioni tecniche',
        child: SizedBox(
          width: StreamInfoPanel.width,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
            child: DefaultTextStyle(
              style: (t.bodyMedium ?? const TextStyle()).copyWith(
                color: Colors.white,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Info tecniche',
                          style: t.titleMedium?.copyWith(color: Colors.white),
                        ),
                      ),
                      IconButton(
                        key: const Key('stream-info-copy'),
                        tooltip: 'Copia',
                        color: Colors.white,
                        onPressed: () => Clipboard.setData(
                          ClipboardData(
                            text: [
                              name,
                              for (final (a, b) in [...flow, ...origin])
                                '$a: $b',
                            ].join('\n'),
                          ),
                        ),
                        icon: const Icon(Icons.copy, size: 20),
                      ),
                      IconButton(
                        key: const Key('stream-info-close'),
                        tooltip: 'Chiudi (I)',
                        color: Colors.white,
                        onPressed: () =>
                            widget.playback.showStats.value = false,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (flow.isEmpty)
                    const Text('Il canale non è ancora partito')
                  else
                    for (final r in flow) row(r),
                  const Divider(color: Colors.white24, endIndent: 12),
                  for (final r in origin) row(r),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
