// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'list_library.dart';
import 'remote_view.dart';

/// The choices of what to import being made from outside. The whole playlist
/// stays here, because it can have a hundred thousand channels: the page only
/// receives the rows it shows, and sends back what was ticked. Nothing changes
/// in the library until [save].
class ImportDrafts {
  ImportDrafts(this.library);

  final ListLibrary library;

  static const _page = 200, _most = 5000, _kept = 3;

  /// The latest ones, the most recently used at the end.
  final _drafts = <String, _Draft>{};

  static String _text(Object? v) => v is String ? v : '';

  /// One request of the page: without `draft` it starts from the saved choice,
  /// otherwise it goes on from there, first doing `do`. `q` and `channels` say
  /// what is being searched, `count` how many rows are on screen.
  Future<Map<String, Object?>> step(
    String sourceId,
    Map<String, Object?> data,
  ) async {
    var id = _text(data['draft']);
    final _Draft draft;
    if (id.isEmpty) {
      final preview = await library.importPreview(sourceId);
      if (preview == null) {
        throw RemoteRefused(
          library.errors[sourceId] ??
              tr(
                'This playlist cannot be read: update it or check the link',
                'Questa playlist non si legge: aggiornala o controlla il link',
              ),
        );
      }
      draft = _Draft(
        sourceId,
        ImportChoice(preview, await library.sourceFilter(sourceId)),
      );
      id = Random.secure().nextInt(1 << 32).toRadixString(36);
    } else {
      draft = _find(sourceId, id);
    }
    _drafts
      ..remove(id)
      ..[id] = draft;
    if (_drafts.length > _kept) _drafts.remove(_drafts.keys.first);
    final q = _text(data['q']);
    draft.choice.search(
      q.length > 200 ? q.substring(0, 200) : q,
      channels: data['channels'] == true,
    );
    // If the network hiccups the page sends the same request again.
    final op = data['op'];
    if (op == null || op != draft.last) draft.change(data);
    draft.last = op;
    return {
      'draft': id,
      ...draft.show(switch (data['count']) {
        final int n => n.clamp(_page, _most),
        _ => _page,
      }),
    };
  }

  /// Saves the choice: the library then contains only what was ticked.
  Future<void> save(String sourceId, Map<String, Object?> data) async {
    final id = _text(data['draft']);
    await library.applyImportChoice(
      sourceId,
      _find(sourceId, id).choice.filter(),
    );
    _drafts.remove(id);
  }

  _Draft _find(String sourceId, String id) => switch (_drafts[id]) {
    final d? when d.sourceId == sourceId => d,
    _ => throw RemoteRefused(
      tr(
        'This choice was left open for too long: open it again',
        'Questa scelta è rimasta aperta troppo a lungo: riaprila',
      ),
    ),
  };
}

class _Draft {
  _Draft(this.sourceId, this.choice) {
    void visit(ImportGroup g) {
      _groupAt[g] = _groups.length;
      _groups.add(g);
      for (final i in g.items) {
        _itemAt[i] = _items.length;
        _items.add((g, i));
      }
      g.groups.forEach(visit);
    }

    visit(choice.preview.root);
  }

  final String sourceId;
  final ImportChoice choice;

  /// Last request carried out (`op`).
  Object? last;

  // On the network groups and channels are short numbers: g12, c345.
  final _groups = <ImportGroup>[];
  final _items = <(ImportGroup, ImportItem)>[];
  final _groupAt = Map<ImportGroup, int>.identity();
  final _itemAt = Map<ImportItem, int>.identity();

  String _nameOf(ImportRow r) => switch (r.item) {
    final i? => 'c${_itemAt[i]}',
    _ => 'g${_groupAt[r.group]}',
  };

  ImportRow _row(Object? name) {
    if (name is String && name.length > 1) {
      final n = int.tryParse(name.substring(1)) ?? -1;
      if (name[0] == 'g' && n > 0 && n < _groups.length) {
        return (depth: 0, group: _groups[n], item: null, path: '');
      }
      if (name[0] == 'c' && n >= 0 && n < _items.length) {
        final (group, item) = _items[n];
        return (depth: 0, group: group, item: item, path: '');
      }
    }
    throw RemoteRefused(tr('Invalid choice', 'Scelta non valida'));
  }

  /// Carries out `do`, on row `row` or, without it, on everything listed.
  void change(Map<String, Object?> data) {
    final what = data['do'];
    final on = data['on'] == true;
    final row = data['row'] == null ? null : _row(data['row']);
    final action = on ? PickAction.include : PickAction.exclude;
    switch (what) {
      case null:
        break;
      case 'pick':
        row == null ? choice.applyListed(action) : choice.apply(action, [row]);
      case 'invert':
        choice.applyListed(PickAction.invert);
      case 'only':
        choice.only(row == null ? choice.rows : [row]);
      case 'range':
        // From the last ticked row up to this one, as they are listed now.
        final rows = choice.rows;
        final a = rows.indexWhere((r) => _nameOf(r) == data['from']);
        final b = rows.indexWhere((r) => _nameOf(r) == data['row']);
        if (a < 0 || b < 0) {
          throw RemoteRefused(
            tr(
              'The first of the range is no longer in the list',
              'Il primo dell\'intervallo non è più in elenco',
            ),
          );
        }
        choice.applyRange(action, a, b);
      case 'skip':
        choice.skipPresent(on);
      case 'new':
        choice.newGroups = on ? NewGroupPolicy.include : NewGroupPolicy.exclude;
      case 'open' when row != null:
        choice.setOpen(row.group, on);
      case 'branch' when row != null:
        choice.openBranch(row.group);
      default:
        throw RemoteRefused(tr('Invalid choice', 'Scelta non valida'));
    }
  }

  late final _status = {
    for (final s in ImportStatus.values) s.name: choice.preview.count(s),
  };

  Map<String, Object?> show(int count) {
    final rows = choice.rows;
    final sel = choice.selection;
    return {
      'selected': sel.selectedCount,
      'all': _items.length,
      ..._status,
      'skip': choice.skipsPresent,
      'new': choice.newGroups == NewGroupPolicy.include,
      'total': rows.length,
      'items': [
        for (final r in rows.take(count))
          switch (r.item) {
            final i? => {
              'row': _nameOf(r),
              'name': NameMarks.clean(i.title),
              'depth': r.depth,
              'on': choice.stateOf(r),
              'note': switch (i.status) {
                // In the results one needs to know where the channel comes from.
                ImportStatus.fresh => r.path,
                ImportStatus.present => tr('already present', 'già presente'),
                ImportStatus.similar => tr(
                  'similar to ${i.match?.name ?? '?'}',
                  'simile a ${i.match?.name ?? '?'}',
                ),
              },
            },
            _ => {
              'row': _nameOf(r),
              'name': r.path,
              'depth': r.depth,
              'on': choice.stateOf(r),
              'picked': sel.selectedOf(r.group),
              'count': sel.totalOf(r.group),
              'open': choice.isOpen(r.group),
              if (r.group.groups.isNotEmpty) 'branch': true,
            },
          },
      ],
    };
  }
}
