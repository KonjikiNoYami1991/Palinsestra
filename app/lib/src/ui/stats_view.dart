// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'health_view.dart' show healthLabel;

/// Readable percentage (`0.254` → `25%`; below 1% but not zero → `<1%`).
String percent(double f) {
  if (f > 0 && f < 0.01) return '<1%';
  return '${(f * 100).round()}%';
}

/// "Statistics" tab of the manager: what the playlist is made of (groups,
/// quality stated in the names, content types, completeness of the data) and
/// how much of it is left in the library after your choices. Read only: no
/// address shown, no network check.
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

  /// Groups shown before "Show all".
  static const _topGroups = 10;

  Future<PlaylistStats?> _load() => widget.library.sourceStats(widget.sourceId);

  void _again() => setState(() {
    _stats = _load();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<PlaylistStats?>(
    future: _stats,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snap.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'The statistics could not be read',
                  'Non riesco a leggere le statistiche',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _again,
                child: Text(tr('Try again', 'Riprova')),
              ),
            ],
          ),
        );
      }
      final s = snap.data;
      if (s == null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr(
                'The playlist has not been loaded yet',
                'La playlist non è ancora stata caricata',
              ),
            ),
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
                tr(
                  '${s.total} entries, ${s.visible} in the library${s.hidden > 0 ? ', ${s.hidden} escluse dalle tue scelte' : ''}',
                  '${s.total} voci, ${s.visible} in libreria'
                      '${s.hidden > 0 ? ', ${s.hidden} escluse dalle tue scelte' : ''}',
                ),
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: tr('Recalculate', 'Ricalcola'),
              icon: const Icon(Icons.refresh),
              onPressed: _again,
            ),
          ],
        ),
        Text(
          tr(
            'Counts on the original playlist. The quality is the one written '
                'in the name, not measured.',
            'Conteggi sulla playlist originale. La qualità è quella scritta nel '
                'nome, non misurata.',
          ),
          style: theme.textTheme.bodySmall,
        ),
        _Section(tr('Completeness of the data', 'Completezza dei dati'), [
          _Bar(
            tr('With a guide id (tvg-id)', 'Con id della guida (tvg-id)'),
            s.withTvgId,
            s.total,
          ),
          _Bar(tr('With a logo', 'Con logo'), s.withLogo, s.total),
          _Bar(
            tr('With a channel number', 'Con numero di canale'),
            s.withChannelNumber,
            s.total,
          ),
          _Bar(
            tr('With an archive (catch-up)', 'Con archivio (catch-up)'),
            s.withCatchup,
            s.total,
          ),
        ]),
        _Section(tr('Quality given in the name', 'Qualità indicata nel nome'), [
          for (final q in StreamQuality.values)
            if ((s.quality[q] ?? 0) > 0) _Bar(q.label, s.quality[q]!, s.total),
        ]),
        _Section(tr('Type of content', 'Tipo di contenuto'), [
          for (final k in StreamKind.values)
            if ((s.kinds[k] ?? 0) > 0) _Bar(k.label, s.kinds[k]!, s.total),
        ]),
        _Section(tr('Addresses', 'Indirizzi'), [
          for (final p in StreamProtocol.values)
            if ((s.protocols[p] ?? 0) > 0)
              _Bar(p.label, s.protocols[p]!, s.total),
          _Line(tr('Different servers', 'Server diversi'), '${s.servers}'),
          _Line(
            tr('Repeated addresses', 'Indirizzi ripetuti'),
            s.repeatedUrls == 0
                ? tr('none', 'nessuno')
                : tr(
                    '${s.repeatedUrls} (see the Duplicates tab)',
                    '${s.repeatedUrls} (vedi la scheda Doppioni)',
                  ),
          ),
          if (s.withHeaders > 0)
            _Line(
              tr(
                'With their own headers (User-Agent…)',
                'Con intestazioni proprie (User-Agent…)',
              ),
              '${s.withHeaders}',
            ),
          if (s.withDrm > 0)
            _Line(
              tr('With a declared DRM licence', 'Con licenza DRM dichiarata'),
              tr(
                '${s.withDrm} (a regular licence is needed)',
                '${s.withDrm} (serve una licenza regolare)',
              ),
            ),
        ]),
        if (s.health.isNotEmpty)
          _Section(tr('Last health checks', 'Ultimi controlli di salute'), [
            for (final MapEntry(:key, :value) in s.health.entries)
              _Bar(healthLabel(key), value, s.total),
          ]),
        _Section(
          tr('Groups (${s.groups.length})', 'Gruppi (${s.groups.length})'),
          [
            for (final g in groups)
              _Bar(
                g.name ?? tr('No group', 'Senza gruppo'),
                g.total,
                s.total,
                trailing: g.visible == g.total
                    ? null
                    : tr(
                        '${g.visible} in the library',
                        '${g.visible} in libreria',
                      ),
              ),
            if (s.groups.length > _topGroups)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _allGroups = !_allGroups),
                  child: Text(
                    _allGroups
                        ? tr(
                            'Show only the largest',
                            'Mostra solo i più grandi',
                          )
                        : tr(
                            'Show all ${s.groups.length} groups',
                            'Mostra tutti i ${s.groups.length} gruppi',
                          ),
                  ),
                ),
              ),
          ],
        ),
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

/// Row with a bar: label, "n of total (percentage)".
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
      label: tr(
        '$label: $count of $total, ${percent(f)}$extra',
        '$label: $count su $total, ${percent(f)}$extra',
      ),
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
