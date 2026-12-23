// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'guides_dialog.dart';
import 'playlist_manager.dart' show formatWhen;

String coverageLabel(CoverageStatus s) => switch (s) {
  CoverageStatus.covered => 'Con guida',
  CoverageStatus.ending => 'Guida in scadenza',
  CoverageStatus.expired => 'Guida finita',
  CoverageStatus.unknownId => 'Id sconosciuto',
  CoverageStatus.noId => 'Senza id',
};

IconData coverageIcon(CoverageStatus s) => switch (s) {
  CoverageStatus.covered => Icons.event_available,
  CoverageStatus.ending => Icons.schedule,
  CoverageStatus.expired => Icons.event_busy,
  CoverageStatus.unknownId => Icons.help_outline,
  CoverageStatus.noId => Icons.link_off,
};

/// Scheda "Guida" del gestore: quanti canali della playlist hanno la guida
/// EPG, quali no e perché, con abbinamenti proposti per nome. Gli
/// abbinamenti valgono solo per la guida (mai per il failover) e si
/// annullano dalla cronologia delle scelte.
class EpgCoverageView extends StatefulWidget {
  const EpgCoverageView({
    super.key,
    required this.library,
    required this.sourceId,
  });

  final LibraryController library;
  final String sourceId;

  @override
  State<EpgCoverageView> createState() => _EpgCoverageViewState();
}

class _EpgCoverageViewState extends State<EpgCoverageView> {
  late Future<EpgCoverage> _coverage = _load();

  /// Stati mostrati (di default solo quelli da sistemare).
  Set<CoverageStatus> _shown = {
    CoverageStatus.expired,
    CoverageStatus.unknownId,
    CoverageStatus.noId,
    CoverageStatus.ending,
  };

  Future<EpgCoverage> _load() => widget.library.epgCoverage(widget.sourceId);

