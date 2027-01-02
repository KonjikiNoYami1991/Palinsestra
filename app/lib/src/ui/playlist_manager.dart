// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'context_menu.dart';
import 'credentials_dialog.dart';
import 'duplicates_page.dart';
import 'epg_coverage_view.dart';
import 'editor_view.dart';
import 'export_dialog.dart';
import 'family_view.dart';
import 'health_view.dart';
import 'import_dialog.dart';
import 'page_scaffold.dart';
import 'profile_menu.dart';
import 'source_history.dart';
import 'version_history_page.dart';
import 'several_dialog.dart';
import 'sources_dialog.dart';
import 'stats_view.dart';

/// Opens the playlist manager.
Future<void> showPlaylistManager(
  BuildContext context,
  LibraryController library, {
  String? select,
  VoidCallback? onManage,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => PlaylistManagerPage(
      library: library,
      initial: select,
      onManage: onManage,
    ),
  ),
);

/// Width from which list and detail sit side by side.
const _wideLayout = 840.0;

/// Playlist manager: list of the sources (order = priority) and, for each,
/// overview, content, rules, EPG guide, stream health, duplicates, hidden
/// entries, history and settings.
///
/// Designed for phones too (one column: list → detail) and TVs (everything
/// reachable with the remote control: up/down buttons instead of dragging, no
/// action available only on hover).
class PlaylistManagerPage extends StatefulWidget {
  const PlaylistManagerPage({
    super.key,
    required this.library,
    this.initial,
    this.onManage,
  });

  final LibraryController library;
  final String? initial;

  /// Opens "Manage" (LCN numbers, order, channel numbers).
  final VoidCallback? onManage;

  @override
  State<PlaylistManagerPage> createState() => _PlaylistManagerPageState();
}

class _PlaylistManagerPageState extends State<PlaylistManagerPage> {
  late String? _selected = widget.initial;

  LibraryController get _lib => widget.library;

  @override
  void initState() {
    super.initState();
    _lib.loadFamily();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _lib,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= _wideLayout;
        final sources = _lib.sources;
        final selected = sources.where((s) => s.id == _selected).firstOrNull;
        final list = _SourceList(
          library: _lib,
          onManage: widget.onManage,
          selected: wide ? selected?.id : null,
          onOpen: (s) {
            if (wide) {
              setState(() => _selected = s.id);
            } else {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ListenableBuilder(
                    listenable: _lib,
                    builder: (context, _) {
                      final now = _lib.sources
                          .where((x) => x.id == s.id)
                          .firstOrNull;
                      return PageScaffold(
                        appBar: AppBar(title: Text(now?.name ?? s.name)),
                        body: now == null
                            ? Center(
                                child: Text(
                                  tr(
                                    'Playlist deleted.',
                                    'Playlist eliminata.',
                                  ),
                                ),
                              )
                            : SourceDetail(library: _lib, source: now),
                      );
                    },
                  ),
                ),
              );
            }
          },
        );
        return PageScaffold(
          appBar: AppBar(
            title: Text(tr('Playlist manager', 'Gestore playlist')),
            actions: [
              if (sources.isNotEmpty) ProfileMenu(library: _lib),
              IconButton(
                key: const Key('order-history'),
                tooltip: tr(
                  'History of the order of playlists, groups and channels',
                  'Cronologia dell\'ordine di playlist, gruppi e canali',
                ),
                icon: const Icon(Icons.history),
                onPressed: () =>
                    showVersionHistory(context, _lib, HistoryScope.order),
              ),
              IconButton(
                tooltip: tr(
                  'Duplicate cleanup (all playlists)',
                  'Pulizia doppioni (tutte le playlist)',
                ),
                icon: const Icon(Icons.cleaning_services_outlined),
                onPressed: sources.isEmpty
                    ? null
                    : () => showDuplicates(context, _lib),
              ),
              IconButton(
                key: const Key('playlists-several'),
                tooltip: tr('Select several…', 'Scegli più voci…'),
                icon: const Icon(Icons.checklist),
                onPressed: sources.length > 1
                    ? () => _several(context, _lib)
                    : null,
              ),
              IconButton(
                tooltip: tr('Add playlist', 'Aggiungi playlist'),
                icon: const Icon(Icons.add),
                onPressed: () => showAddSourceDialog(context, _lib),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: sources.isEmpty
              ? Center(
                  child: Text(
                    tr(
                      'No playlists: add one.',
                      'Nessuna playlist: aggiungine una.',
                    ),
                  ),
                )
              : !wide
              ? list
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 340, child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: selected == null
                          ? Center(
                              child: Text(
                                tr(
                                  'Choose a playlist from the list.',
                                  'Scegli una playlist dall\'elenco.',
                                ),
                              ),
                            )
                          : SourceDetail(
                              key: ValueKey(selected.id),
                              library: _lib,
                              source: selected,
                            ),
                    ),
                  ],
                ),
        );
      },
    ),
  );
}

