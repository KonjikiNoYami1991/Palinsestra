// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../health_run.dart';
import '../library_controller.dart';
import 'playlist_manager.dart' show formatWhen;

String healthLabel(HealthStatus s) => switch (s) {
  HealthStatus.ok => 'Funziona',
  HealthStatus.slow => 'Lento',
  HealthStatus.denied => 'Accesso negato',
  HealthStatus.notFound => 'Non trovato',
  HealthStatus.serverError => 'Errore del server',
  HealthStatus.timeout => 'Nessuna risposta',
  HealthStatus.unreachable => 'Irraggiungibile',
  HealthStatus.notStream => 'Non è uno stream',
  HealthStatus.emptyPlaylist => 'Spento (playlist vuota)',
  HealthStatus.unchecked => 'Non verificabile',
  HealthStatus.needsResolver => 'Serve il resolver',
};

IconData healthIcon(HealthStatus s) => switch (s) {
  HealthStatus.ok => Icons.check_circle_outline,
  HealthStatus.slow => Icons.hourglass_bottom,
  HealthStatus.denied => Icons.lock_outline,
  HealthStatus.notFound => Icons.link_off,
  HealthStatus.serverError => Icons.dns_outlined,
  HealthStatus.timeout => Icons.timer_off_outlined,
  HealthStatus.unreachable => Icons.cloud_off,
  HealthStatus.notStream => Icons.web_asset_off,
  HealthStatus.emptyPlaylist => Icons.tv_off,
  HealthStatus.unchecked => Icons.help_outline,
  HealthStatus.needsResolver => Icons.extension_outlined,
};

/// Quali voci controllare.
enum HealthScope { all, problems, never }

/// Scheda "Salute" del gestore: controllo **a mano e lento** degli stream
/// di una playlist, con gli esiti dell'ultimo controllo di ogni voce.
class HealthView extends StatefulWidget {
  const HealthView({super.key, required this.library, required this.sourceId});

  final LibraryController library;
  final String sourceId;

  @override
  State<HealthView> createState() => _HealthViewState();
}

class _HealthViewState extends State<HealthView> {
  Map<VariantKey, HealthRecord>? _saved;
  int _concurrency = 1;
  Duration _pause = const Duration(milliseconds: 500);
  HealthScope _scope = HealthScope.all;
  Set<HealthStatus>? _shown;
  HealthRun? _listened;

  /// Problemi di fila oltre i quali si propone di nascondere.
  static const deadAfter = 3;

  @override
  void initState() {
    super.initState();
    widget.library.addListener(_onLibrary);
    _onLibrary();
    _reload();
  }

  @override
  void dispose() {
    widget.library.removeListener(_onLibrary);
    _listened?.removeListener(_onRun);
    super.dispose();
  }

  void _onLibrary() {
    final run = widget.library.healthRun;
    if (identical(run, _listened)) return;
    _listened?.removeListener(_onRun);
    _listened = run?..addListener(_onRun);
    if (mounted) setState(() {});
  }

  bool _wasRunning = false;
  void _onRun() {
    final running = _listened?.running ?? false;
    if (_wasRunning && !running) _reload();
    _wasRunning = running;
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    final h = await widget.library.health(widget.sourceId);
    if (mounted) setState(() => _saved = h);
  }

  HealthRun? get _run {
    final r = _listened;
    return r != null && r.sourceId == widget.sourceId ? r : null;
  }

  /// Esito più recente: quello del giro in corso, poi quello salvato.
  ProbeResult? _result(VariantKey k) => _run?.results[k] ?? _saved?[k]?.result;

