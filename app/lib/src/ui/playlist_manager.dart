// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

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
import 'profile_menu.dart';
import 'source_history.dart';
import 'version_history_page.dart';
import 'sources_dialog.dart';
import 'stats_view.dart';

/// Apre il gestore delle playlist.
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

/// Larghezza da cui elenco e dettaglio stanno affiancati.
const _wideLayout = 840.0;

/// Gestore delle playlist: elenco delle sorgenti (ordine = priorità) e, per
/// ognuna, panoramica, contenuto, regole, guida EPG, salute degli stream,
/// doppioni, nascosti, cronologia e
/// impostazioni.
///
/// Pensato anche per telefono (una colonna: elenco → dettaglio) e TV (tutto
/// raggiungibile col telecomando: pulsanti su/giù invece del trascinamento,
/// nessuna azione solo al passaggio del mouse).
class PlaylistManagerPage extends StatefulWidget {
  const PlaylistManagerPage({
    super.key,
    required this.library,
    this.initial,
    this.onManage,
  });

  final LibraryController library;
  final String? initial;

  /// Apre «Gestisci» (numeri LCN, ordine, numeri dei canali).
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
                      return Scaffold(
                        appBar: AppBar(title: Text(now?.name ?? s.name)),
                        body: now == null
                            ? const Center(child: Text('Playlist eliminata.'))
                            : SourceDetail(library: _lib, source: now),
                      );
                    },
                  ),
                ),
              );
            }
          },
        );
        return Scaffold(
          appBar: AppBar(
            title: const Text('Gestore playlist'),
            actions: [
              if (sources.isNotEmpty) ProfileMenu(library: _lib),
              IconButton(
                key: const Key('order-history'),
                tooltip: 'Cronologia dell\'ordine di playlist, gruppi e canali',
                icon: const Icon(Icons.history),
                onPressed: () =>
                    showVersionHistory(context, _lib, HistoryScope.order),
              ),
              IconButton(
                tooltip: 'Pulizia doppioni (tutte le playlist)',
                icon: const Icon(Icons.cleaning_services_outlined),
                onPressed: sources.isEmpty
                    ? null
                    : () => showDuplicates(context, _lib),
              ),
              IconButton(
                tooltip: 'Aggiungi playlist',
                icon: const Icon(Icons.add),
                onPressed: () => showAddSourceDialog(context, _lib),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: sources.isEmpty
              ? const Center(child: Text('Nessuna playlist: aggiungine una.'))
              : !wide
              ? list
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 340, child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: selected == null
                          ? const Center(
                              child: Text('Scegli una playlist dall\'elenco.'),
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
            title: const Text('Numeri LCN, canali e impostazioni'),
            subtitle: const Text('Ordine del digitale terrestre per regione'),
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
        final parts = [
          if (derived) 'derivata',
          if (!s.enabled) 'disattivata',
          if (st?.entries case final n?) '$n voci',
          if (pending > 0) '$pending da approvare',
          if (row.alsoFrom.isNotEmpty) 'anche da: ${row.alsoFrom.join(', ')}',
        ];
        return Padding(
          padding: EdgeInsetsDirectional.only(start: 24.0 * row.depth),
          child: ContextArea(
            longPress: true,
            items: () => [
              contextItem('Apri', () => onOpen(s)),
              contextItem(
                'Aggiorna',
                library.loading
                    ? null
                    : () => library.refreshNow(sourceId: s.id),
              ),
              contextItem(
                s.enabled ? 'Disattiva' : 'Attiva',
                () => library.editSource(s.copyWith(enabled: !s.enabled)),
              ),
              contextItem(
                'Più priorità',
                i == 0 ? null : () => library.moveSource(s.id, -1),
              ),
              contextItem(
                'Meno priorità',
                i == sources.length - 1
                    ? null
                    : () => library.moveSource(s.id, 1),
              ),
              if (library.worldLivePicks(s.id) != null)
                contextItem(
                  'Liste e gruppi di WorldLiveTV…',
                  () => showWorldLiveDialog(context, library, s.id),
                ),
              contextItem(
                'Esporta su file…',
                () => showExportDialog(context, library, s),
              ),
              const PopupMenuDivider(),
              contextItem(
                'Elimina…',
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
                    ? 'in errore'
                    : derived
                    ? 'playlist derivata'
                    : s.enabled
                    ? 'attiva'
                    : 'disattivata',
              ),
              title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                parts.isEmpty ? 'priorità ${i + 1}' : parts.join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => onOpen(s),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Più priorità',
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: i == 0
                        ? null
                        : () => library.moveSource(s.id, -1),
                  ),
                  IconButton(
                    tooltip: 'Meno priorità',
                    icon: const Icon(Icons.arrow_downward),
                    onPressed: i == sources.length - 1
                        ? null
                        : () => library.moveSource(s.id, 1),
                  ),
                  Tooltip(
                    message: 'Playlist attiva',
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

/// Dettaglio di una playlist, a schede.
class SourceDetail extends StatelessWidget {
  const SourceDetail({super.key, required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 12,
    child: Column(
      children: [
        const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Panoramica'),
            Tab(text: 'Famiglia'),
            Tab(text: 'Contenuto'),
            Tab(text: 'Editor'),
            Tab(text: 'Statistiche'),
            Tab(text: 'Regole'),
            Tab(text: 'Guida'),
            Tab(text: 'Salute'),
            Tab(text: 'Doppioni'),
            Tab(text: 'Nascosti'),
            Tab(text: 'Cronologia'),
            Tab(text: 'Impostazioni'),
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
                key: ValueKey(source),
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

// ------------------------------------------------------------ panoramica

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
      title: 'Confronta "${_s.name}" con…',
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
          row('Tipo', switch (_s.kind) {
            SourceKind.url => 'link',
            SourceKind.file => 'file',
            SourceKind.derived => 'derivata (copia logica)',
          }),
          if (derived)
            row(
              'Madri',
              parents == null || parents.isEmpty
                  ? 'nessuna (canali autonomi)'
                  : [for (final p in parents) names[p] ?? p].join(', '),
            )
          else
            // Mai credenziali a vista, anche se l'indirizzo ne avesse.
            row('Origine', redactUrl(_s.location)),
          row('Voci', '${st?.entries ?? '—'}'),
          row('Ultimo aggiornamento', formatWhen(st?.updatedAt)),
          row('Ultimo controllo', formatWhen(st?.checkedAt)),
          row('Aggiornamento automatico', describeRefresh(_s, st)),
          if (nextCheckOf(_s, st) case final next?)
            row('Prossimo controllo', formatWhen(next)),
          if (children.isNotEmpty) row('Figlie', children.join(', ')),
          if (!derived)
            row(
              'Originale',
              'mai modificato: le tue scelte sono regole a parte',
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
            const Text(
              'Il server rifiuta le credenziali o ne mancano: aggiornale qui '
              'sotto con "Credenziali…".',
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
                derived ? 'Aggiorna dalle madri ora' : 'Aggiorna ora',
              ),
            ),
            if (_s.kind == SourceKind.url)
              isCredentialError(error)
                  ? FilledButton.icon(
                      key: const Key('overview-credentials'),
                      onPressed: () => showCredentialsDialog(context, _lib, _s),
                      icon: const Icon(Icons.key),
                      label: const Text('Credenziali…'),
                    )
                  : OutlinedButton.icon(
                      key: const Key('overview-credentials'),
                      onPressed: () => showCredentialsDialog(context, _lib, _s),
                      icon: const Icon(Icons.key),
                      label: const Text('Credenziali…'),
                    ),
            OutlinedButton.icon(
              key: const Key('overview-export'),
              onPressed: () => showExportDialog(context, _lib, _s),
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('Esporta su file…'),
            ),
            OutlinedButton.icon(
              onPressed: _others.isEmpty ? null : _compare,
              icon: const Icon(Icons.compare_arrows),
              label: const Text('Confronta con…'),
            ),
            OutlinedButton.icon(
              key: const Key('overview-create-child'),
              onPressed: () =>
                  showCreateChildDialog(context, _lib, parents: {_s.id}),
              icon: const Icon(Icons.account_tree_outlined),
              label: const Text('Crea una figlia'),
            ),
            OutlinedButton.icon(
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Elimina'),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('Liste sorelle', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        FutureBuilder(
          future: _sisters,
          builder: (context, snap) {
            final list = snap.data;
            if (list == null) return const LinearProgressIndicator();
            if (list.isEmpty) {
              return const Text(
                'Nessuna playlist molto simile a questa (confronto per '
                'indirizzo e tvg-id).',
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
        title: Text('Molto simile a "${c.b.name}"'),
        subtitle: Text(
          '${c.common.length} in comune · ${c.onlyA.length} solo qui · '
          '${c.onlyB.length} solo là '
          '(${(c.similarity * 100).round()}% di somiglianza)',
        ),
        trailing: Wrap(
          spacing: 4,
          children: [
            TextButton(onPressed: onCompare, child: const Text('Confronta')),
            TextButton(onPressed: onMerge, child: const Text('Mischia')),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- contenuto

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
            return const Text('In attesa: scegli cosa importare.');
          }
          return Text(
            [
              f.excludedGroups.isEmpty
                  ? 'Tutti i gruppi importati'
                  : '${f.excludedGroups.length} gruppi esclusi',
              '${f.excludedVariants.length} voci escluse o nascoste',
              f.newGroups == NewGroupPolicy.include
                  ? 'gruppi nuovi: importati'
                  : 'gruppi nuovi: ignorati',
            ].join(' · '),
          );
        },
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: () async {
            await showImportChoice(context, widget.library, widget.source.id);
            setState(
              () => _filter = widget.library.sourceFilter(widget.source.id),
            );
          },
          icon: const Icon(Icons.checklist),
          label: const Text('Scegli gruppi e canali'),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'La scelta si riapplica a ogni aggiornamento della playlist; la '
        'playlist originale resta com\'è.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}

// ---------------------------------------------------------- impostazioni

/// Intervalli proposti per l'aggiornamento automatico (`null` = manuale).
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
    if (loc.isEmpty) return;
    setState(() => _busy = true);
    final agent = _agent.text.trim();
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
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('Impostazioni salvate')));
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
          decoration: const InputDecoration(labelText: 'Nome'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _location,
          decoration: InputDecoration(
            labelText: isUrl ? 'Link' : 'Percorso del file',
            helperText: isUrl
                ? 'Utente, password e token vanno nel portachiavi del sistema'
                : null,
          ),
        ),
        if (isUrl) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _agent,
            decoration: const InputDecoration(
              labelText: 'User-Agent (facoltativo)',
            ),
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<Duration?>(
          initialValue: _every,
          decoration: const InputDecoration(
            labelText: 'Aggiornamento automatico',
          ),
          items: [
            for (final d in choices)
              DropdownMenuItem(
                value: d,
                child: Text(d == null ? 'Manuale' : 'Ogni ${formatEvery(d)}'),
              ),
          ],
          onChanged: (d) => setState(() => _every = d),
        ),
        if (isUrl && _every != null)
          SwitchListTile(
            key: const Key('adaptive-refresh'),
            contentPadding: EdgeInsets.zero,
            value: _adaptive,
            title: const Text('Aggiornamento adattivo'),
            subtitle: const Text(
              'Controlla più spesso se la playlist cambia spesso, più di rado '
              'se resta uguale (da un quarto a quattro volte l\'intervallo '
              'scelto) e rispetta quanto indica il server',
            ),
            onChanged: (v) => setState(() => _adaptive = v),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Salva'),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------- finestre comuni

/// Scelta di una o più playlist.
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
            child: const Text('Annulla'),
          ),
          if (multiple)
            FilledButton(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(chosen),
              child: const Text('Unisci'),
            ),
        ],
      ),
    );
  },
);

/// Confronto tra due playlist: in comune, solo nella prima, solo nella
/// seconda (per indirizzo o `tvg-id`, mai per nome).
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
            ? const Center(child: Text('Nessuna voce.'))
            : ListView.builder(
                itemCount: t.length,
                itemExtent: 36,
                itemBuilder: (_, i) => Text(t[i]),
              );
      }

      return AlertDialog(
        title: Text(
          c == null ? 'Confronto' : 'Confronto: ${c.a.name} e ${c.b.name}',
        ),
        content: SizedBox(
          width: 560,
          height: 440,
          child: snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : c == null
              ? const Text('Una delle due playlist non è caricata.')
              : DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      Text(
                        '${(c.similarity * 100).round()}% di somiglianza · '
                        '${(c.overlap * 100).round()}% della più piccola '
                        'è nell\'altra',
                      ),
                      TabBar(
                        tabs: [
                          Tab(text: 'In comune (${c.common.length})'),
                          Tab(text: 'Solo ${c.a.name} (${c.onlyA.length})'),
                          Tab(text: 'Solo ${c.b.name} (${c.onlyB.length})'),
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
            child: const Text('Chiudi'),
          ),
        ],
      );
    },
  ),
);

/// Appena caricata una playlist nuova: se è quasi uguale a una già
/// presente lo dice e chiede cosa fare. Restituisce `true` se l'utente
/// l'ha usata come nuova versione di quella (la nuova non esiste più).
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
      title: Text('Assomiglia a "${c.b.name}"'),
      content: SizedBox(
        width: 480,
        child: Text(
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
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop('compare'),
          child: const Text('Confronta'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('separate'),
          child: const Text('Separata'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('merge'),
          child: const Text('Mischia'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop('replace'),
          child: const Text('Nuova versione'),
        ),
      ],
    ),
  );
  if (!context.mounted) return false;
  switch (choice) {
    case 'replace':
      await library.replaceSource(c.b.id, newId);
      return true;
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

/// Come [formatEvery], ma arrotondato per gli intervalli imparati
/// (13 h 30 min → "circa 14 ore").
String formatAbout(Duration d) {
  if (d.inMinutes % 60 == 0 || d.inMinutes < 90) return formatEvery(d);
  if (d.inHours < 48) return 'circa ${(d.inMinutes / 60).round()} ore';
  return 'circa ${(d.inHours / 24).round()} giorni';
}

/// Riga "Aggiornamento automatico" di una sorgente, con l'adattivo.
String describeRefresh(PlaylistSource s, SourceStatus? st) {
  final every = s.refreshInterval;
  if (every == null) return 'manuale';
  final base = 'ogni ${formatEvery(every)}';
  if (s.kind != SourceKind.url || !s.adaptive) return base;
  final now = const AdaptiveRefresh().effective(every, st?.nextInterval);
  if (now == every) return '$base, adattivo';
  final why = now > every
      ? 'non cambia da ${st?.unchanged ?? 0} controlli'
      : 'cambia spesso';
  return '$base, adattivo: ora ogni ${formatAbout(now)} ($why)';
}

/// Prossimo controllo automatico previsto di una sorgente da link.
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
    return d.inDays == 1 ? 'giorno' : '${d.inDays} giorni';
  }
  if (d.inHours >= 1 && d.inMinutes % 60 == 0) {
    return d.inHours == 1 ? 'ora' : '${d.inHours} ore';
  }
  return '${d.inMinutes} minuti';
}
