// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'touch_scope.dart';

/// Playlists whose window is on its way: a huge one takes seconds.
final _opening = <String>{};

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
  if (!_opening.add(sourceId)) return false;
  final ImportPreview? found;
  final SourceFilter current;
  try {
    found = await library.importPreview(sourceId);
    current = await library.sourceFilter(sourceId);
  } finally {
    _opening.remove(sourceId);
  }
  if (!context.mounted) return false;
  final preview = found;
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
      initial: current,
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

class _ImportChoiceDialogState extends State<ImportChoiceDialog> {
  late final _choice = ImportChoice(widget.preview, widget.initial);
  final _query = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Search channels instead of groups.
  bool _findChannels = false;

  /// Last row ticked: choosing a range starts from here.
  Object? _anchor;
  bool _anchorOn = true;

  ImportPreview get _p => widget.preview;

  ImportSelection get _sel => _choice.selection;

  List<ImportRow> get _rows => _choice.rows;

  bool get _searching => _choice.searching;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------- choice

  static Object _idOf(ImportRow r) => r.item?.key ?? r.group.pathKey;

  void _apply(PickAction action, Iterable<ImportRow> rows) =>
      setState(() => _choice.apply(action, rows));

  /// Everything in the list: the search results or the playlist.
  void _applyListed(PickAction action) =>
      setState(() => _choice.applyListed(action));

  void _only(Iterable<ImportRow> rows) => setState(() => _choice.only(rows));

  void _toggle(ImportRow r) {
    final on = _choice.stateOf(r) != true;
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
  void _applyRange(ImportRow r) {
    final id = _idOf(r);
    final a = _anchorIndex, b = _rows.indexWhere((x) => _idOf(x) == id);
    if (a < 0 || b < 0) return;
    setState(
      () => _choice.applyRange(
        _anchorOn ? PickAction.include : PickAction.exclude,
        a,
        b,
      ),
    );
  }

  void _skipPresent(bool skip) => setState(() => _choice.skipPresent(skip));

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm(_choice.filter());
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = tr('Not saved: try again', 'Non salvato: riprova');
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  // --------------------------------------------------------------- view

  void _search() =>
      setState(() => _choice.search(_query.text, channels: _findChannels));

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
                if (_error case final error?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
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
        selected: {_choice.newGroups},
        onSelectionChanged: (s) => setState(() => _choice.newGroups = s.first),
      ),
    ],
  );

  late final _present = _p.count(ImportStatus.present);
  late final _similar = _p.count(ImportStatus.similar);
  late final _fresh = _p.count(ImportStatus.fresh);

  Widget _header(ThemeData theme, List<ImportRow> rows) {
    final skipping = _choice.skipsPresent;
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
                    onPressed: () {
                      _query.clear();
                      _search();
                    },
                    icon: const Icon(Icons.close),
                  )
                : null,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => _search(),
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
                ButtonSegment(
                  value: true,
                  label: Text(tr('Channels', 'Canali')),
                ),
              ],
              selected: {_findChannels},
              onSelectionChanged: (s) {
                _findChannels = s.first;
                _search();
              },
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

  Widget _rowMenu(ImportRow r, String name) => PopupMenuButton<VoidCallback>(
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
          value: () {
            _query.clear();
            _choice.openBranch(r.group);
            _search();
          },
          child: Text(tr('Open the whole branch', 'Apri tutto il ramo')),
        ),
    ],
  );

  Widget _groupRow(ImportRow r) {
    final g = r.group;
    final open = _choice.isOpen(g);
    final on = _sel.selectedOf(g), total = _sel.totalOf(g);
    return Padding(
      padding: EdgeInsets.only(left: r.depth * 24.0),
      child: Row(
        children: [
          if (!_searching)
            IconButton(
              tooltip: open ? tr('Close', 'Chiudi') : tr('Open', 'Apri'),
              icon: Icon(open ? Icons.expand_more : Icons.chevron_right),
              onPressed: () => setState(() => _choice.setOpen(g, !open)),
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

  Widget _itemRow(ImportRow r, ImportItem it) {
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
