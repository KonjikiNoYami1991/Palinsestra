// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';

/// Derived playlists ("children") in the interface: tree of the manager,
/// creating a child, "Family" tab and choice of what to remove from the
/// children when a parent is deleted.

/// A row of the playlist tree.
typedef FamilyRow = ({
  PlaylistSource source,
  int depth,

  /// Names of the other parents (a child with several parents appears under
  /// each).
  List<String> alsoFrom,

  /// First time the playlist appears in the tree.
  bool first,
});

/// Playlist tree: children under each of their parents, indented, recursively;
/// the order stays that of the list (= priority).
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
    if (!path.add(s.id)) return; // defence: no endless loops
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

/// Suggested name for a child of [parents].
String defaultChildName(List<String> parents) => parents.isEmpty
    ? tr('New playlist', 'Nuova playlist')
    : parents.length == 1
    ? tr('Copy of ${parents.single}', 'Copia di ${parents.single}')
    : tr('Mix: ${parents.join(' + ')}', 'Mix: ${parents.join(' + ')}');

/// "Create a child" dialog: name, parents, new channels per parent, following
/// or frozen copy. Returns the id of the child created.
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
      title: Text(tr('Create a child', 'Crea una figlia')),
      content: SizedBox(
        width: 520,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              tr(
                'A child is a logical copy of one or more playlists: you edit '
                    'and mix it as you like, the originals stay intact and you can '
                    'always go back to them.',
                'Una figlia è una copia logica di una o più playlist: la '
                    'modifichi e la mischi come vuoi, gli originali restano '
                    'intatti e puoi sempre tornare a loro.',
              ),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('child-name'),
              controller: _name,
              decoration: InputDecoration(labelText: tr('Name', 'Nome')),
              onChanged: (_) => setState(() => _nameTouched = true),
            ),
            const SizedBox(height: 12),
            Text(tr('Parents', 'Madri'), style: theme.textTheme.titleSmall),
            for (final s in widget.sources) ...[
              CheckboxListTile(
                key: Key('child-parent-${s.id}'),
                value: _chosen.containsKey(s.id),
                title: Text(s.name),
                subtitle: s.kind == SourceKind.derived
                    ? Text(tr('derived playlist', 'playlist derivata'))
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
              title: Text(tr('Follow the parents', 'Segue le madri')),
              subtitle: Text(
                _follow
                    ? tr(
                        'The changes of the parents arrive here; yours stay.',
                        'Le modifiche delle madri arrivano qui; le tue restano.',
                      )
                    : tr(
                        'Frozen copy: it updates only when you ask.',
                        'Copia ferma: si aggiorna solo quando lo chiedi.',
                      ),
              ),
              onChanged: (v) => setState(() => _follow = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Cancel', 'Annulla')),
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
          child: Text(tr('Create', 'Crea')),
        ),
      ],
    );
  }
}

/// Choice of what to do with a parent's new channels.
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
    decoration: InputDecoration(labelText: tr('New channels', 'Canali nuovi')),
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

/// Pair of "approve / ignore" buttons for several entries at once.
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

// ---------------------------------------------------------------- deletion