Future<void> _several(BuildContext context, LibraryController library) async {
  final byId = {for (final s in library.sources) s.id: s};
  final messenger = ScaffoldMessenger.of(context);
  final chosen = await chooseSeveral(
    context,
    title: tr('Select playlists', 'Scegli le playlist'),
    items: [
      for (final s in byId.values)
        (
          id: s.id,
          name: s.name,
          note: s.enabled ? '' : tr('Off', 'Spenta'),
          easy: true,
        ),
    ],
    actions: playlistActions(
      remove: tr('Delete', 'Elimina'),
      on: (id) => byId[id]!.enabled,
      ask: (ids) {
        final (title, text) = askRemovePlaylists([
          for (final id in ids) byId[id]!.name,
        ]);
        final children = library.sources.any(
          (s) => s.kind == SourceKind.derived && !ids.contains(s.id),
        );
        return (
          title,
          children
              ? '$text\n\n${tr('Derived playlists keep their channels.', 'Le playlist derivate tengono i loro canali.')}'
              : text,
        );
      },
    ),
  );
  if (chosen == null) return;
  final result = await forEach(chosen.ids, (id) async {
    final now = library.sources.where((s) => s.id == id).firstOrNull;
    if (now == null) return;
    await (chosen.action == 2
        ? library.removeSource(id)
        : library.editSource(now.copyWith(enabled: chosen.action == 0)));
  });
  if (result.failed > 0) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            '${result.failed} not done: ${result.why}',
            '${result.failed} non riuscite: ${result.why}',
          ),
        ),
      ),
    );
  }
}

class _SourceList extends StatelessWidget {
  const _SourceList({
    required this.library,
    required this.selected,
    required this.onOpen,
    this.onManage,
  });

  final LibraryController library;
  final VoidCallback? onManage;
  final String? selected;
  final void Function(PlaylistSource) onOpen;