  Future<void> _link(Map<VariantKey, String?> links, String message) async {
    await widget.library.setEpgLinks(links);
    if (!mounted) return;
    setState(() => _coverage = _load());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () async {
            final h = await widget.library.choiceHistory(widget.sourceId);
            if (h.isEmpty) return;
            await widget.library.restoreChoices(
              widget.sourceId,
              h.first.choices,
            );
            if (mounted) setState(() => _coverage = _load());
          },
        ),
      ),
    );
  }

  Future<void> _guides() async {
    await showGuidesDialog(context, widget.library);
    if (mounted) setState(() => _coverage = _load());
  }

  Future<void> _choose(CoverageItem item) async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) =>
          GuideChannelPicker(library: widget.library, initialQuery: item.title),
    );
    if (id == null) return;
    await _link({item.key: id}, '"${item.title}" abbinato a $id');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _coverage,
    builder: (context, snap) {
      final c = snap.data;
      if (c == null) {
        return snap.hasError
            ? Center(child: Text('Errore: ${snap.error}'))
            : const Center(child: CircularProgressIndicator());
      }
      return _build(context, c);
    },
  );

  Widget _build(BuildContext context, EpgCoverage c) {
    final theme = Theme.of(context);
    final items = [
      for (final i in c.items)
        if (_shown.contains(i.status)) i,
    ];
    final sure = c.sure.toList();
    final header = <Widget>[
      if (c.guideChannels == 0)
        const Card(
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Nessuna guida EPG caricata'),
            subtitle: Text(
              'Le guide dichiarate dalla playlist si scaricano da sole; '
              'altrimenti aggiungine una con "Guide TV".',
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: _guides,
          icon: const Icon(Icons.playlist_add),
          label: const Text('Guide TV'),
        ),
      ),
      Text(
        '${(c.ratio * 100).round()}% dei ${c.items.length} canali ha la guida',
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: c.ratio, minHeight: 8),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in CoverageStatus.values)
            FilterChip(
              avatar: Icon(coverageIcon(s), size: 18),
              label: Text('${coverageLabel(s)} (${c.count(s)})'),
              selected: _shown.contains(s),
              onSelected: (on) => setState(
                () => _shown = on ? {..._shown, s} : ({..._shown}..remove(s)),
              ),
            ),
        ],
      ),
      if (sure.isNotEmpty) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => _link({
              for (final i in sure) i.key: i.sureSuggestion!.id,
            }, '${sure.length} canali abbinati alla guida'),
            icon: const Icon(Icons.auto_fix_high),
            label: Text('Abbina ${sure.length} suggerimenti sicuri'),
          ),
        ),
      ],
      const SizedBox(height: 4),
      Text(
        'Gli abbinamenti valgono solo per la guida: non uniscono canali e non '
        'cambiano il failover. La playlist originale resta com\'è.',
        style: theme.textTheme.bodySmall,
      ),
      const Divider(height: 24),
      if (items.isEmpty) const Text('Niente da mostrare con questi filtri. 🎉'),
    ];
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: header.length + items.length,
      itemBuilder: (context, i) => i < header.length
          ? header[i]
          : _tile(context, items[i - header.length]),
    );
  }

  Widget _tile(BuildContext context, CoverageItem i) {
    final best = i.suggestions.firstOrNull;
    final detail = [
      coverageLabel(i.status),
      if (i.until != null) 'fino al ${formatWhen(i.until)}',
      if (i.epgId != null) 'id ${i.epgId}${i.linked ? ' (a mano)' : ''}',
      if (i.group != null) i.group!,
    ].join(' · ');
    return ListTile(
      leading: Icon(coverageIcon(i.status)),
      title: Text(i.title),
      subtitle: Text(detail),
      onTap: () => _choose(i),
      trailing: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (best != null && !i.status.hasGuide)
            TextButton(
              onPressed: () => _link({
                i.key: best.id,
              }, '"${i.title}" abbinato a "${best.name}"'),
              child: Text(
                'Abbina a "${best.name}"${best.hasData ? '' : ' (senza programmi)'}',
              ),
            ),
          IconButton(
            tooltip: 'Scegli dalla guida',
            onPressed: () => _choose(i),
            icon: const Icon(Icons.manage_search),
          ),
          if (i.linked)
            IconButton(
              tooltip: 'Scollega',
              onPressed: () =>
                  _link({i.key: null}, 'Abbinamento di "${i.title}" tolto'),
              icon: const Icon(Icons.link_off),
            ),
        ],
      ),
    );
  }
}

/// Ricerca tra i canali delle guide caricate; restituisce l'id scelto.
class GuideChannelPicker extends StatefulWidget {
  const GuideChannelPicker({
    super.key,
    required this.library,
    this.initialQuery = '',
  });

  final LibraryController library;
  final String initialQuery;

  @override
  State<GuideChannelPicker> createState() => _GuideChannelPickerState();
}

class _GuideChannelPickerState extends State<GuideChannelPicker> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late final Future<List<GuideChannel>> _channels = widget.library
      .guideChannels();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Scegli il canale della guida'),
    content: SizedBox(
      width: 480,
      height: 420,
      child: Column(
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Nome o id (maiuscole indifferenti)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder(
              future: _channels,
              builder: (context, snap) {
                final all = snap.data;
                if (all == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final words = _query.text
                    .toLowerCase()
                    .split(RegExp(r'\s+'))
                    .where((w) => w.isNotEmpty);
                final hits = [
                  for (final c in all)
                    if (words.every(
                      (w) =>
                          c.id.toLowerCase().contains(w) ||
                          c.names.any((n) => n.toLowerCase().contains(w)),
                    ))
                      c,
                ];
                if (hits.isEmpty) {
                  return const Center(child: Text('Nessun canale trovato'));
                }
                return ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(hits[i].names.firstOrNull ?? hits[i].id),
                    subtitle: Text(hits[i].id),
                    onTap: () => Navigator.pop(context, hits[i].id),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
    ],
  );
}
