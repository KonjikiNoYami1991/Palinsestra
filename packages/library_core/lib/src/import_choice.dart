// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'import_preview.dart';
import 'import_selection.dart';
import 'model.dart';
import 'normalize.dart';

/// Row of the list: a group ([item] null) or an entry of [group]. [path] is the
/// name to show: in the search results, the whole path.
typedef ImportRow = ({
  int depth,
  ImportGroup group,
  ImportItem? item,
  String path,
});

/// Choosing what to import, as it is done on screen: the rows to show (open
/// branches or search results) and the bulk choices on them. Shared by the
/// app's window and by the page for managing the playlists from outside.
class ImportChoice {
  ImportChoice(
    ImportPreview preview, [
    SourceFilter initial = SourceFilter.none,
  ]) : selection = ImportSelection(
         preview,
         initial.isPending ? SourceFilter.none : initial,
       ),
       newGroups = initial.isPending
           ? NewGroupPolicy.include
           : initial.newGroups;

  final ImportSelection selection;

  /// What to do with the groups the playlist will add.
  NewGroupPolicy newGroups;

  final _open = <String>{};
  List<String> _words = const [];
  bool _findChannels = false;

  /// The list is rebuilt only if what it shows changes, not at every tick: it
  /// can have a hundred thousand entries.
  List<ImportRow>? _cache;

  ImportPreview get preview => selection.preview;
  bool get searching => _words.isNotEmpty;

  /// Search channels instead of groups.
  bool get findChannels => _findChannels;

  List<ImportRow> get rows => _cache ??= searching ? _found() : _tree();

  void search(String query, {required bool channels}) {
    final words = [
      for (final w in const NameNormalizer().fold(query).split(RegExp(r'\s+')))
        if (w.isNotEmpty) w,
    ];
    if (channels == _findChannels && words.join(' ') == _words.join(' ')) {
      return;
    }
    _words = words;
    _findChannels = channels;
    _cache = null;
  }

  // ------------------------------------------------------------------- rows

  bool isOpen(ImportGroup g) => _open.contains(g.pathKey);

  void setOpen(ImportGroup g, bool open) {
    open ? _open.add(g.pathKey) : _open.remove(g.pathKey);
    _cache = null;
  }

  /// Opens the whole branch of [g], with what contains it if it comes from the
  /// search.
  void openBranch(ImportGroup g) {
    final parts = g.pathKey.split(GroupNode.pathKeySeparator);
    for (var i = 1; i <= parts.length; i++) {
      _open.add(parts.take(i).join(GroupNode.pathKeySeparator));
    }
    _open.addAll(g.allGroups.map((g) => g.pathKey));
    _cache = null;
  }

  List<ImportRow> _tree() {
    final rows = <ImportRow>[];
    void visit(ImportGroup g, int depth) {
      for (final c in g.groups) {
        rows.add((depth: depth, group: c, item: null, path: c.name));
        if (isOpen(c)) visit(c, depth + 1);
      }
      for (final i in g.items) {
        rows.add((depth: depth, group: g, item: i, path: ''));
      }
    }

    visit(preview.root, 0);
    return rows;
  }

  /// Groups (or channels) that contain all the words searched. Groups are
  /// searched in the whole path: "italia sport" finds `Italia › Sport`.
  List<ImportRow> _found() {
    const norm = NameNormalizer();
    bool matches(String s) => _words.every(norm.fold(s).contains);
    final rows = <ImportRow>[];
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

    visit(preview.root, '');
    return rows;
  }

  // ----------------------------------------------------------------- choice

  /// `true` chosen, `false` left out, `null` (groups only) in part.
  bool? stateOf(ImportRow r) => switch (r.item) {
    final i? => selection.includes(i, r.group),
    _ => selection.stateOf(r.group),
  };

  static (Set<String>, Set<VariantKey>) _targets(Iterable<ImportRow> rows) => (
    {
      for (final r in rows)
        if (r.item == null) r.group.pathKey,
    },
    {for (final r in rows) ?r.item?.key},
  );

  void apply(PickAction action, Iterable<ImportRow> rows) {
    final (groups, items) = _targets(rows);
    selection.apply(action, groups: groups, items: items);
  }

  /// Everything in the list: the search results or the playlist.
  void applyListed(PickAction action) => searching
      ? apply(action, rows)
      : selection.apply(action, groups: const {''});

  /// Only the [rows]: everything else stays out.
  void only(Iterable<ImportRow> rows) {
    final (groups, items) = _targets(rows);
    selection.only(groups: groups, items: items);
  }

  /// The rows between places [a] and [b], ends included, in any order.
  void applyRange(PickAction action, int a, int b) =>
      apply(action, rows.sublist(a < b ? a : b, (a < b ? b : a) + 1));

  /// Are all the channels already in the library left out?
  bool get skipsPresent =>
      preview.presentKeys.isNotEmpty &&
      !preview.root.allGroups
          .followedBy([preview.root])
          .any(
            (g) => g.items.any(
              (i) =>
                  i.status == ImportStatus.present && selection.includes(i, g),
            ),
          );

  void skipPresent(bool skip) => selection.apply(
    skip ? PickAction.exclude : PickAction.include,
    items: preview.presentKeys,
  );

  SourceFilter filter() => selection.filter(newGroups: newGroups);
}