  @override
  Widget build(BuildContext context) {
    final sources = library.sources;
    final rows = familyTree(sources, library.parentsOf);
    final theme = Theme.of(context);
    return ListView.builder(
      itemCount: rows.length + (onManage == null ? 0 : 1),
      itemBuilder: (context, r) {
        if (r == rows.length) {
          return ListTile(
            leading: const Icon(Icons.format_list_numbered),
            title: Text(
              tr(
                'LCN numbers, channels and settings',
                'Numeri LCN, canali e impostazioni',
              ),
            ),
            subtitle: Text(
              tr(
                'Terrestrial TV order by region',
                'Ordine del digitale terrestre per regione',
              ),
            ),
            onTap: onManage,
          );
        }
        final row = rows[r];
        final s = row.source;
        final i = sources.indexOf(s);
        final st = library.statusOf(s.id);
        final error = library.errors[s.id] ?? st?.error;
        final derived = s.kind == SourceKind.derived;
        final pending = library.family[s.id]?.pending.length ?? 0;
        // Added, but the window to choose what to import was left open.
        final waiting = s.enabled && error == null && library.isPending(s.id);
        final parts = [
          if (waiting)
            tr(
              'waiting: choose what to import',
              'in attesa: scegli che cosa importare',
            ),
          if (derived) tr('derived', 'derivata'),
          if (!s.enabled) tr('off', 'disattivata'),
          if (st?.entries case final n?) tr('$n entries', '$n voci'),
          if (pending > 0)
            tr('$pending to be approved', '$pending da approvare'),
          if (row.alsoFrom.isNotEmpty)
            tr(
              'also from: ${row.alsoFrom.join(', ')}',
              'anche da: ${row.alsoFrom.join(', ')}',
            ),
        ];
        return Padding(
          padding: EdgeInsetsDirectional.only(start: 24.0 * row.depth),
          child: ContextArea(
            longPress: true,
            items: () => [
              contextItem(tr('Open', 'Apri'), () => onOpen(s)),
              contextItem(
                tr('Update', 'Aggiorna'),
                library.loading
                    ? null
                    : () => library.refreshNow(sourceId: s.id),
              ),
              contextItem(
                s.enabled
                    ? tr('Turn off', 'Disattiva')
                    : tr('Turn on', 'Attiva'),
                () => library.editSource(s.copyWith(enabled: !s.enabled)),
              ),
              contextItem(
                tr('Higher priority', 'Più priorità'),
                i == 0 ? null : () => library.moveSource(s.id, -1),
              ),
              contextItem(
                tr('Lower priority', 'Meno priorità'),
                i == sources.length - 1
                    ? null
                    : () => library.moveSource(s.id, 1),
              ),
              if (library.worldLivePicks(s.id) != null)
                contextItem(
                  tr(
                    'WorldLiveTV lists and groups…',
                    'Liste e gruppi di WorldLiveTV…',
                  ),
                  () => showWorldLiveDialog(context, library, s.id),
                ),
              contextItem(
                tr('Export to file…', 'Esporta su file…'),
                () => showExportDialog(context, library, s),
              ),
              const PopupMenuDivider(),
              contextItem(
                tr('Delete…', 'Elimina…'),
                () => confirmRemoveSource(context, library, s),
              ),
            ],
            child: ListTile(
              key: ValueKey('source-row-$r'),
              autofocus: r == 0,
              selected: s.id == selected,
              leading: Icon(
                error != null
                    ? Icons.error_outline
                    : derived
                    ? Icons.account_tree_outlined
                    : s.enabled
                    ? Icons.check_circle_outline
                    : Icons.pause_circle_outline,
                color: error != null ? theme.colorScheme.error : null,
                semanticLabel: error != null
                    ? tr('in error', 'in errore')
                    : derived
                    ? tr('derived playlist', 'playlist derivata')
                    : s.enabled
                    ? tr('on', 'attiva')
                    : tr('off', 'disattivata'),
              ),
              title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                parts.isEmpty
                    ? tr('priority ${i + 1}', 'priorità ${i + 1}')
                    : parts.join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: waiting
                  ? () => showImportChoice(context, library, s.id)
                  : () => onOpen(s),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('Higher priority', 'Più priorità'),
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: i == 0
                        ? null
                        : () => library.moveSource(s.id, -1),
                  ),
                  IconButton(
                    tooltip: tr('Lower priority', 'Meno priorità'),
                    icon: const Icon(Icons.arrow_downward),
                    onPressed: i == sources.length - 1
                        ? null
                        : () => library.moveSource(s.id, 1),
                  ),
                  Tooltip(
                    message: tr('Active playlist', 'Playlist attiva'),
                    child: Switch(
                      value: s.enabled,
                      onChanged: (v) =>
                          library.editSource(s.copyWith(enabled: v)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Detail of a playlist, in tabs.
class SourceDetail extends StatelessWidget {
  const SourceDetail({super.key, required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 12,
    child: Column(
      children: [
        TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: tr('Overview', 'Panoramica')),
            Tab(text: tr('Family', 'Famiglia')),
            Tab(text: tr('Contents', 'Contenuto')),
            const Tab(text: 'Editor'),
            Tab(text: tr('Statistics', 'Statistiche')),
            Tab(text: tr('Rules', 'Regole')),
            Tab(text: tr('Guide', 'Guida')),
            Tab(text: tr('Health', 'Salute')),
            Tab(text: tr('Duplicates', 'Doppioni')),
            Tab(text: tr('Hidden', 'Nascosti')),
            Tab(text: tr('History', 'Cronologia')),
            Tab(text: tr('Settings', 'Impostazioni')),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _Overview(library: library, source: source),
              FamilyView(library: library, source: source),
              _Content(library: library, source: source),
              EditorView(library: library, source: source),
              StatsView(library: library, sourceId: source.id),
              RulesEditor(library: library, sourceId: source.id),
              EpgCoverageView(library: library, sourceId: source.id),
              HealthView(library: library, sourceId: source.id),
              DuplicatesPage(
                library: library,
                sourceId: source.id,
                embedded: true,
              ),
              HiddenList(library: library, sourceId: source.id),
              SourceHistory(library: library, sourceId: source.id),
              _Settings(
                key: ValueKey(source.id),
                library: library,
                source: source,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

// -------------------------------------------------------------- overview

class _Overview extends StatefulWidget {
  const _Overview({required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  late final Future<List<PlaylistComparison>> _sisters = _lib.sisters(_s.id);

  LibraryController get _lib => widget.library;
  PlaylistSource get _s => widget.source;

  List<PlaylistSource> get _others => [
    for (final o in _lib.sources)
      if (o.id != _s.id) o,
  ];

  Future<void> _compare() async {
    final ids = await _pickSources(
      context,
      title: tr('Compare “${_s.name}” with…', 'Confronta "${_s.name}" con…'),
      sources: _others,
    );
    if (ids == null || ids.isEmpty || !mounted) return;
    await showComparison(context, _lib, _s.id, ids.single);
  }

  Future<void> _delete() => confirmRemoveSource(context, _lib, _s);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final st = _lib.statusOf(_s.id);
    final error = _lib.errors[_s.id] ?? st?.error;
    final names = {for (final x in _lib.sources) x.id: x.name};
    final parents = _lib.parentsOf[_s.id];
    final children = [
      for (final MapEntry(:key, :value) in _lib.parentsOf.entries)
        if (value.contains(_s.id)) ?names[key],
    ];
    final derived = _s.kind == SourceKind.derived;
    String row(String k, String v) => '$k: $v';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(_s.name, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final line in [
          row(tr('Type', 'Tipo'), switch (_s.kind) {
            SourceKind.url => 'link',
            SourceKind.file => 'file',
            SourceKind.derived => tr(
              'derived (logical copy)',
              'derivata (copia logica)',
            ),
          }),
          if (derived)
            row(
              tr('Parents', 'Madri'),
              parents == null || parents.isEmpty
                  ? tr(
                      'none (independent channels)',
                      'nessuna (canali autonomi)',
                    )
                  : [for (final p in parents) names[p] ?? p].join(', '),
            )
          else
            // Never credentials in sight, even if the address had any.
            row(tr('Origin', 'Origine'), redactUrl(_s.location)),
          row(tr('Entries', 'Voci'), '${st?.entries ?? '—'}'),
          row(
            tr('Last update', 'Ultimo aggiornamento'),
            formatWhen(st?.updatedAt),
          ),
          row(tr('Last check', 'Ultimo controllo'), formatWhen(st?.checkedAt)),
          row(
            tr('Automatic update', 'Aggiornamento automatico'),
            describeRefresh(_s, st),
          ),
          if (nextCheckOf(_s, st) case final next?)
            row(tr('Next check', 'Prossimo controllo'), formatWhen(next)),
          if (children.isNotEmpty)
            row(tr('Children', 'Figlie'), children.join(', ')),
          if (!derived)
            row(
              tr('Original', 'Originale'),
              tr(
                'never changed: your choices are separate rules',
                'mai modificato: le tue scelte sono regole a parte',
              ),
            ),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(line),
          ),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(
            error,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          if (isCredentialError(error))
            Text(
              tr(
                'The server rejects the login or it is missing: update it below '
                    'with “Login…”.',
                'Il server rifiuta le credenziali o ne mancano: aggiornale qui '
                    'sotto con "Credenziali…".',
              ),
            ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _lib.loading
                  ? null
                  : () => _lib.refreshNow(sourceId: _s.id),
              icon: const Icon(Icons.refresh),
              label: Text(
                derived
                    ? tr(
                        'Update from the parents now',
                        'Aggiorna dalle madri ora',
                      )
                    : tr('Update now', 'Aggiorna ora'),
              ),
            ),
            if (_s.kind == SourceKind.url)
              isCredentialError(error)
                  ? FilledButton.icon(
                      key: const Key('overview-credentials'),
                      onPressed: () => showCredentialsDialog(context, _lib, _s),
                      icon: const Icon(Icons.key),
                      label: Text(tr('Login…', 'Credenziali…')),
                    )
                  : OutlinedButton.icon(
                      key: const Key('overview-credentials'),
                      onPressed: () => showCredentialsDialog(context, _lib, _s),
                      icon: const Icon(Icons.key),
                      label: Text(tr('Login…', 'Credenziali…')),
                    ),
            OutlinedButton.icon(
              key: const Key('overview-export'),
              onPressed: () => showExportDialog(context, _lib, _s),
              icon: const Icon(Icons.file_download_outlined),
              label: Text(tr('Export to file…', 'Esporta su file…')),
            ),
            OutlinedButton.icon(
              onPressed: _others.isEmpty ? null : _compare,
              icon: const Icon(Icons.compare_arrows),
              label: Text(tr('Compare with…', 'Confronta con…')),
            ),
            OutlinedButton.icon(
              key: const Key('overview-create-child'),
              onPressed: () =>
                  showCreateChildDialog(context, _lib, parents: {_s.id}),
              icon: const Icon(Icons.account_tree_outlined),
              label: Text(tr('Create a child', 'Crea una figlia')),
            ),
            OutlinedButton.icon(
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('Delete', 'Elimina')),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          tr('Sibling lists', 'Liste sorelle'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        FutureBuilder(
          future: _sisters,
          builder: (context, snap) {
            final list = snap.data;
            if (list == null) return const LinearProgressIndicator();
            if (list.isEmpty) {
              return Text(
                tr(
                  'No playlist very similar to this one (compared by address and '
                      'tvg-id).',
                  'Nessuna playlist molto simile a questa (confronto per '
                      'indirizzo e tvg-id).',
                ),
              );
            }
            return Column(
              children: [
                for (final c in list)
                  _SisterCard(
                    comparison: c,
                    onCompare: () =>
                        showComparison(context, _lib, _s.id, c.b.id),
                    onMerge: () => showCreateChildDialog(
                      context,
                      _lib,
                      parents: {_s.id, c.b.id},
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SisterCard extends StatelessWidget {
  const _SisterCard({
    required this.comparison,
    required this.onCompare,
    required this.onMerge,
  });

  final PlaylistComparison comparison;
  final VoidCallback onCompare;
  final VoidCallback onMerge;

  @override
  Widget build(BuildContext context) {
    final c = comparison;
    return Card(
      child: ListTile(
        title: Text(
          tr('Very similar to “${c.b.name}”', 'Molto simile a "${c.b.name}"'),
        ),
        subtitle: Text(
          tr(
            '${c.common.length} in common · ${c.onlyA.length} only here · '
                '${c.onlyB.length} only there (${(c.similarity * 100).round()}% '
                'alike)',
            '${c.common.length} in comune · ${c.onlyA.length} solo qui · '
                '${c.onlyB.length} solo là '
                '(${(c.similarity * 100).round()}% di somiglianza)',
          ),
        ),
        trailing: Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: onCompare,
              child: Text(tr('Compare', 'Confronta')),
            ),
            TextButton(onPressed: onMerge, child: Text(tr('Mix', 'Mischia'))),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- content

class _Content extends StatefulWidget {
  const _Content({required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  late Future<SourceFilter> _filter = widget.library.sourceFilter(
    widget.source.id,
  );
  bool _opening = false;

  /// With a huge playlist the window takes seconds to appear.
  Future<void> _choose() async {
    setState(() => _opening = true);
    try {
      await showImportChoice(context, widget.library, widget.source.id);
    } finally {
      if (mounted) {
        setState(() {
          _opening = false;
          _filter = widget.library.sourceFilter(widget.source.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      FutureBuilder(
        future: _filter,
        builder: (context, snap) {
          final f = snap.data;
          if (f == null) return const LinearProgressIndicator();
          if (f.isPending) {
            return Text(
              tr(
                'Waiting: choose what to import.',
                'In attesa: scegli cosa importare.',
              ),
            );
          }
          return Text(
            [
              f.excludedGroups.isEmpty
                  ? tr('All groups imported', 'Tutti i gruppi importati')
                  : tr(
                      '${f.excludedGroups.length} groups excluded',
                      '${f.excludedGroups.length} gruppi esclusi',
                    ),
              tr(
                '${f.excludedVariants.length} entries excluded or hidden',
                '${f.excludedVariants.length} voci escluse o nascoste',
              ),
              f.newGroups == NewGroupPolicy.include
                  ? tr('new groups: imported', 'gruppi nuovi: importati')
                  : tr('new groups: ignored', 'gruppi nuovi: ignorati'),
            ].join(' · '),
          );
        },
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _opening ? null : _choose,
          icon: _opening
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.checklist),
          label: Text(
            tr('Choose groups and channels', 'Scegli gruppi e canali'),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        tr(
          'The choice applies again at every update of the playlist; the '
              'original playlist stays as it is.',
          'La scelta si riapplica a ogni aggiornamento della playlist; la '
              'playlist originale resta com\'è.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}

// -------------------------------------------------------------- settings

/// Intervals offered for automatic updates (`null` = manual).
const refreshChoices = <Duration?>[
  null,
  Duration(hours: 1),
  Duration(hours: 6),
  Duration(hours: 12),
  Duration(hours: 24),
  Duration(days: 7),
];

class _Settings extends StatefulWidget {
  const _Settings({super.key, required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final _name = TextEditingController(text: widget.source.name);
  late final _location = TextEditingController(text: widget.source.location);
  late final _agent = TextEditingController(
    text: widget.source.userAgent ?? '',
  );
  late Duration? _every = widget.source.refreshInterval;
  late bool _adaptive = widget.source.adaptive;
  bool _busy = false;
  String? _error;

  /// A child has no address: its channels come from its parents.
  bool get _derived => widget.source.kind == SourceKind.derived;

  @override
  void didUpdateWidget(_Settings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _show(widget.source, unless: oldWidget.source);
    }
  }

  /// Puts [s] in the fields; with [unless], only in those still as in that: what
  /// is being typed stays.
  void _show(PlaylistSource s, {PlaylistSource? unless}) {
    void text(TextEditingController field, String now, String? was) {
      if (field.text != now && (unless == null || field.text == was)) {
        field.text = now;
      }
    }

    text(_name, s.name, unless?.name);
    text(_location, s.location, unless?.location);
    text(_agent, s.userAgent ?? '', unless?.userAgent ?? '');
    if (unless == null || _every == unless.refreshInterval) {
      _every = s.refreshInterval;
    }
    if (unless == null || _adaptive == unless.adaptive) _adaptive = s.adaptive;
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _agent.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = widget.source;
    final loc = _location.text.trim();
    if (loc.isEmpty && !_derived) {
      setState(
        () => _error = s.kind == SourceKind.url
            ? tr('Type the link', 'Scrivi il link')
            : tr('Type the path of the file', 'Scrivi il percorso del file'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final agent = _agent.text.trim();
    try {
      await widget.library.editSource(
        PlaylistSource(
          id: s.id,
          name: _name.text.trim().isEmpty ? s.name : _name.text.trim(),
          kind: s.kind,
          location: loc,
          enabled: s.enabled,
          priority: s.priority,
          refreshInterval: _every,
          userAgent: agent.isEmpty ? null : agent,
          adaptive: _adaptive,
        ),
      );
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = tr('Not saved: try again', 'Non salvato: riprova');
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      // The login typed in the link is no longer there.
      _show(widget.library.sources.where((x) => x.id == s.id).firstOrNull ?? s);
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(tr('Settings saved', 'Impostazioni salvate'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isUrl = widget.source.kind == SourceKind.url;
    final choices = {...refreshChoices, _every}.toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _name,
          decoration: InputDecoration(labelText: tr('Name', 'Nome')),
        ),
        if (!_derived) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _location,
            decoration: InputDecoration(
              labelText: isUrl
                  ? 'Link'
                  : tr('Path of the file', 'Percorso del file'),
              helperText: isUrl
                  ? tr(
                      'User, password and token go into the system keychain',
                      'Utente, password e token vanno nel portachiavi del sistema',
                    )
                  : null,
            ),
          ),
        ],
        if (isUrl) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _agent,
            decoration: InputDecoration(
              labelText: tr(
                'User-Agent (optional)',
                'User-Agent (facoltativo)',
              ),
            ),
          ),
        ],
        if (!_derived) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<Duration?>(
            initialValue: _every,
            decoration: InputDecoration(
              labelText: tr('Automatic update', 'Aggiornamento automatico'),
            ),
            items: [
              for (final d in choices)
                DropdownMenuItem(
                  value: d,
                  child: Text(
                    d == null
                        ? tr('By hand', 'Manuale')
                        : tr(
                            'Every ${formatEvery(d)}',
                            'Ogni ${formatEvery(d)}',
                          ),
                  ),
                ),
            ],
            onChanged: (d) => setState(() => _every = d),
          ),
        ],
        if (isUrl && _every != null)
          SwitchListTile(
            key: const Key('adaptive-refresh'),
            contentPadding: EdgeInsets.zero,
            value: _adaptive,
            title: Text(tr('Adaptive update', 'Aggiornamento adattivo')),
            subtitle: Text(
              tr(
                'Checks more often if the playlist changes often, less often if '
                    'it stays the same (from a quarter to four times the chosen interval) '
                    'and respects what the server says',
                'Controlla più spesso se la playlist cambia spesso, più di rado '
                    'se resta uguale (da un quarto a quattro volte l\'intervallo '
                    'scelto) e rispetta quanto indica il server',
              ),
            ),
            onChanged: (v) => setState(() => _adaptive = v),
          ),
        if (_error case final error?) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(tr('Save', 'Salva')),
          ),
        ),
      ],
    );
  }
}

// -------------------------------------------------------- common windows

/// Choice of one or more playlists.
Future<Set<String>?> _pickSources(
  BuildContext context, {
  required String title,
  required List<PlaylistSource> sources,
  bool multiple = false,
}) => showDialog<Set<String>>(
  context: context,
  builder: (context) {
    final chosen = <String>{};
    return StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final s in sources)
                multiple
                    ? CheckboxListTile(
                        value: chosen.contains(s.id),
                        title: Text(s.name),
                        onChanged: (v) => setState(
                          () => v == true
                              ? chosen.add(s.id)
                              : chosen.remove(s.id),
                        ),
                      )
                    : ListTile(
                        title: Text(s.name),
                        onTap: () => Navigator.of(context).pop({s.id}),
                      ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          if (multiple)
            FilledButton(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(chosen),
              child: Text(tr('Merge', 'Unisci')),
            ),
        ],
      ),
    );
  },
);

/// Comparison between two playlists: in common, only in the first, only in the
/// second (by address or `tvg-id`, never by name).
Future<void> showComparison(
  BuildContext context,
  LibraryController library,
  String a,
  String b,
) => showDialog<void>(
  context: context,
  builder: (context) => FutureBuilder(
    future: library.compareSources(a, b),
    builder: (context, snap) {
      final c = snap.data;
      Widget list(Iterable<String> titles) {
        final t = titles.toList();
        return t.isEmpty
            ? Center(child: Text(tr('No entries.', 'Nessuna voce.')))
            : ListView.builder(
                itemCount: t.length,
                itemExtent: 36,
                itemBuilder: (_, i) => Text(t[i]),
              );
      }

      return AlertDialog(
        title: Text(
          c == null
              ? tr('Comparison', 'Confronto')
              : tr(
                  'Comparison: ${c.a.name} and ${c.b.name}',
                  'Confronto: ${c.a.name} e ${c.b.name}',
                ),
        ),
        content: SizedBox(
          width: 560,
          height: 440,
          child: snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : c == null
              ? Text(
                  tr(
                    'One of the two playlists is not loaded.',
                    'Una delle due playlist non è caricata.',
                  ),
                )
              : DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      Text(
                        tr(
                          '${(c.similarity * 100).round()}% alike · ${(c.overlap * 100).round()}% '
                              'of the smaller one is in the other',
                          '${(c.similarity * 100).round()}% di somiglianza · '
                              '${(c.overlap * 100).round()}% della più piccola '
                              'è nell\'altra',
                        ),
                      ),
                      TabBar(
                        tabs: [
                          Tab(
                            text: tr(
                              'In common (${c.common.length})',
                              'In comune (${c.common.length})',
                            ),
                          ),
                          Tab(
                            text: tr(
                              'Only ${c.a.name} (${c.onlyA.length})',
                              'Solo ${c.a.name} (${c.onlyA.length})',
                            ),
                          ),
                          Tab(
                            text: tr(
                              'Only ${c.b.name} (${c.onlyB.length})',
                              'Solo ${c.b.name} (${c.onlyB.length})',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: TabBarView(
                          children: [
                            list(
                              c.common.map(
                                (p) => p.$1.title == p.$2.title
                                    ? p.$1.title
                                    : '${p.$1.title}  ↔  ${p.$2.title}',
                              ),
                            ),
                            list(c.onlyA.map((e) => e.title)),
                            list(c.onlyB.map((e) => e.title)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Close', 'Chiudi')),
          ),
        ],
      );
    },
  ),
);

/// Right after loading a new playlist: if it is almost identical to one already
/// present it says so and asks what to do. Returns `true` if the user used it
/// as a new version of that one (the new one no longer exists).
Future<bool> offerSisters(
  BuildContext context,
  LibraryController library,
  String newId,
) async {
  final sisters = await library.sisters(newId);
  if (sisters.isEmpty || !context.mounted) return false;
  final c = sisters.first;
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(
        tr('It looks like “${c.b.name}”', 'Assomiglia a "${c.b.name}"'),
      ),
      content: SizedBox(
        width: 480,
        child: Text(
          tr(
            'Of its entries, ${c.common.length} are already in “${c.b.name}” '
                '(same address or tvg-id); ${c.onlyA.length} are only in the new '
                'one and ${c.onlyB.length} only in the old one.\n\n• New version: '
                '“${c.b.name}” will use the new link and keep your choices (groups, '
                'hidden ones, order); the new one is not added.\n• Mix: both playlists '
                'stay and a child that joins them is created (a logical copy, '
                'the originals do not change).\n• Separate: two distinct playlists '
                '(you find the duplicates in the cleanup).',
            'Delle sue voci, ${c.common.length} ci sono già in "${c.b.name}" '
                '(stesso indirizzo o tvg-id); ${c.onlyA.length} sono solo nella '
                'nuova e ${c.onlyB.length} solo nella vecchia.\n\n'
                '• Nuova versione: "${c.b.name}" userà il nuovo link e terrà le tue '
                'scelte (gruppi, nascosti, ordine); la nuova non viene aggiunta.\n'
                '• Mischia: restano due playlist e ne nasce una figlia che le '
                'unisce (copia logica, gli originali non cambiano).\n'
                '• Separata: due playlist distinte (i doppioni li trovi nella '
                'pulizia).',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop('compare'),
          child: Text(tr('Compare', 'Confronta')),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('separate'),
          child: Text(tr('Separate', 'Separata')),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('merge'),
          child: Text(tr('Mix', 'Mischia')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop('replace'),
          child: Text(tr('New version', 'Nuova versione')),
        ),
      ],
    ),
  );
  if (!context.mounted) return false;
  switch (choice) {
    case 'replace':
      try {
        await library.replaceSource(c.b.id, newId);
        return true;
      } on Object {
        if (!context.mounted) return false;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Not done: both playlists are still there',
                'Non riuscito: le due playlist ci sono ancora',
              ),
            ),
          ),
        );
      }
    case 'merge':
      await showCreateChildDialog(context, library, parents: {c.b.id, newId});
    case 'compare':
      await showComparison(context, library, newId, c.b.id);
      if (context.mounted) return offerSisters(context, library, newId);
  }
  return false;
}

String formatWhen(DateTime? t) {
  if (t == null) return '—';
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

/// Like [formatEvery], but rounded for learned intervals (13 h 30 min → "about
/// 14 hours").
String formatAbout(Duration d) {
  if (d.inMinutes % 60 == 0 || d.inMinutes < 90) return formatEvery(d);
  if (d.inHours < 48) {
    return tr(
      'about ${(d.inMinutes / 60).round()} hours',
      'circa ${(d.inMinutes / 60).round()} ore',
    );
  }
  return tr(
    'about ${(d.inHours / 24).round()} days',
    'circa ${(d.inHours / 24).round()} giorni',
  );
}

/// "Automatic update" row of a source, with the adaptive one.
String describeRefresh(PlaylistSource s, SourceStatus? st) {
  final every = s.refreshInterval;
  if (every == null) return tr('manual', 'manuale');
  final base = tr('every ${formatEvery(every)}', 'ogni ${formatEvery(every)}');
  if (s.kind != SourceKind.url || !s.adaptive) return base;
  final now = const AdaptiveRefresh().effective(every, st?.nextInterval);
  if (now == every) return tr('$base, adaptive', '$base, adattivo');
  final why = now > every
      ? tr(
          'unchanged for ${st?.unchanged ?? 0} checks',
          'non cambia da ${st?.unchanged ?? 0} controlli',
        )
      : tr('changes often', 'cambia spesso');
  return tr(
    '$base, adaptive: now every ${formatAbout(now)} ($why)',
    '$base, adattivo: ora ogni ${formatAbout(now)} ($why)',
  );
}

/// Next automatic check expected for a link source.
DateTime? nextCheckOf(PlaylistSource s, SourceStatus? st) {
  final every = s.refreshInterval;
  final checked = st?.checkedAt;
  if (every == null || checked == null || s.kind != SourceKind.url) {
    return null;
  }
  return checked.add(
    s.adaptive
        ? const AdaptiveRefresh().effective(every, st?.nextInterval)
        : every,
  );
}

String formatEvery(Duration d) {
  if (d.inDays >= 1 && d.inHours % 24 == 0) {
    return d.inDays == 1
        ? tr('day', 'giorno')
        : tr('${d.inDays} days', '${d.inDays} giorni');
  }
  if (d.inHours >= 1 && d.inMinutes % 60 == 0) {
    return d.inHours == 1
        ? tr('hour', 'ora')
        : tr('${d.inHours} hours', '${d.inHours} ore');
  }
  return tr('${d.inMinutes} minutes', '${d.inMinutes} minuti');
}
