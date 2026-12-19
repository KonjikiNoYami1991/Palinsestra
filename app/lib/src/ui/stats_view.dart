// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'health_view.dart' show healthLabel;

/// Percentuale leggibile (`0.254` → `25%`; sotto l'1% ma non zero → `<1%`).
String percent(double f) {
  if (f > 0 && f < 0.01) return '<1%';
  return '${(f * 100).round()}%';
}

/// Scheda "Statistiche" del gestore: com'è fatta la playlist (gruppi,
/// qualità indicata nei nomi, tipi di contenuto, completezza dei dati) e
/// quanto ne resta in libreria dopo le tue scelte. Solo lettura: nessun
/// indirizzo mostrato, nessun controllo in rete.
class StatsView extends StatefulWidget {
  const StatsView({super.key, required this.library, required this.sourceId});

  final LibraryController library;
  final String sourceId;

  @override
  State<StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends State<StatsView> {
  late Future<PlaylistStats?> _stats = _load();
  bool _allGroups = false;

  /// Gruppi mostrati prima di "Mostra tutti".
  static const _topGroups = 10;

  Future<PlaylistStats?> _load() => widget.library.sourceStats(widget.sourceId);

  @override
  Widget build(BuildContext context) => FutureBuilder<PlaylistStats?>(
    future: _stats,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final s = snap.data;
      if (s == null) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('La playlist non è ancora stata caricata'),
          ),
        );
      }
      return _body(context, s);
    },
  );

  Widget _body(BuildContext context, PlaylistStats s) {
    final theme = Theme.of(context);
    final groups = _allGroups ? s.groups : s.groups.take(_topGroups).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${s.total} voci, ${s.visible} in libreria'
                '${s.hidden > 0 ? ', ${s.hidden} escluse dalle tue scelte' : ''}',
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Ricalcola',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _stats = _load()),
            ),
          ],
        ),
        Text(
          'Conteggi sulla playlist originale. La qualità è quella scritta nel '
          'nome, non misurata.',
          style: theme.textTheme.bodySmall,
        ),
        _Section('Completezza dei dati', [
          _Bar('Con id della guida (tvg-id)', s.withTvgId, s.total),
          _Bar('Con logo', s.withLogo, s.total),
          _Bar('Con numero di canale', s.withChannelNumber, s.total),
          _Bar('Con archivio (catch-up)', s.withCatchup, s.total),
        ]),
        _Section('Qualità indicata nel nome', [
          for (final q in StreamQuality.values)
            if ((s.quality[q] ?? 0) > 0) _Bar(q.label, s.quality[q]!, s.total),
        ]),
        _Section('Tipo di contenuto', [
          for (final k in StreamKind.values)
            if ((s.kinds[k] ?? 0) > 0) _Bar(k.label, s.kinds[k]!, s.total),
        ]),
        _Section('Indirizzi', [
          for (final p in StreamProtocol.values)
            if ((s.protocols[p] ?? 0) > 0)
              _Bar(p.label, s.protocols[p]!, s.total),
          _Line('Server diversi', '${s.servers}'),
          _Line(
            'Indirizzi ripetuti',
            s.repeatedUrls == 0
                ? 'nessuno'
                : '${s.repeatedUrls} (vedi la scheda Doppioni)',
          ),
          if (s.withHeaders > 0)
            _Line('Con intestazioni proprie (User-Agent…)', '${s.withHeaders}'),
          if (s.withDrm > 0)
            _Line(
              'Con licenza DRM dichiarata',
              '${s.withDrm} (servono un lettore e una licenza legittimi)',
            ),
        ]),
        if (s.health.isNotEmpty)
          _Section('Ultimi controlli di salute', [
            for (final MapEntry(:key, :value) in s.health.entries)
              _Bar(healthLabel(key), value, s.total),
          ]),
        _Section('Gruppi (${s.groups.length})', [
          for (final g in groups)
            _Bar(
              g.name ?? 'Senza gruppo',
              g.total,
              s.total,
              trailing: g.visible == g.total
                  ? null
                  : '${g.visible} in libreria',
            ),
          if (s.groups.length > _topGroups)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _allGroups = !_allGroups),
                child: Text(
                  _allGroups
                      ? 'Mostra solo i più grandi'
                      : 'Mostra tutti i ${s.groups.length} gruppi',
                ),
              ),
            ),
        ]),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 16),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

/// Riga con barra: etichetta, "n di totale (percentuale)".
class _Bar extends StatelessWidget {
  const _Bar(this.label, this.count, this.total, {this.trailing});

  final String label;
  final int count;
  final int total;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final f = total == 0 ? 0.0 : count / total;
    final extra = trailing == null ? '' : ' · $trailing';
    return Semantics(
      label: '$label: $count su $total, ${percent(f)}$extra',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
                Text('$count · ${percent(f)}$extra'),
              ],
            ),
            const SizedBox(height: 2),
            LinearProgressIndicator(value: f),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Flexible(child: Text(value, textAlign: TextAlign.end)),
      ],
    ),
  );
}
