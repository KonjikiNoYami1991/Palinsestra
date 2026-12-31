// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'touch_scope.dart';

/// Choice of groups and channels to import from an already loaded playlist.
///
/// With [isNew] the playlist has just been added ("pending"): cancelling
/// removes it. Returns `true` if the user confirmed.
Future<bool> showImportChoice(
  BuildContext context,
  LibraryController library,
  String sourceId, {
  bool isNew = false,
}) async {
  final preview = await library.importPreview(sourceId);
  final current = await library.sourceFilter(sourceId);
  if (!context.mounted) return false;
  if (preview == null) {
    final error =
        library.errors[sourceId] ??
        tr('playlist not available', 'playlist non disponibile');
    if (isNew) await library.removeSource(sourceId);
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The playlist cannot be read: $error',
              'Impossibile leggere la playlist: $error',
            ),
          ),
        ),
      );
    }
    return false;
  }
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ImportChoiceDialog(
      preview: preview,
      initial: current.isPending ? SourceFilter.none : current,
      isNew: isNew,
      onConfirm: (f) => library.applyImportChoice(sourceId, f),
    ),
  );
  if (ok != true && isNew) await library.removeSource(sourceId);
  return ok == true;
}

/// Window with the playlist tree: groups and entries to tick, with their state
/// relative to the library (new, already present, similar).
class ImportChoiceDialog extends StatefulWidget {
  const ImportChoiceDialog({
    super.key,
    required this.preview,
    required this.onConfirm,
    this.initial = SourceFilter.none,
    this.isNew = false,
  });

  final ImportPreview preview;
  final SourceFilter initial;
  final bool isNew;
  final Future<void> Function(SourceFilter filter) onConfirm;

  @override
  State<ImportChoiceDialog> createState() => _ImportChoiceDialogState();
}

/// Row of the list: a group ([item] null) or an entry of [group].
typedef _Row = ({int depth, ImportGroup group, ImportItem? item, String path});

class _ImportChoiceDialogState extends State<ImportChoiceDialog> {
  late final _sel = ImportSelection(widget.preview, widget.initial);
  late NewGroupPolicy _newGroups = widget.initial.newGroups;
  final _expanded = <String>{};
  final _query = TextEditingController();
  bool _busy = false;

  /// Search channels instead of groups.
  bool _findChannels = false;

  /// Last row ticked: choosing a range starts from here.
  Object? _anchor;
  bool _anchorOn = true;

  /// The list is rebuilt only if what it shows changes, not at every tick: it
  /// can have a hundred thousand entries.
  List<_Row>? _cache;

  ImportPreview get _p => widget.preview;

  bool get _searching => _query.text.trim().isNotEmpty;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------- choice

  static Object _idOf(_Row r) => r.item?.key ?? r.group.pathKey;

  bool? _stateOf(_Row r) => switch (r.item) {
    final i? => _sel.includes(i, r.group),
    _ => _sel.stateOf(r.group),
  };

  void _apply(PickAction action, Iterable<_Row> rows) => setState(() {
    final (groups, items) = _targets(rows);
    _sel.apply(action, groups: groups, items: items);
  });

  static (Set<String>, Set<VariantKey>) _targets(Iterable<_Row> rows) => (
    {
      for (final r in rows)
        if (r.item == null) r.group.pathKey,
    },
    {for (final r in rows) ?r.item?.key},
  );

  /// Everything in the list: the search results or the playlist.
  void _applyListed(PickAction action) => _searching
      ? _apply(action, _rows)
      : setState(() => _sel.apply(action, groups: const {''}));

  void _only(Iterable<_Row> rows) => setState(() {
    final (groups, items) = _targets(rows);
    _sel.only(groups: groups, items: items);
  });

  void _toggle(_Row r) {
    final on = _stateOf(r) != true;
    if (HardwareKeyboard.instance.isShiftPressed && _anchorIndex >= 0) {
      _applyRange(r);
      return;
    }
    _anchor = _idOf(r);
    _anchorOn = on;
    _apply(on ? PickAction.include : PickAction.exclude, [r]);
  }

