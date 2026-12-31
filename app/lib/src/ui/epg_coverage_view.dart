// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'guides_dialog.dart';
import 'playlist_manager.dart' show formatWhen;

String coverageLabel(CoverageStatus s) => switch (s) {
  CoverageStatus.covered => tr('With a guide', 'Con guida'),
  CoverageStatus.ending => tr('Guide expiring', 'Guida in scadenza'),
  CoverageStatus.expired => tr('Guide over', 'Guida finita'),
  CoverageStatus.unknownId => tr('Unknown id', 'Id sconosciuto'),
  CoverageStatus.noId => tr('Without id', 'Senza id'),
};

IconData coverageIcon(CoverageStatus s) => switch (s) {
  CoverageStatus.covered => Icons.event_available,
  CoverageStatus.ending => Icons.schedule,
  CoverageStatus.expired => Icons.event_busy,
  CoverageStatus.unknownId => Icons.help_outline,
  CoverageStatus.noId => Icons.link_off,
};

/// "Guide" tab of the manager: how many of the playlist's channels have the EPG
/// guide, which do not and why, with matches suggested by name. Matches only
/// affect the guide (never failover) and can be undone from the history of
/// choices.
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

  /// States shown (by default only those to fix).
  Set<CoverageStatus> _shown = {
    CoverageStatus.expired,
    CoverageStatus.unknownId,
    CoverageStatus.noId,
    CoverageStatus.ending,
  };

  Future<EpgCoverage> _load() => widget.library.epgCoverage(widget.sourceId);

  Future<void> _link(Map<VariantKey, String?> links, String message) async {
    final before = (await widget.library.backend.choices(widget.sourceId))
        .epgLinks;
    await widget.library.setEpgLinks(links);
    if (!mounted) return;
    setState(() => _coverage = _load());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: tr('Undo', 'Annulla'),
          onPressed: () async {
            await widget.library.setEpgLinks({
              for (final k in links.keys) k: before[k],
            });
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
    await _link({
      item.key: id,
    }, tr('“${item.title}” matched to $id', '"${item.title}" abbinato a $id'));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _coverage,
    builder: (context, snap) {
      final c = snap.data;
      if (c == null) {
        return snap.hasError
            ? Center(
                child: Text(
                  tr('Error: ${snap.error}', 'Errore: ${snap.error}'),
                ),
              )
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
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(
              tr('No EPG guide loaded', 'Nessuna guida EPG caricata'),
            ),
            subtitle: Text(
              tr(
                'The guides declared by the playlist download by themselves; otherwise '
                    'add one with “TV guides”.',
                'Le guide dichiarate dalla playlist si scaricano da sole; '
                    'altrimenti aggiungine una con "Guide TV".',
              ),
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: _guides,
          icon: const Icon(Icons.playlist_add),
          label: Text(tr('TV guides', 'Guide TV')),
        ),
      ),
      Text(
        tr(
          '${(c.ratio * 100).round()}% of the ${c.items.length} channels '
              'have a guide',
          '${(c.ratio * 100).round()}% dei ${c.items.length} canali ha la guida',
        ),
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
            onPressed: () => _link(
              {for (final i in sure) i.key: i.sureSuggestion!.id},
              tr(
                '${sure.length} channels matched to the guide',
                '${sure.length} canali abbinati alla guida',
              ),
            ),
            icon: const Icon(Icons.auto_fix_high),
            label: Text(
              tr(
                'Match ${sure.length} safe suggestions',
                'Abbina ${sure.length} suggerimenti sicuri',
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 4),
      Text(
        tr(
          'The matches apply only to the guide: they do not join channels '
              'nor change the failover. The original playlist stays as it is.',
          'Gli abbinamenti valgono solo per la guida: non uniscono canali e non '
              'cambiano il failover. La playlist originale resta com\'è.',
        ),
        style: theme.textTheme.bodySmall,
      ),
      const Divider(height: 24),
      if (items.isEmpty)
        Text(
          tr(
            'Nothing to show with these filters. 🎉',
            'Niente da mostrare con questi filtri. 🎉',
          ),
        ),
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
      if (i.until != null)
        tr('until ${formatWhen(i.until)}', 'fino al ${formatWhen(i.until)}'),
      if (i.epgId != null)
        tr(
          'id ${i.epgId}${i.linked ? ' (by hand)' : ''}',
          'id ${i.epgId}${i.linked ? ' (a mano)' : ''}',
        ),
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
              onPressed: () => _link(
                {i.key: best.id},
                tr(
                  '“${i.title}” matched to “${best.name}”',
                  '"${i.title}" abbinato a "${best.name}"',
                ),
              ),
              child: Text(
                tr(
                  'Match to “${best.name}”${best.hasData ? '' : ' (without programmes)'}',
                  'Abbina a "${best.name}"${best.hasData ? '' : ' (senza programmi)'}',
                ),
              ),
            ),
          IconButton(
            tooltip: tr('Choose from the guide', 'Scegli dalla guida'),
            onPressed: () => _choose(i),
            icon: const Icon(Icons.manage_search),
          ),
          if (i.linked)
            IconButton(
              tooltip: tr('Unlink', 'Scollega'),
              onPressed: () => _link(
                {i.key: null},
                tr(
                  'Match of “${i.title}” removed',
                  'Abbinamento di "${i.title}" tolto',
                ),
              ),
              icon: const Icon(Icons.link_off),
            ),
        ],
      ),
    );
  }
}

/// Search among the channels of the loaded guides; returns the chosen id.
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
    title: Text(
      tr('Choose the channel of the guide', 'Scegli il canale della guida'),
    ),
    content: SizedBox(
      width: 480,
      height: 420,
      child: Column(
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: tr(
                'Name or id (case ignored)',
                'Nome o id (maiuscole indifferenti)',
              ),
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
                  return Center(
                    child: Text(
                      tr('No channels found', 'Nessun canale trovato'),
                    ),
                  );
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
        child: Text(tr('Cancel', 'Annulla')),
      ),
    ],
  );
}
