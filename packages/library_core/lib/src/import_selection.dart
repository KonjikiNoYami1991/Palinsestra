// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'import_preview.dart';
import 'model.dart';

/// Che cosa fare ai gruppi e alle voci indicati.
enum PickAction { include, exclude, invert }

/// Scelta di gruppi e voci da importare, con le modifiche in blocco.
///
/// Un gruppo intero escluso resta "chiuso" ([excludedGroups]): vale anche per
/// le voci che vi arriveranno in futuro. Appena se ne riaccende un pezzo,
/// l'esclusione passa alle singole voci e ai sottogruppi rimasti fuori.
class ImportSelection {
  ImportSelection(this.preview, [SourceFilter initial = SourceFilter.none])
    : excludedGroups = {...initial.excludedGroups},
      excludedVariants = {...initial.excludedVariants} {
    _refresh();
  }

  final ImportPreview preview;
  final Set<String> excludedGroups;
  final Set<VariantKey> excludedVariants;

  /// Per ogni gruppo: voci incluse e voci totali, sottogruppi compresi.
  final _counts = <String, (int, int)>{};
  final _closed = <String>{};

  /// Voci che verranno importate.
  int get selectedCount => _counts['']!.$1;

  int totalOf(ImportGroup g) => _counts[g.pathKey]!.$2;

  int selectedOf(ImportGroup g) => _counts[g.pathKey]!.$1;

  /// `true` tutto, `false` niente, `null` in parte.
  bool? stateOf(ImportGroup g) {
    if (_closed.contains(g.pathKey)) return false;
    final (on, total) = _counts[g.pathKey]!;
    return on == total ? true : (on == 0 ? false : null);
  }

  bool includes(ImportItem i, ImportGroup parent) =>
      !_closed.contains(parent.pathKey) && !excludedVariants.contains(i.key);

  /// Applica [action] a tutti i [groups] (chiavi `pathKey`, col loro ramo) e
  /// alle voci [items], in un solo passaggio sull'albero. La radice ha chiave
  /// vuota: vale per tutta la playlist.
  void apply(
    PickAction action, {
    Set<String> groups = const {},
    Set<VariantKey> items = const {},
  }) {
    _change(preview.root, false, false, action, groups, items);
    _refresh();
  }

  /// Solo i [groups] e le voci [items]: tutto il resto resta fuori.
  void only({Set<String> groups = const {}, Set<VariantKey> items = const {}}) {
    _change(preview.root, false, true, PickAction.exclude, const {}, const {});
    apply(PickAction.include, groups: groups, items: items);
  }

  SourceFilter filter({NewGroupPolicy newGroups = NewGroupPolicy.include}) =>
      preview.filter(
        excludedGroups: excludedGroups,
        excludedVariants: excludedVariants,
        newGroups: newGroups,
      );

  /// Restituisce `true` se alla fine il gruppo è chiuso per intero.
  bool _change(
    ImportGroup g,
    bool parentClosed,
    bool parentTargeted,
    PickAction action,
    Set<String> groups,
    Set<VariantKey> items,
  ) {
    final wasClosed = parentClosed || excludedGroups.contains(g.pathKey);
    final targeted = parentTargeted || groups.contains(g.pathKey);

    bool before(ImportItem i) =>
        !wasClosed && !excludedVariants.contains(i.key);
    bool after(ImportItem i) => !targeted && !items.contains(i.key)
        ? before(i)
        : switch (action) {
            PickAction.include => true,
            PickAction.exclude => false,
            PickAction.invert => !before(i),
          };

    // Il gruppo in sé (senza i sottogruppi) resta o diventa chiuso?
    var closed = !targeted
        ? wasClosed
        : switch (action) {
            PickAction.include => false,
            PickAction.exclude => true,
            PickAction.invert => !wasClosed && g.items.every(before),
          };
    final on = [for (final i in g.items) after(i)];
    if (on.contains(true)) closed = false;

    var whole = closed && !g.isRoot;
    final closedChildren = <String>[];
    for (final c in g.groups) {
      if (_change(c, wasClosed, targeted, action, groups, items)) {
        closedChildren.add(c.pathKey);
      } else {
        whole = false;
      }
    }
    if (whole) {
      // Basta l'esclusione del gruppo: quelle più interne sono superflue.
      excludedGroups
        ..removeAll(closedChildren)
        ..add(g.pathKey);
      if (targeted) excludedVariants.removeAll(g.items.map((i) => i.key));
      return true;
    }
    excludedGroups.remove(g.pathKey);
    for (final (n, i) in g.items.indexed) {
      on[n] ? excludedVariants.remove(i.key) : excludedVariants.add(i.key);
    }
    return false;
  }

  void _refresh() {
    _counts.clear();
    _closed.clear();
    (int, int) visit(ImportGroup g, bool parentClosed) {
      final closed = parentClosed || excludedGroups.contains(g.pathKey);
      if (closed) _closed.add(g.pathKey);
      var on = 0, total = g.items.length;
      if (!closed) {
        for (final i in g.items) {
          if (!excludedVariants.contains(i.key)) on++;
        }
      }
      for (final c in g.groups) {
        final (a, b) = visit(c, closed);
        on += a;
        total += b;
      }
      return _counts[g.pathKey] = (on, total);
    }

    visit(preview.root, false);
  }
}