  int get _anchorIndex =>
      _anchor == null ? -1 : _rows.indexWhere((r) => _idOf(r) == _anchor);

  /// From the last ticked row up to [r], with the same choice.
  void _applyRange(_Row r) {
    final rows = _rows;
    final id = _idOf(r);
    final a = _anchorIndex, b = rows.indexWhere((x) => _idOf(x) == id);
    if (a < 0 || b < 0) return;
    _apply(
      _anchorOn ? PickAction.include : PickAction.exclude,
      rows.sublist(a < b ? a : b, (a < b ? b : a) + 1),
    );
  }

  void _skipPresent(bool skip) => setState(
    () => _sel.apply(
      skip ? PickAction.exclude : PickAction.include,
      items: _p.presentKeys,
    ),
  );

  Future<void> _confirm() async {
    setState(() => _busy = true);
    await widget.onConfirm(_sel.filter(newGroups: _newGroups));
    if (mounted) Navigator.of(context).pop(true);
  }

  // --------------------------------------------------------------- view

  List<_Row> get _rows => _cache ??= _searching ? _found() : _tree();

  List<_Row> _tree() {
    final rows = <_Row>[];
    void visit(ImportGroup g, int depth) {
      for (final c in g.groups) {
        rows.add((depth: depth, group: c, item: null, path: c.name));
        if (_expanded.contains(c.pathKey)) visit(c, depth + 1);
      }
      for (final i in g.items) {
        rows.add((depth: depth, group: g, item: i, path: ''));
      }
    }

    visit(_p.root, 0);
    return rows;
  }

  /// Groups (or channels) that contain all the words searched. Groups are
  /// searched in the whole path: "italia sport" finds `Italia › Sport`.
  List<_Row> _found() {
    const norm = NameNormalizer();
    final words = norm.fold(_query.text).trim().split(RegExp(r'\s+'));
    bool matches(String s) => words.every(norm.fold(s).contains);
    final rows = <_Row>[];
    void visit(ImportGroup g, String path) {
      if (_findChannels) {
        for (final i in g.items) {
          if (matches(i.title)) {
            rows.add((depth: 0, group: g, item: i, path: path));
          }
        }
      }
      for (final c in g.groups) {
        final full = path.isEmpty ? c.name : '$path › ${c.name}';
        if (!_findChannels && matches(full)) {
          rows.add((depth: 0, group: c, item: null, path: full));
        }
        visit(c, full);
      }
    }

    visit(_p.root, '');
    return rows;
  }

