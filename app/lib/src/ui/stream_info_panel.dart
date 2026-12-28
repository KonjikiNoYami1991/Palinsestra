// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../playback.dart';
import '../stream_stats.dart';
import '../vpn.dart';
import 'tv_scope.dart';

/// Pannello con le informazioni tecniche del canale, a parte dalla barra: si
/// apre quando serve (tasto I) e resta finché non lo si chiude. Si aggiorna
/// ogni secondo, ogni due su telefoni e TV. Sulla TV e sugli schermi bassi sta
/// su due colonne, e lo chiude Indietro.
class StreamInfoPanel extends StatefulWidget {
  const StreamInfoPanel({
    super.key,
    required this.playback,
    this.vpn,
    this.onLink,
    this.columns = 1,
  });

  static const width = 340.0;

  final VpnController? vpn;

  /// Mostra il link del canale (senza: niente pulsante).
  final VoidCallback? onLink;
  final int columns;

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
    final mobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    _poll = Timer.periodic(
      Duration(seconds: mobile ? 2 : 1),
      (_) => _refresh(),
    );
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
      ('VPN', _vpn(v)),
    ];
  }

  String _vpn(ChannelVariant v) {
    if (ServerVpn.ofStream(v.entry.streamUrl) != null) {
      return 'decisa dal server';
    }
    final vpn = widget.vpn;
    if (vpn == null) return StreamStats.missing;
    final profile = vpn.profileOf(v.route);
    return profile == null ? 'no, rete normale' : 'sì, «${profile.name}»';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final name = widget.playback.channel?.name ?? '';
    final flow = _stats?.describe() ?? const <(String, String)>[];
    final origin = _origin;
    final tv = TvScope.of(context);
    final rows = [...flow, ...origin];
    final half = (rows.length / 2).ceil();
    Widget row((String, String) r) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 124,
              child: Text(r.$1, style: const TextStyle(color: Colors.white70)),
            ),
            Expanded(
              child: Text(
                r.$2,
                style: r.$2 == StreamStats.missing
                    ? const TextStyle(color: Colors.white60)
                    : null,
              ),
            ),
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
          width: StreamInfoPanel.width * widget.columns,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, tv ? 12 : 4, tv ? 16 : 4, 12),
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
                      if (tv)
                        const Text(
                          'Indietro chiude',
                          style: TextStyle(color: Colors.white70),
                        ),
                      if (!tv && widget.onLink != null)
                        IconButton(
                          key: const Key('stream-info-link'),
                          tooltip: 'Mostra link',
                          color: Colors.white,
                          onPressed: widget.onLink,
                          icon: const Icon(Icons.link, size: 20),
                        ),
                      if (!tv)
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
                      if (!tv)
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
                    const Text('Il canale non è ancora partito'),
                  if (widget.columns == 2)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final part in [rows.take(half), rows.skip(half)])
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [for (final r in part) row(r)],
                            ),
                          ),
                      ],
                    )
                  else ...[
                    for (final r in flow) row(r),
                    const Divider(color: Colors.white24, endIndent: 12),
                    for (final r in origin) row(r),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