/// Confirms the deletion of [source]. If it has children, it asks for each
/// which channels that came from it to remove (the others stay as independent
/// copies). Returns `true` if it deleted.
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
  /// Child → entries to remove (the others stay, independent).
  late final Map<String, Set<int>> _remove = {
    for (final c in widget.entries.keys) c: <int>{},
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final children = widget.entries.entries.toList();
    return AlertDialog(
      title: Text(
        tr(
          'Delete “${widget.source.name}”?',
          'Eliminare "${widget.source.name}"?',
        ),
      ),
      content: SizedBox(
        width: 520,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              tr(
                'The playlist disappears from the list, with the choices you made '
                    'about it. The original file or link is not touched.',
                'Spariscono la playlist dall\'elenco e le tue scelte su di essa. '
                    'Il file o il link originale non vengono toccati.',
              ),
            ),
            if (children.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                tr(
                  'It has children: choose which channels that came from it to remove. '
                      'Those not ticked stay in the child as an independent copy (they '
                      'no longer update).',
                  'Ha delle figlie: scegli quali canali venuti da lei togliere. '
                      'Quelli non spuntati restano nella figlia come copia '
                      'autonoma (non si aggiornano più).',
                ),
                style: theme.textTheme.bodyMedium,
              ),
            ],
            for (final MapEntry(key: child, value: list) in children) ...[
              const SizedBox(height: 12),
              Text(
                tr(
                  '${widget.names[child] ?? child} · ${list.length} channels',
                  '${widget.names[child] ?? child} · ${list.length} canali',
                ),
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
                    child: Text(tr('Remove all', 'Togli tutti')),
                  ),
                  TextButton(
                    key: Key('keep-all-$child'),
                    onPressed: () => setState(() => _remove[child] = {}),
                    child: Text(tr('Keep all', 'Tieni tutti')),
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
                    _remove[child]!.contains(e.index)
                        ? tr('to be removed', 'da togliere')
                        : tr('stays', 'resta'),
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
          child: Text(tr('Cancel', 'Annulla')),
        ),
        FilledButton(
          key: const Key('remove-confirm'),
          onPressed: () => Navigator.of(context).pop({
            for (final MapEntry(:key, :value) in _remove.entries)
              if (value.isNotEmpty) key: value,
          }),
          child: Text(tr('Delete', 'Elimina')),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------- Family tab

/// "Family" tab: parents and children of a playlist; for a child also
/// following/frozen, update from the parents, channels to approve, missing ones
/// and conflicts.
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
          Text(tr('Children', 'Figlie'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          if (children.isEmpty)
            Text(
              tr(
                'No children. A child is a logical copy to edit and mix as you '
                    'like, without touching this playlist.',
                'Nessuna figlia. Una figlia è una copia logica da modificare e '
                    'mischiare a piacere, senza toccare questa playlist.',
              ),
            ),
          for (final c in children)
            ListTile(
              leading: const Icon(Icons.subdirectory_arrow_right),
              title: Text(c.name),
              subtitle: Text(
                tr(
                  '${library.family[c.id]?.fromParent[source.id] ?? 0} channels '
                      'from here',
                  '${library.family[c.id]?.fromParent[source.id] ?? 0} canali '
                      'da qui',
                ),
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
              label: Text(tr('Create a child', 'Crea una figlia')),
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
    Text(tr('Parents', 'Madri'), style: theme.textTheme.titleMedium),
    const SizedBox(height: 4),
    if (info.parents.isEmpty)
      Text(
        tr(
          'No parents: all the channels are independent copies.',
          'Nessuna madre: tutti i canali sono copie autonome.',
        ),
      ),
    for (final p in info.parents)
      ListTile(
        leading: const Icon(Icons.north_west),
        title: Text(names[p.parentId] ?? p.parentId),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                '${info.fromParent[p.parentId] ?? 0} channels from here',
                '${info.fromParent[p.parentId] ?? 0} canali da qui',
              ),
            ),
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
          tooltip: tr(
            'Detach this parent (its channels stay, independent)',
            'Stacca questa madre (i suoi canali restano, autonomi)',
          ),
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
          label: Text(tr('Add parent', 'Aggiungi madre')),
        ),
        FilledButton.tonalIcon(
          key: const Key('pull-parents'),
          onPressed: library.loading
              ? null
              : () => library.refreshNow(sourceId: source.id),
          icon: const Icon(Icons.download_outlined),
          label: Text(
            tr('Update from the parents now', 'Aggiorna dalle madri ora'),
          ),
        ),
      ],
    ),
    SwitchListTile(
      key: const Key('follow-parents'),
      value: info.follow,
      title: Text(tr('Follow the parents', 'Segue le madri')),
      subtitle: Text(
        info.follow
            ? tr(
                'The changes of the parents arrive here; yours stay.',
                'Le modifiche delle madri arrivano qui; le tue restano.',
              )
            : tr(
                'Frozen copy: it updates only with “Update from the parents now”.',
                'Copia ferma: si aggiorna solo con "Aggiorna dalle madri ora".',
              ),
      ),
      onChanged: (v) => library.updateDerived(source.id, follow: v),
    ),
    Text(
      tr(
        '${info.entries} channels${info.autonomous > 0 ? ' · ${info.autonomous} independent' : ''}',
        '${info.entries} canali'
            '${info.autonomous > 0 ? ' · ${info.autonomous} autonomi' : ''}',
      ),
    ),
    if (info.pending.isNotEmpty) ...[
      const SizedBox(height: 16),
      Text(
        tr(
          'To be approved (${info.pending.length})',
          'Da approvare (${info.pending.length})',
        ),
        style: theme.textTheme.titleMedium,
      ),
      Text(
        tr(
          'You choose which channels get in: one by one or by group.',
          'Scegli tu quali canali entrano: uno per uno o a gruppi.',
        ),
      ),
      _BulkButtons(
        keyPrefix: 'pending-all',
        approveLabel: tr('Approve all', 'Approva tutti'),
        ignoreLabel: tr('Ignore all', 'Ignora tutti'),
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
            '${group ?? tr('No group', 'Senza gruppo')} (${items.length})',
            style: theme.textTheme.titleSmall,
          ),
        ),
        _BulkButtons(
          keyPrefix: 'pending-group-${group ?? ''}',
          approveLabel: tr('Approve the group', 'Approva il gruppo'),
          ignoreLabel: tr('Ignore the group', 'Ignora il gruppo'),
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
            subtitle: Text(
              tr(
                'from ${names[p.parentId] ?? p.parentId}',
                'da ${names[p.parentId] ?? p.parentId}',
              ),
            ),
            trailing: Wrap(
              children: [
                IconButton(
                  key: Key('approve-$i'),
                  tooltip: tr(
                    'Add “${p.title}” to the child',
                    'Aggiungi "${p.title}" alla figlia',
                  ),
                  icon: const Icon(Icons.check),
                  onPressed: () =>
                      library.resolvePending(source.id, {i}, approve: true),
                ),
                IconButton(
                  key: Key('ignore-$i'),
                  tooltip: tr('Ignore “${p.title}”', 'Ignora "${p.title}"'),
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
        tr(
          'Gone from the parents (${info.missing.length})',
          'Spariti dalle madri (${info.missing.length})',
        ),
        style: theme.textTheme.titleMedium,
      ),
      Text(
        tr(
          'They stay here until you remove them.',
          'Restano qui finché non li togli tu.',
        ),
      ),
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
        tr(
          'Changed by you and by the parent (${info.conflicts.length})',
          'Modificati da te e dalla madre (${info.conflicts.length})',
        ),
        style: theme.textTheme.titleMedium,
      ),
      Text(
        tr(
          'For now your change applies; you can take the parent\'s one.',
          'Per ora vale la tua modifica; puoi prendere quella della madre.',
        ),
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
            child: Text(tr('Use the parent', 'Usa la madre')),
          ),
        ),
    ],
    const Divider(height: 32),
  ];

  /// Pending entries by group (with their index), in order.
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
        title: Text(tr('Add parent', 'Aggiungi madre')),
        children: [
          if (candidates.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr('No playlists available.', 'Nessuna playlist disponibile.'),
              ),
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