  void _relist(VoidCallback change) => setState(() {
    change();
    _cache = null;
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _rows;
    return AlertDialog(
      title: Text(
        widget.isNew
            ? tr('What to import', 'Cosa importare')
            : tr('Groups and channels', 'Gruppi e canali'),
      ),
      content: SizedBox(
        width: 720,
        height: 620,
        // Low window (phone, enlarged text): search and buttons scroll with the
        // list, otherwise they stay fixed at the top.
        child: LayoutBuilder(
          builder: (context, box) {
            final fixed =
                box.maxHeight >= MediaQuery.textScalerOf(context).scale(460) &&
                box.maxWidth >= 480;
            final header = _header(theme, rows);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (fixed) header,
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      if (!fixed) SliverToBoxAdapter(child: header),
                      if (rows.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              tr(
                                'Nothing with these words.',
                                'Niente con queste parole.',
                              ),
                            ),
                          ),
                        )
                      else
                        SliverFixedExtentList.builder(
                          itemCount: rows.length,
                          itemExtent: TouchScope.of(context) ? 56 : 48,
                          itemBuilder: (context, i) => switch (rows[i].item) {
                            final it? => _itemRow(rows[i], it),
                            _ => _groupRow(rows[i]),
                          },
                        ),
                    ],
                  ),
                ),
                const Divider(),
                _newGroupsChoice(),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(
            widget.isNew
                ? tr('Do not import', 'Non importare')
                : tr('Cancel', 'Annulla'),
          ),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          child: Text(
            tr('Import ${_sel.selectedCount}', 'Importa ${_sel.selectedCount}'),
          ),
        ),
      ],
    );
  }

  Widget _newGroupsChoice() => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        tr('New groups in the updates:', 'Gruppi nuovi negli aggiornamenti:'),
      ),
      SegmentedButton<NewGroupPolicy>(
        segments: [
          ButtonSegment(
            value: NewGroupPolicy.include,
            label: Text(tr('Import', 'Importa')),
          ),
          ButtonSegment(
            value: NewGroupPolicy.exclude,
            label: Text(tr('Ignore', 'Ignora')),
          ),
        ],
        selected: {_newGroups},
        onSelectionChanged: (s) => setState(() => _newGroups = s.first),
      ),
    ],
  );

  late final _present = _p.count(ImportStatus.present);
  late final _similar = _p.count(ImportStatus.similar);
  late final _fresh = _p.count(ImportStatus.fresh);

  Widget _header(ThemeData theme, List<_Row> rows) {
    final skipping =
        _present > 0 &&
        !_p.root.allGroups
            .followedBy([_p.root])
            .any(
              (g) => g.items.any(
                (i) => i.status == ImportStatus.present && _sel.includes(i, g),
              ),
            );
    final n = rows.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            '$_fresh new · $_present already present · $_similar similar (same '
                'name, to be checked)',
            '$_fresh nuove · $_present già presenti · $_similar simili '
                '(stesso nome, da verificare)',
          ),
          style: theme.textTheme.bodyMedium,
        ),
        if (_present > 0)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: skipping,
            onChanged: (v) => _skipPresent(v ?? false),
            title: Text(
              tr(
                'Skip the channels already present',
                'Salta i canali già presenti',
              ),
            ),
            subtitle: Text(
              tr(
                'Same address or same tvg-id as a channel you already have',
                'Stesso indirizzo o stesso tvg-id di un canale che hai già',
              ),
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('import-search'),
          controller: _query,
          decoration: InputDecoration(
            hintText: _findChannels
                ? tr('Search among the channels', 'Cerca tra i canali')
                : tr(
                    'Search among the groups (e.g. italy sport)',
                    'Cerca tra i gruppi (es. italia sport)',
                  ),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searching
                ? IconButton(
                    tooltip: tr('Clear the search', 'Svuota la ricerca'),
                    onPressed: () => _relist(_query.clear),
                    icon: const Icon(Icons.close),
                  )
                : null,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => _relist(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(tr('Groups', 'Gruppi')),
                ),
                const ButtonSegment(value: true, label: Text('Canali')),
              ],
              selected: {_findChannels},
              onSelectionChanged: (s) => _relist(() => _findChannels = s.first),
            ),
            if (_searching)
              FilledButton.tonal(
                key: const Key('import-only'),
                onPressed: n == 0 ? null : () => _only(rows),
                child: Text(tr('Only these $n', 'Solo questi $n')),
              ),
            OutlinedButton(
              key: const Key('import-all'),
              onPressed: n == 0 ? null : () => _applyListed(PickAction.include),
              child: Text(
                _searching
                    ? tr('Add these', 'Aggiungi questi')
                    : tr('All', 'Tutti'),
              ),
            ),
            OutlinedButton(
              key: const Key('import-none'),
              onPressed: n == 0 ? null : () => _applyListed(PickAction.exclude),
              child: Text(
                _searching
                    ? tr('Remove these', 'Togli questi')
                    : tr('None', 'Nessuno'),
              ),
            ),
            OutlinedButton(
              key: const Key('import-invert'),
              onPressed: n == 0 ? null : () => _applyListed(PickAction.invert),
              child: Text(tr('Invert', 'Inverti')),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            tr(
              'For a range: tick the first, then Shift+click on the last (or '
                  'the menu on the right).',
              'Per un intervallo: spunta il primo, poi Maiusc+clic sull\'ultimo '
                  '(o il menù a destra).',
            ),
            style: theme.textTheme.bodySmall,
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _rowMenu(_Row r, String name) => PopupMenuButton<VoidCallback>(
    tooltip: tr('Quick choices for $name', 'Scelte rapide per $name'),
    icon: const Icon(Icons.more_vert, size: 18),
    onSelected: (f) => f(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () => _only([r]),
        child: Text(
          r.item == null
              ? tr('Only this group', 'Solo questo gruppo')
              : tr('Only this channel', 'Solo questo canale'),
        ),
      ),
      PopupMenuItem(
        enabled: _anchorIndex >= 0,
        value: () => _applyRange(r),
        child: Text(
          _anchorOn
              ? tr(
                  'Add from the last ticked up to here',
                  'Aggiungi dall\'ultimo spuntato fino a qui',
                )
              : tr(
                  'Remove from the last removed up to here',
                  'Togli dall\'ultimo tolto fino a qui',
                ),
        ),
      ),
      if (r.item == null && r.group.groups.isNotEmpty)
        PopupMenuItem(
          value: () => _relist(() {
            _query.clear();
            // The whole branch, with what contains it if one came from the
            // search.
            final parts = r.group.pathKey.split(GroupNode.pathKeySeparator);
            for (var i = 1; i <= parts.length; i++) {
              _expanded.add(parts.take(i).join(GroupNode.pathKeySeparator));
            }
            _expanded.addAll(r.group.allGroups.map((g) => g.pathKey));
          }),
          child: Text(tr('Open the whole branch', 'Apri tutto il ramo')),
        ),
    ],
  );

  Widget _groupRow(_Row r) {
    final g = r.group;
    final open = _expanded.contains(g.pathKey);
    final on = _sel.selectedOf(g), total = _sel.totalOf(g);
    return Padding(
      padding: EdgeInsets.only(left: r.depth * 24.0),
      child: Row(
        children: [
          if (!_searching)
            IconButton(
              tooltip: open ? tr('Close', 'Chiudi') : tr('Open', 'Apri'),
              icon: Icon(open ? Icons.expand_more : Icons.chevron_right),
              onPressed: () => _relist(
                () => open
                    ? _expanded.remove(g.pathKey)
                    : _expanded.add(g.pathKey),
              ),
            ),
          Checkbox(
            tristate: true,
            value: _sel.stateOf(g),
            semanticLabel: r.path,
            onChanged: (_) => _toggle(r),
          ),
          const Icon(Icons.folder_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(r.path, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(
            on == total || on == 0
                ? '$total'
                : tr('$on of $total', '$on di $total'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          _rowMenu(r, g.name),
        ],
      ),
    );
  }

  Widget _itemRow(_Row r, ImportItem it) {
    final theme = Theme.of(context);
    final (label, color) = switch (it.status) {
      // In the results one needs to know where the channel comes from.
      ImportStatus.fresh => (r.path.isEmpty ? null : r.path, null),
      ImportStatus.present => (
        tr('already present', 'già presente'),
        theme.colorScheme.tertiary,
      ),
      ImportStatus.similar => (
        tr(
          'similar to ${it.match?.name ?? '?'}',
          'simile a ${it.match?.name ?? '?'}',
        ),
        theme.colorScheme.secondary,
      ),
    };
    return Padding(
      padding: EdgeInsets.only(left: _searching ? 0 : r.depth * 24.0 + 40),
      child: Row(
        children: [
          Checkbox(
            value: _sel.includes(it, r.group),
            semanticLabel: it.title,
            onChanged: (_) => _toggle(r),
          ),
          Expanded(
            child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (label != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          _rowMenu(r, it.title),
        ],
      ),
    );
  }
}