  void _start(List<ChannelVariant> variants) {
    final run = widget.library.startHealthCheck(
      widget.sourceId,
      variants,
      concurrency: _concurrency,
      pause: _pause,
    );
    if (run == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('C\'è già un controllo in corso')),
      );
    }
  }

  List<ChannelVariant> _targets(List<ChannelVariant> all) => switch (_scope) {
    HealthScope.all => all,
    HealthScope.problems => [
      for (final v in all)
        if ((_saved?[v.key]?.fails ?? 0) > 0) v,
    ],
    HealthScope.never => [
      for (final v in all)
        if (_saved?[v.key] == null) v,
    ],
  };

  Future<void> _hide(Set<VariantKey> keys) async {
    await widget.library.setHidden(keys, true);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          keys.length == 1
              ? 'Canale nascosto'
              : '${keys.length} canali nascosti',
        ),
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () => widget.library.setHidden(keys, false),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = widget.library.variantsOf(widget.sourceId);
    final run = _run;
    final busy = widget.library.healthRun?.running ?? false;
    final counts = <HealthStatus, int>{};
    for (final v in all) {
      final r = _result(v.key);
      if (r != null) counts[r.status] = (counts[r.status] ?? 0) + 1;
    }
    final shown =
        _shown ??
        {
          for (final s in HealthStatus.values)
            if (!s.isAlive) s,
        };
    final dead = {
      for (final v in all)
        if ((_saved?[v.key]?.fails ?? 0) >= deadAfter &&
            !(run?.results[v.key]?.status.isAlive ?? false))
          v.key,
    };
    final items = [
      for (final v in all)
        if (_result(v.key) case final r? when shown.contains(r.status)) v,
    ];
    final checked = all.where((v) => _result(v.key) != null).length;

    final header = <Widget>[
      Card(
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('Controllo lento, solo a mano'),
          subtitle: const Text(
            'Apre una connessione per canale, legge pochi dati e la chiude. '
            'Molti provider permettono una sola connessione alla volta e '
            'possono bloccare chi ne apre troppe: meglio non guardare la TV '
            'dallo stesso abbonamento durante il controllo.',
          ),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<int>(
            value: _concurrency,
            onChanged: busy
                ? null
                : (v) => setState(() => _concurrency = v ?? 1),
            items: [
              for (final n in [1, 2, 3, 4])
                DropdownMenuItem(
                  value: n,
                  child: Text(n == 1 ? '1 connessione' : '$n connessioni'),
                ),
            ],
          ),
          DropdownButton<Duration>(
            value: _pause,
            onChanged: busy ? null : (v) => setState(() => _pause = v!),
            items: [
              for (final ms in [250, 500, 1000, 2000])
                DropdownMenuItem(
                  value: Duration(milliseconds: ms),
                  child: Text('pausa ${ms / 1000} s'),
                ),
            ],
          ),
          SegmentedButton<HealthScope>(
            segments: const [
              ButtonSegment(value: HealthScope.all, label: Text('Tutti')),
              ButtonSegment(
                value: HealthScope.problems,
                label: Text('Solo con problemi'),
              ),
              ButtonSegment(
                value: HealthScope.never,
                label: Text('Mai controllati'),
              ),
            ],
            selected: {_scope},
            onSelectionChanged: busy
                ? null
                : (s) => setState(() => _scope = s.first),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          if (run?.running ?? false)
            FilledButton.tonalIcon(
              autofocus: true,
              onPressed: widget.library.stopHealthCheck,
              icon: const Icon(Icons.stop),
              label: const Text('Ferma'),
            )
          else
            FilledButton.icon(
              autofocus: true,
              onPressed: busy || _targets(all).isEmpty
                  ? null
                  : () => _start(_targets(all)),
              icon: const Icon(Icons.health_and_safety_outlined),
              label: Text('Controlla ${_targets(all).length} canali'),
            ),
          const SizedBox(width: 12),
          if (busy && run == null)
            const Text('Controllo in corso su un\'altra playlist'),
        ],
      ),
      if (run != null) ...[
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: run.total == 0 ? 0 : run.done / run.total,
        ),
        const SizedBox(height: 4),
        Text(
          run.running
              ? 'Controllati ${run.done} di ${run.total}…'
              : run.stopped
              ? 'Fermato: ${run.done} di ${run.total} controllati'
              : 'Fatto: ${run.done} controllati',
        ),
      ],
      const SizedBox(height: 12),
      Text(
        '$checked di ${all.length} canali controllati almeno una volta',
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in HealthStatus.values)
            if ((counts[s] ?? 0) > 0)
              FilterChip(
                avatar: Icon(healthIcon(s), size: 18),
                label: Text('${healthLabel(s)} (${counts[s]})'),
                selected: shown.contains(s),
                onSelected: (on) => setState(
                  () => _shown = on ? {...shown, s} : ({...shown}..remove(s)),
                ),
              ),
        ],
      ),
      if (dead.isNotEmpty) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _hide(dead),
            icon: const Icon(Icons.visibility_off_outlined),
            label: Text(
              'Nascondi ${dead.length} canali con problemi da almeno '
              '$deadAfter controlli',
            ),
          ),
        ),
      ],
      const Divider(height: 24),
      if (_saved != null && items.isEmpty)
        Text(
          checked == 0
              ? 'Ancora nessun controllo.'
              : 'Niente da mostrare con questi filtri. 🎉',
        ),
    ];

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: header.length + items.length,
      itemBuilder: (context, i) => i < header.length
          ? header[i]
          : _tile(context, items[i - header.length], busy),
    );
  }

  Widget _tile(BuildContext context, ChannelVariant v, bool busy) {
    final r = _result(v.key)!;
    final saved = _saved?[v.key];
    final fresh = _run?.results.containsKey(v.key) ?? false;
    final detail = [
      healthLabel(r.status),
      if (r.latency != null) '${r.latency!.inMilliseconds} ms',
      if (r.httpCode != null) 'HTTP ${r.httpCode}',
      if (r.hls) 'HLS',
      if (!fresh && saved != null)
        'controllato il ${formatWhen(saved.checkedAt)}',
      if (saved != null && saved.fails > 1) '${saved.fails} volte di fila',
    ].join(' · ');
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        healthIcon(r.status),
        color: r.status.isAlive
            ? colors.primary
            : r.status.isProblem
            ? colors.error
            : null,
      ),
      title: Text(v.title),
      subtitle: Text(detail),
      trailing: Wrap(
        children: [
          IconButton(
            tooltip: 'Ricontrolla',
            onPressed: busy ? null : () => _start([v]),
            icon: const Icon(Icons.refresh),
          ),
          if (r.status.isProblem)
            IconButton(
              tooltip: 'Nascondi',
              onPressed: () => _hide({v.key}),
              icon: const Icon(Icons.visibility_off_outlined),
            ),
        ],
      ),
    );
  }
}
