// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';

/// Playlist derivate ("figlie") nell'interfaccia: albero del gestore,
/// creazione di una figlia, scheda "Famiglia" e scelta di cosa togliere
/// dalle figlie quando si elimina una madre.

/// Una riga dell'albero delle playlist.
typedef FamilyRow = ({
  PlaylistSource source,
  int depth,

  /// Nomi delle altre madri (una figlia con più madri compare sotto ognuna).
  List<String> alsoFrom,

  /// Prima volta che la playlist compare nell'albero.
  bool first,
});

/// Albero delle playlist: le figlie sotto ogni loro madre, rientrate,
/// ricorsivamente; l'ordine resta quello dell'elenco (= priorità).
List<FamilyRow> familyTree(
  List<PlaylistSource> sources,
  Map<String, Set<String>> parentsOf,
) {
  final byId = {for (final s in sources) s.id: s};
  final children = <String, List<PlaylistSource>>{};
  for (final s in sources) {
    for (final p in parentsOf[s.id] ?? const <String>{}) {
      if (byId.containsKey(p)) children.putIfAbsent(p, () => []).add(s);
    }
  }
  final rows = <FamilyRow>[];
  final seen = <String>{};
  void visit(PlaylistSource s, int depth, String? via, Set<String> path) {
    final others = [
      for (final p in parentsOf[s.id] ?? const <String>{})
        if (p != via)
          if (byId[p] case final o?) o.name,
    ];
    rows.add((
      source: s,
      depth: depth,
      alsoFrom: via == null ? const [] : others,
      first: seen.add(s.id),
    ));
    if (!path.add(s.id)) return; // difesa: niente cicli infiniti
    for (final c in children[s.id] ?? const <PlaylistSource>[]) {
      visit(c, depth + 1, s.id, {...path});
    }
  }

  for (final s in sources) {
    final parents = parentsOf[s.id] ?? const <String>{};
    if (parents.every((p) => !byId.containsKey(p))) visit(s, 0, null, {});
  }
  return rows;
}

/// Nome proposto per una figlia di [parents].
String defaultChildName(List<String> parents) => parents.isEmpty
    ? 'Nuova playlist'
    : parents.length == 1
    ? 'Copia di ${parents.single}'
    : 'Mix: ${parents.join(' + ')}';

/// Dialogo "Crea una figlia": nome, madri, canali nuovi per madre, segue o
/// copia ferma. Restituisce l'id della figlia creata.
Future<String?> showCreateChildDialog(
  BuildContext context,
  LibraryController library, {
  Set<String> parents = const {},
}) async {
  final out = await showDialog<_NewChild>(
    context: context,
    builder: (_) =>
        _CreateChildDialog(sources: library.sources, initial: parents),
  );
  if (out == null) return null;
  return library.createDerived(
    name: out.name,
    parents: out.parents,
    follow: out.follow,
  );
}

typedef _NewChild = ({String name, List<ParentLink> parents, bool follow});

class _CreateChildDialog extends StatefulWidget {
  const _CreateChildDialog({required this.sources, required this.initial});

  final List<PlaylistSource> sources;
  final Set<String> initial;

  @override
  State<_CreateChildDialog> createState() => _CreateChildDialogState();
}

class _CreateChildDialogState extends State<_CreateChildDialog> {
  late final Map<String, NewChannels> _chosen = {
    for (final id in widget.initial) id: NewChannels.include,
  };
  final _name = TextEditingController();
  var _follow = true;
  var _nameTouched = false;

  List<PlaylistSource> get _parents => [
    for (final s in widget.sources)
      if (_chosen.containsKey(s.id)) s,
  ];

