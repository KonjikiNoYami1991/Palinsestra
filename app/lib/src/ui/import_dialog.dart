// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';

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

class _ImportChoiceDialogState extends State<ImportChoiceDialog> {
  late final Set<String> _groups = {...widget.initial.excludedGroups};
  late final Set<VariantKey> _variants = {...widget.initial.excludedVariants};
  late NewGroupPolicy _newGroups = widget.initial.newGroups;
  final _expanded = <String>{};
  bool _busy = false;

  ImportPreview get _p => widget.preview;

  // -------------------------------------------------------------- stato

  bool _groupExcluded(ImportGroup g) {
    for (final e in _groups) {
      if (g.pathKey == e ||
          g.pathKey.startsWith('$e${GroupNode.pathKeySeparator}')) {
        return true;
      }
    }
    return false;
  }

  bool _included(ImportItem i, ImportGroup g) =>
      !_variants.contains(i.key) && (g.isRoot || !_groupExcluded(g));

  /// `true` tutto, `false` niente, `null` in parte.
  bool? _groupState(ImportGroup g) {
    if (_groupExcluded(g)) return false;
    var any = false, all = true;
    void visit(ImportGroup x) {
      for (final i in x.items) {
        final inc = !_variants.contains(i.key);
        any |= inc;
        all &= inc;
      }
      for (final c in x.groups) {
        if (_groups.contains(c.pathKey)) {
          all = false;
        } else {
          visit(c);
        }
      }
    }

    visit(g);
    return all ? true : (any ? null : false);
  }

  int get _selectedCount {
    var n = 0;
    void visit(ImportGroup g) {
      if (!g.isRoot && _groups.contains(g.pathKey)) return;
      for (final i in g.items) {
        if (!_variants.contains(i.key)) n++;
      }
      g.groups.forEach(visit);
    }

    visit(_p.root);
    return n;
  }

  void _setGroup(ImportGroup g, bool include) => setState(() {
    if (include) {
      _includeAncestors(g);
    }
    _groups.removeWhere(
      (e) =>
          e == g.pathKey ||
          e.startsWith('${g.pathKey}${GroupNode.pathKeySeparator}'),
    );
    _variants.removeAll(g.allItems.map((i) => i.key));
    if (!include) _groups.add(g.pathKey);
  });

  /// Per includere un sottogruppo di un gruppo escluso, l'esclusione del
  /// gruppo diventa esclusione delle sue voci e degli altri sottogruppi.
  void _includeAncestors(ImportGroup target) {
    var g = _p.root;
    while (g != target) {
      final next = g.groups.firstWhere(
        (c) =>
            target.pathKey == c.pathKey ||
            target.pathKey.startsWith(
              '${c.pathKey}${GroupNode.pathKeySeparator}',
            ),
      );
      if (!g.isRoot && _groups.remove(g.pathKey)) {
        _variants.addAll(g.items.map((i) => i.key));
        for (final c in g.groups) {
          if (c != next) _groups.add(c.pathKey);
        }
      }
      g = next;
    }
  }

  void _setItem(ImportItem i, bool include) =>
      setState(() => include ? _variants.remove(i.key) : _variants.add(i.key));

  void _skipPresent(bool skip) => setState(
    () => skip
        ? _variants.addAll(_p.presentKeys)
        : _variants.removeAll(_p.presentKeys),
  );

  Future<void> _confirm() async {
    setState(() => _busy = true);
    await widget.onConfirm(
      _p.filter(
        excludedGroups: _groups,
        excludedVariants: _variants,
        newGroups: _newGroups,
      ),
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  // -------------------------------------------------------------- vista

  List<(int, Object, ImportGroup)> get _rows {
    final rows = <(int, Object, ImportGroup)>[];
    void visit(ImportGroup g, int depth) {
      for (final c in g.groups) {
        rows.add((depth, c, g));
        if (_expanded.contains(c.pathKey)) visit(c, depth + 1);
      }
      for (final i in g.items) {
        rows.add((depth, i, g));
      }
    }

    visit(_p.root, 0);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final present = _p.count(ImportStatus.present);
    final similar = _p.count(ImportStatus.similar);
    final fresh = _p.count(ImportStatus.fresh);
    final skipping = present > 0 && _p.presentKeys.every(_variants.contains);
    final rows = _rows;
    return AlertDialog(
      title: Text(widget.isNew ? 'Cosa importare' : 'Gruppi e canali'),
      content: SizedBox(
        width: 640,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$fresh nuove · $present già presenti · $similar simili '
              '(stesso nome, da verificare)',
              style: theme.textTheme.bodyMedium,
            ),
            if (present > 0)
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
            const Divider(),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemExtent: 44,
                itemBuilder: (context, i) {
                  final (depth, node, parent) = rows[i];
                  return switch (node) {
                    ImportGroup g => _groupRow(g, depth),
                    ImportItem it => _itemRow(it, parent, depth),
                    _ => const SizedBox.shrink(),
                  };
                },
              ),
            ),
            const Divider(),
            Row(
              children: [
                const Expanded(
                  child: Text('Gruppi nuovi negli aggiornamenti:'),
                ),
                SegmentedButton<NewGroupPolicy>(
                  segments: const [
                    ButtonSegment(
                      value: NewGroupPolicy.include,
                      label: Text('Importa'),
                    ),
                    ButtonSegment(
                      value: NewGroupPolicy.exclude,
                      label: Text('Ignora'),
                    ),
                  ],
                  selected: {_newGroups},
                  onSelectionChanged: (s) =>
                      setState(() => _newGroups = s.first),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(widget.isNew ? 'Non importare' : 'Annulla'),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          child: Text('Importa $_selectedCount'),
        ),
      ],
    );
  }

  Widget _groupRow(ImportGroup g, int depth) {
    final open = _expanded.contains(g.pathKey);
    final state = _groupState(g);
    final total = g.allItems.length;
    return Padding(
      padding: EdgeInsets.only(left: depth * 24.0),
      child: Row(
        children: [
          IconButton(
            tooltip: open ? 'Chiudi' : 'Apri',
            icon: Icon(open ? Icons.expand_more : Icons.chevron_right),
            onPressed: () => setState(
              () =>
                  open ? _expanded.remove(g.pathKey) : _expanded.add(g.pathKey),
            ),
          ),
          Checkbox(
            tristate: true,
            value: state,
            onChanged: (_) => _setGroup(g, state != true),
          ),
          Icon(Icons.folder_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text('$total', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _itemRow(ImportItem it, ImportGroup parent, int depth) {
    final theme = Theme.of(context);
    final locked = !parent.isRoot && _groupExcluded(parent);
    final (label, color) = switch (it.status) {
      ImportStatus.fresh => (null, null),
      ImportStatus.present => ('già presente', theme.colorScheme.tertiary),
      ImportStatus.similar => (
        'simile a ${it.match?.name ?? '?'}',
        theme.colorScheme.secondary,
      ),
    };
    return Padding(
      padding: EdgeInsets.only(left: depth * 24.0 + 40),
      child: Row(
        children: [
          Checkbox(
            value: _included(it, parent),
            onChanged: locked ? null : (v) => _setItem(it, v ?? false),
          ),
          Expanded(
            child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (label != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(color: color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}
