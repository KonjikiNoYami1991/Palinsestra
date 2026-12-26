// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'touch_scope.dart';

/// Scelta di gruppi e canali da importare di una playlist già caricata.
///
/// Con [isNew] la playlist è appena stata aggiunta ("in attesa"): annullare
/// la toglie. Restituisce `true` se l'utente ha confermato.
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
    final error = library.errors[sourceId] ?? 'playlist non disponibile';
    if (isNew) await library.removeSource(sourceId);
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Impossibile leggere la playlist: $error')),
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

/// Finestra con l'albero della playlist: gruppi e voci da spuntare, con lo
/// stato rispetto alla libreria (nuova, già presente, simile).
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

/// Riga dell'elenco: un gruppo ([item] nullo) o una voce di [group].
typedef _Row = ({int depth, ImportGroup group, ImportItem? item, String path});

class _ImportChoiceDialogState extends State<ImportChoiceDialog> {
  late final _sel = ImportSelection(widget.preview, widget.initial);
  late NewGroupPolicy _newGroups = widget.initial.newGroups;
  final _expanded = <String>{};
  final _query = TextEditingController();
  bool _busy = false;

  /// Si cercano i canali invece dei gruppi.
  bool _findChannels = false;

  /// Ultima riga spuntata: da qui parte la scelta di un intervallo.
  Object? _anchor;
  bool _anchorOn = true;

  /// L'elenco si ricostruisce solo se cambia ciò che mostra, non a ogni
  /// spunta: può avere centomila voci.
  List<_Row>? _cache;

  ImportPreview get _p => widget.preview;

  bool get _searching => _query.text.trim().isNotEmpty;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------- scelta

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

  /// Tutto ciò che è in elenco: i risultati della ricerca o la playlist.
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

  /// Da dove si è spuntato l'ultima volta fino a [r], con la stessa scelta.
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

  // -------------------------------------------------------------- vista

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

  /// Gruppi (o canali) che contengono tutte le parole cercate. I gruppi si
  /// cercano nel percorso intero: "italia sport" trova `Italia › Sport`.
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
      title: Text(widget.isNew ? 'Cosa importare' : 'Gruppi e canali'),
      content: SizedBox(
        width: 720,
        height: 620,
        // Finestra bassa (telefono, testo ingrandito): ricerca e pulsanti
        // scorrono con l'elenco, altrimenti restano fermi in cima.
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
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Niente con queste parole.'),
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
          child: Text(widget.isNew ? 'Non importare' : 'Annulla'),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          child: Text('Importa ${_sel.selectedCount}'),
        ),
      ],
    );
  }

  Widget _newGroupsChoice() => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text('Gruppi nuovi negli aggiornamenti:'),
      SegmentedButton<NewGroupPolicy>(
        segments: const [
          ButtonSegment(value: NewGroupPolicy.include, label: Text('Importa')),
          ButtonSegment(value: NewGroupPolicy.exclude, label: Text('Ignora')),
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
          '$_fresh nuove · $_present già presenti · $_similar simili '
          '(stesso nome, da verificare)',
          style: theme.textTheme.bodyMedium,
        ),
        if (_present > 0)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: skipping,
            onChanged: (v) => _skipPresent(v ?? false),
            title: const Text('Salta i canali già presenti'),
            subtitle: const Text(
              'Stesso indirizzo o stesso tvg-id di un canale che hai già',
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('import-search'),
          controller: _query,
          decoration: InputDecoration(
            hintText: _findChannels
                ? 'Cerca tra i canali'
                : 'Cerca tra i gruppi (es. italia sport)',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searching
                ? IconButton(
                    tooltip: 'Svuota la ricerca',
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
              segments: const [
                ButtonSegment(value: false, label: Text('Gruppi')),
                ButtonSegment(value: true, label: Text('Canali')),
              ],
              selected: {_findChannels},
              onSelectionChanged: (s) => _relist(() => _findChannels = s.first),
            ),
            if (_searching)
              FilledButton.tonal(
                key: const Key('import-only'),
                onPressed: n == 0 ? null : () => _only(rows),
                child: Text('Solo questi $n'),
              ),
            OutlinedButton(
              key: const Key('import-all'),
              onPressed: n == 0 ? null : () => _applyListed(PickAction.include),
              child: Text(_searching ? 'Aggiungi questi' : 'Tutti'),
            ),
            OutlinedButton(
              key: const Key('import-none'),
              onPressed: n == 0 ? null : () => _applyListed(PickAction.exclude),
              child: Text(_searching ? 'Togli questi' : 'Nessuno'),
            ),
            OutlinedButton(
              key: const Key('import-invert'),
              onPressed: n == 0 ? null : () => _applyListed(PickAction.invert),
              child: const Text('Inverti'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Per un intervallo: spunta il primo, poi Maiusc+clic sull\'ultimo '
            '(o il menù a destra).',
            style: theme.textTheme.bodySmall,
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _rowMenu(_Row r, String name) => PopupMenuButton<VoidCallback>(
    tooltip: 'Scelte rapide per $name',
    icon: const Icon(Icons.more_vert, size: 18),
    onSelected: (f) => f(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () => _only([r]),
        child: Text(
          r.item == null ? 'Solo questo gruppo' : 'Solo questo canale',
        ),
      ),
      PopupMenuItem(
        enabled: _anchorIndex >= 0,
        value: () => _applyRange(r),
        child: Text(
          _anchorOn
              ? 'Aggiungi dall\'ultimo spuntato fino a qui'
              : 'Togli dall\'ultimo tolto fino a qui',
        ),
      ),
      if (r.item == null && r.group.groups.isNotEmpty)
        PopupMenuItem(
          value: () => _relist(() {
            _query.clear();
            // Il ramo intero, con chi lo contiene se si veniva dalla ricerca.
            final parts = r.group.pathKey.split(GroupNode.pathKeySeparator);
            for (var i = 1; i <= parts.length; i++) {
              _expanded.add(parts.take(i).join(GroupNode.pathKeySeparator));
            }
            _expanded.addAll(r.group.allGroups.map((g) => g.pathKey));
          }),
          child: const Text('Apri tutto il ramo'),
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
              tooltip: open ? 'Chiudi' : 'Apri',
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
            on == total || on == 0 ? '$total' : '$on di $total',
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
      // Nei risultati serve sapere da dove viene il canale.
      ImportStatus.fresh => (r.path.isEmpty ? null : r.path, null),
      ImportStatus.present => ('già presente', theme.colorScheme.tertiary),
      ImportStatus.similar => (
        'simile a ${it.match?.name ?? '?'}',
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