  @override
  void initState() {
    super.initState();
    _name.text = defaultChildName([for (final p in _parents) p.name]);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _toggle(String id, bool on) => setState(() {
    on ? _chosen[id] = NewChannels.include : _chosen.remove(id);
    if (!_nameTouched) {
      _name.text = defaultChildName([for (final p in _parents) p.name]);
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = _chosen.isNotEmpty && _name.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Crea una figlia'),
      content: SizedBox(
        width: 520,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              'Una figlia è una copia logica di una o più playlist: la '
              'modifichi e la mischi come vuoi, gli originali restano '
              'intatti e puoi sempre tornare a loro.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('child-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nome'),
              onChanged: (_) => setState(() => _nameTouched = true),
            ),
            const SizedBox(height: 12),
            Text('Madri', style: theme.textTheme.titleSmall),
            for (final s in widget.sources) ...[
              CheckboxListTile(
                key: Key('child-parent-${s.id}'),
                value: _chosen.containsKey(s.id),
                title: Text(s.name),
                subtitle: s.kind == SourceKind.derived
                    ? const Text('playlist derivata')
                    : null,
                onChanged: (v) => _toggle(s.id, v ?? false),
              ),
              if (_chosen[s.id] case final policy?)
                Padding(
                  padding: const EdgeInsets.only(left: 56, bottom: 8),
                  child: _PolicyPicker(
                    key: Key('child-policy-${s.id}'),
                    value: policy,
                    onChanged: (v) => setState(() => _chosen[s.id] = v),
                  ),
                ),
            ],
            const Divider(),
            SwitchListTile(
              key: const Key('child-follow'),
              value: _follow,
              title: const Text('Segue le madri'),
              subtitle: Text(
                _follow
                    ? 'Le modifiche delle madri arrivano qui; le tue restano.'
                    : 'Copia ferma: si aggiorna solo quando lo chiedi.',
              ),
              onChanged: (v) => setState(() => _follow = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          key: const Key('child-create'),
          onPressed: ok
              ? () => Navigator.of(context).pop((
                  name: _name.text.trim(),
                  parents: [
                    for (final p in _parents)
                      ParentLink(p.id, newChannels: _chosen[p.id]!),
                  ],
                  follow: _follow,
                ))
              : null,
          child: const Text('Crea'),
        ),
      ],
    );
  }
}

/// Scelta di cosa fare dei canali nuovi di una madre.
class _PolicyPicker extends StatelessWidget {
  const _PolicyPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final NewChannels value;
  final ValueChanged<NewChannels> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<NewChannels>(
    initialValue: value,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Canali nuovi'),
    items: [
      for (final p in NewChannels.values)
        DropdownMenuItem(
          value: p,
          child: Text(p.label, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => v == null ? null : onChanged(v),
  );
}

/// Coppia di pulsanti "approva / ignora" per più voci insieme.
class _BulkButtons extends StatelessWidget {
  const _BulkButtons({
    required this.keyPrefix,
    required this.approveLabel,
    required this.ignoreLabel,
    required this.onApprove,
    required this.onIgnore,
  });

  final String keyPrefix;
  final String approveLabel;
  final String ignoreLabel;
  final VoidCallback onApprove;
  final VoidCallback onIgnore;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      TextButton.icon(
        key: Key('$keyPrefix-approve'),
        onPressed: onApprove,
        icon: const Icon(Icons.done_all),
        label: Text(approveLabel),
      ),
      TextButton.icon(
        key: Key('$keyPrefix-ignore'),
        onPressed: onIgnore,
        icon: const Icon(Icons.remove_done),
        label: Text(ignoreLabel),
      ),
    ],
  );
}

// ------------------------------------------------------------ eliminazione

/// Conferma l'eliminazione di [source]. Se ha figlie, chiede per ognuna
/// quali canali venuti da lei togliere (gli altri restano come copie
/// autonome). Restituisce `true` se ha eliminato.
Future<bool> confirmRemoveSource(
  BuildContext context,
  LibraryController library,
  PlaylistSource source,
) async {
  final entries = await library.entriesFromParent(source.id);
  if (!context.mounted) return false;
  final names = {for (final s in library.sources) s.id: s.name};
  final remove = await showDialog<Map<String, Set<int>>>(
    context: context,
    builder: (_) =>
        _RemoveDialog(source: source, entries: entries, names: names),
  );
  if (remove == null) return false;
  await library.removeSource(source.id, removeFromChildren: remove);
  return true;
}

class _RemoveDialog extends StatefulWidget {
  const _RemoveDialog({
    required this.source,
    required this.entries,
    required this.names,
  });

  final PlaylistSource source;
  final Map<String, List<({int index, String title})>> entries;
  final Map<String, String> names;

  @override
  State<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<_RemoveDialog> {
  /// Figlia → voci da togliere (le altre restano, autonome).
  late final Map<String, Set<int>> _remove = {
    for (final c in widget.entries.keys) c: <int>{},
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final children = widget.entries.entries.toList();
    return AlertDialog(
      title: Text('Eliminare "${widget.source.name}"?'),
      content: SizedBox(
        width: 520,
        child: ListView(
          shrinkWrap: true,
          children: [
            const Text(
              'Spariscono la playlist dall\'elenco e le tue scelte su di essa. '
              'Il file o il link originale non vengono toccati.',
            ),
            if (children.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Ha delle figlie: scegli quali canali venuti da lei togliere. '
                'Quelli non spuntati restano nella figlia come copia '
                'autonoma (non si aggiornano più).',
                style: theme.textTheme.bodyMedium,
              ),
            ],
            for (final MapEntry(key: child, value: list) in children) ...[
              const SizedBox(height: 12),
              Text(
                '${widget.names[child] ?? child} · ${list.length} canali',
                style: theme.textTheme.titleSmall,
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    key: Key('remove-all-$child'),
                    onPressed: () => setState(
                      () => _remove[child] = {for (final e in list) e.index},
                    ),
                    child: const Text('Togli tutti'),
                  ),
                  TextButton(
                    key: Key('keep-all-$child'),
                    onPressed: () => setState(() => _remove[child] = {}),
                    child: const Text('Tieni tutti'),
                  ),
                ],
              ),
              for (final e in list)
                CheckboxListTile(
                  key: Key('remove-$child-${e.index}'),
                  dense: true,
                  value: _remove[child]!.contains(e.index),
                  title: Text(e.title),
                  subtitle: Text(
                    _remove[child]!.contains(e.index) ? 'da togliere' : 'resta',
                  ),
                  onChanged: (v) => setState(
                    () => v == true
                        ? _remove[child]!.add(e.index)
                        : _remove[child]!.remove(e.index),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          key: const Key('remove-confirm'),
          onPressed: () => Navigator.of(context).pop({
            for (final MapEntry(:key, :value) in _remove.entries)
              if (value.isNotEmpty) key: value,
          }),
          child: const Text('Elimina'),
        ),
      ],
    );
  }
}

// --------------------------------------------------------- scheda Famiglia

/// Scheda "Famiglia": madri e figlie di una playlist; per una figlia anche
/// segue/ferma, aggiornamento dalle madri, canali da approvare, sparite e
/// conflitti.
class FamilyView extends StatelessWidget {
  const FamilyView({super.key, required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final theme = Theme.of(context);
      final names = {for (final s in library.sources) s.id: s.name};
      final info = library.family[source.id];
      final children = [
        for (final s in library.sources)
          if (library.parentsOf[s.id]?.contains(source.id) ?? false) s,
      ];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (info != null) ..._derived(context, theme, info, names),
          Text('Figlie', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          if (children.isEmpty)
            const Text(
              'Nessuna figlia. Una figlia è una copia logica da modificare e '
              'mischiare a piacere, senza toccare questa playlist.',
            ),
          for (final c in children)
            ListTile(
              leading: const Icon(Icons.subdirectory_arrow_right),
              title: Text(c.name),
              subtitle: Text(
                '${library.family[c.id]?.fromParent[source.id] ?? 0} canali '
                'da qui',
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const Key('create-child'),
              onPressed: () =>
                  showCreateChildDialog(context, library, parents: {source.id}),
              icon: const Icon(Icons.account_tree_outlined),
              label: const Text('Crea una figlia'),
            ),
          ),
        ],
      );
    },
  );

  List<Widget> _derived(
    BuildContext context,
    ThemeData theme,
    DerivedSummary info,
    Map<String, String> names,
  ) => [
    Text('Madri', style: theme.textTheme.titleMedium),
    const SizedBox(height: 4),
    if (info.parents.isEmpty)
      const Text('Nessuna madre: tutti i canali sono copie autonome.'),
    for (final p in info.parents)
      ListTile(
        leading: const Icon(Icons.north_west),
        title: Text(names[p.parentId] ?? p.parentId),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${info.fromParent[p.parentId] ?? 0} canali da qui'),
            _PolicyPicker(
              key: Key('policy-${p.parentId}'),
              value: p.newChannels,
              onChanged: (v) => library.updateDerived(
                source.id,
                parents: [
                  for (final x in info.parents)
                    x.parentId == p.parentId
                        ? ParentLink(x.parentId, newChannels: v)
                        : x,
                ],
              ),
            ),
          ],
        ),
        trailing: IconButton(
          key: Key('detach-${p.parentId}'),
          tooltip: 'Stacca questa madre (i suoi canali restano, autonomi)',
          icon: const Icon(Icons.link_off),
          onPressed: () => library.updateDerived(
            source.id,
            parents: [
              for (final x in info.parents)
                if (x.parentId != p.parentId) x,
            ],
          ),
        ),
      ),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          key: const Key('add-parent'),
          onPressed: () => _addParent(context, info),
          icon: const Icon(Icons.add_link),
          label: const Text('Aggiungi madre'),
        ),
        FilledButton.tonalIcon(
          key: const Key('pull-parents'),
          onPressed: library.loading
              ? null
              : () => library.refreshNow(sourceId: source.id),
          icon: const Icon(Icons.download_outlined),
          label: const Text('Aggiorna dalle madri ora'),
        ),
      ],
    ),
    SwitchListTile(
      key: const Key('follow-parents'),
      value: info.follow,
      title: const Text('Segue le madri'),
      subtitle: Text(
        info.follow
            ? 'Le modifiche delle madri arrivano qui; le tue restano.'
            : 'Copia ferma: si aggiorna solo con "Aggiorna dalle madri ora".',
      ),
      onChanged: (v) => library.updateDerived(source.id, follow: v),
    ),
    Text(
      '${info.entries} canali'
      '${info.autonomous > 0 ? ' · ${info.autonomous} autonomi' : ''}',
    ),
    if (info.pending.isNotEmpty) ...[
      const SizedBox(height: 16),
      Text(
        'Da approvare (${info.pending.length})',
        style: theme.textTheme.titleMedium,
      ),
      const Text('Scegli tu quali canali entrano: uno per uno o a gruppi.'),
      _BulkButtons(
        keyPrefix: 'pending-all',
        approveLabel: 'Approva tutti',
        ignoreLabel: 'Ignora tutti',
        onApprove: () => library.resolvePending(source.id, {
          for (var i = 0; i < info.pending.length; i++) i,
        }, approve: true),
        onIgnore: () => library.resolvePending(source.id, {
          for (var i = 0; i < info.pending.length; i++) i,
        }, approve: false),
      ),
      for (final MapEntry(key: group, value: items) in _byGroup(
        info.pending,
      ).entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${group ?? 'Senza gruppo'} (${items.length})',
            style: theme.textTheme.titleSmall,
          ),
        ),
        _BulkButtons(
          keyPrefix: 'pending-group-${group ?? ''}',
          approveLabel: 'Approva il gruppo',
          ignoreLabel: 'Ignora il gruppo',
          onApprove: () => library.resolvePending(source.id, {
            for (final (i, _) in items) i,
          }, approve: true),
          onIgnore: () => library.resolvePending(source.id, {
            for (final (i, _) in items) i,
          }, approve: false),
        ),
        for (final (i, p) in items)
          ListTile(
            title: Text(p.title),
            subtitle: Text('da ${names[p.parentId] ?? p.parentId}'),
            trailing: Wrap(
              children: [
                IconButton(
                  key: Key('approve-$i'),
                  tooltip: 'Aggiungi "${p.title}" alla figlia',
                  icon: const Icon(Icons.check),
                  onPressed: () =>
                      library.resolvePending(source.id, {i}, approve: true),
                ),
                IconButton(
                  key: Key('ignore-$i'),
                  tooltip: 'Ignora "${p.title}"',
                  icon: const Icon(Icons.close),
                  onPressed: () =>
                      library.resolvePending(source.id, {i}, approve: false),
                ),
              ],
            ),
          ),
      ],
    ],
    if (info.missing.isNotEmpty) ...[
      const SizedBox(height: 16),
      Text(
        'Spariti dalle madri (${info.missing.length})',
        style: theme.textTheme.titleMedium,
      ),
      const Text('Restano qui finché non li togli tu.'),
      for (final t in info.missing)
        ListTile(
          dense: true,
          leading: const Icon(Icons.help_outline),
          title: Text(t),
        ),
    ],
    if (info.conflicts.isNotEmpty) ...[
      const SizedBox(height: 16),
      Text(
        'Modificati da te e dalla madre (${info.conflicts.length})',
        style: theme.textTheme.titleMedium,
      ),
      const Text(
        'Per ora vale la tua modifica; puoi prendere quella della madre.',
      ),
      for (final c in info.conflicts)
        ListTile(
          dense: true,
          leading: const Icon(Icons.call_merge),
          title: Text(c.title),
          subtitle: Text(c.fields.join(', ')),
          trailing: TextButton(
            key: Key('take-parent-${c.index}'),
            onPressed: () => library.takeParentValues(source.id, c.index),
            child: const Text('Usa la madre'),
          ),
        ),
    ],
    const Divider(height: 32),
  ];

  /// Voci in attesa per gruppo (con il loro indice), nell'ordine.
  static Map<
    String?,
    List<(int, ({String parentId, String title, String? group}))>
  >
  _byGroup(List<({String parentId, String title, String? group})> pending) {
    final out =
        <
          String?,
          List<(int, ({String parentId, String title, String? group}))>
        >{};
    for (final (i, p) in pending.indexed) {
      out.putIfAbsent(p.group, () => []).add((i, p));
    }
    return out;
  }

  Future<void> _addParent(BuildContext context, DerivedSummary info) async {
    final candidates = <PlaylistSource>[];
    for (final s in library.sources) {
      if (s.id == source.id || info.parentIds.contains(s.id)) continue;
      if (await library.canAddParent(source.id, s.id)) candidates.add(s);
    }
    if (!context.mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Aggiungi madre'),
        children: [
          if (candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Nessuna playlist disponibile.'),
            ),
          for (final s in candidates)
            SimpleDialogOption(
              key: Key('pick-parent-${s.id}'),
              onPressed: () => Navigator.of(context).pop(s.id),
              child: Text(s.name),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await library.updateDerived(
      source.id,
      parents: [...info.parents, ParentLink(picked)],
    );
  }
}
