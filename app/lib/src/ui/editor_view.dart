// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'ask_before_leaving.dart';
import 'context_menu.dart';
import 'editor_rows.dart';
import 'editor_tools.dart';
import 'export_dialog.dart';
import 'family_view.dart';
import 'load_failed.dart';
import 'page_scaffold.dart';
import 'version_history_page.dart';

/// "Editor" tab: table of the channels of a child playlist, with search,
/// filters, editing, adding, duplicating, deleting, moving with the up/down
/// buttons (no mandatory dragging, it works with the remote control) and
/// unlimited undo/redo. The original playlists are never touched: to edit them
/// you create a child.

// Edits run in the background process: they must be built outside the widget,
// so the function does not carry along the interface state (which cannot be
// sent).
typedef _RowsEdit = void Function(DerivedState s, Set<int> ii);

void Function(DerivedState) _on(List<EntryId> ids, _RowsEdit op) =>
    onEntries(ids, (s, at) => op(s, {...at.values}));
_RowsEdit _move(int by) =>
    (s, ii) => s.moveEntryTo(ii.single, ii.single + by);
void _duplicate(DerivedState s, Set<int> ii) => s.duplicateEntry(ii.single);
void _remove(DerivedState s, Set<int> ii) => s.removeEntries(ii);
void _removeDuplicates(DerivedState s) => s.removeDuplicates();
void _fixOrder(DerivedState s) => s.fixDirectiveOrder();
_RowsEdit _bulkGroup(String g) =>
    (s, ii) => s.setGroupOf(ii, g);
_RowsEdit _bulkPrefix(String rm, String add) =>
    (s, ii) => s.changePrefix(ii, remove: rm, add: add);
_RowsEdit _bulkFind(
  String field,
  String find,
  String replace, {
  required bool regex,
  required bool caseSensitive,
}) =>
    (s, ii) => s.findReplace(
      ii,
      field: field,
      find: find,
      replace: replace,
      regex: regex,
      caseSensitive: caseSensitive,
    );
_RowsEdit _bulkHeaders(String? ua, String? ref) =>
    (s, ii) => s.setHttpHeaders(ii, userAgent: ua, referrer: ref);
_RowsEdit _change(Map<String, String?> changes) =>
    (s, ii) => s.editEntry(ii.single, changes);
void Function(DerivedState) _addEntry(String title, String url, String? g) =>
    (s) => s.addNewEntry(title: title, url: url, group: g);

enum _Filter {
  all(('All', 'Tutti')),
  conflicts(('Conflicts', 'Conflitti')),
  missing(('Gone from the parent', 'Spariti dalla madre')),
  autonomous(('Added by you', 'Aggiunti da te')),
  problems(('Problems', 'Problemi'));

  const _Filter(this._label);
  final (String, String) _label;
  String get label => trPair(_label);
}

class EditorView extends StatefulWidget {
  const EditorView({super.key, required this.library, required this.source});

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<EditorView> createState() => _EditorViewState();
}

class _EditorViewState extends State<EditorView> {
  EditorContent? _view;
  bool _loaded = false;
  Object? _error;

  /// Edits sent and not finished yet.
  int _working = 0;
  int _seq = 0;
  final _query = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'editor-search');
  var _filter = _Filter.all;
  String? _group;

  /// Entries chosen for bulk edits (without a choice: the visible ones).
  final _selected = <int>{};
  var _issues = <int, List<EditorIssue>>{};

  LibraryController get _lib => widget.library;
  String get _id => widget.source.id;

  @override
  void initState() {
    super.initState();
    _lib.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _lib.removeListener(_reload);
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (widget.source.kind != SourceKind.derived) return;
    final seq = ++_seq;
    EditorContent? v;
    try {
      v = await _lib.editorView(_id);
    } on Object catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
      return;
    }
    if (!mounted || seq != _seq) return;
    setState(() {
      // The choice stays on its channels, not on their places.
      if (_selected.isNotEmpty || _anchor != null) {
        final at = followRows(_rows, v?.rows ?? const []);
        final chosen = {for (final i in _selected) ?at(i)};
        _selected
          ..clear()
          ..addAll(chosen);
        _anchor = _anchor == null ? null : at(_anchor!);
      }
      _view = v;
      _loaded = true;
      _error = null;
      _issues = {};
      for (final i in v?.issues ?? const <EditorIssue>[]) {
        if (i.index case final n?) (_issues[n] ??= []).add(i);
      }
    });
  }

  List<EditorRow> get _rows => _view?.rows ?? const [];

  /// Runs an edit; errors (empty name…) become a notice.
  Future<void> _edit(String label, void Function(DerivedState) op) =>
      _run(() => _lib.editDerived(_id, label, op));

  /// Like [_edit], on the entries that were at [ii] in [rows]: the list as it
  /// was when they were chosen.
  Future<void> _editRows(
    String label,
    List<EditorRow> rows,
    Set<int> ii,
    _RowsEdit op,
  ) {
    final at = followRows(rows, _rows);
    final ids = rowIds(_rows);
    return _edit(
      label,
      _on([
        for (final i in ii)
          if (at(i) case final now?) ids[now],
      ], op),
    );
  }

  Future<void> _run(Future<bool> Function() edit) async {
    if (mounted) setState(() => _working++);
    try {
      final done = edit();
      // The archives answer in order: this already finds the edit, without
      // waiting for the round of downloads that may follow.
      unawaited(_reload());
      if (!await done) {
        _say(tr('No channels changed', 'Nessun canale cambiato'));
      }
    } on ArgumentError catch (e) {
      _say('${e.message}');
    } catch (e) {
      _say(tr('Edit failed: $e', 'Modifica non riuscita: $e'));
    } finally {
      if (mounted) setState(() => _working--);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  List<EditorRow> _visible(List<EditorRow> rows) => [
    for (final r in rows)
      if (r.matches(_query.text) &&
          (_group == null || r.group == _group) &&
          switch (_filter) {
            _Filter.all => true,
            _Filter.conflicts => r.conflicts.isNotEmpty,
            _Filter.missing => r.missing,
            _Filter.autonomous => r.autonomous,
            _Filter.problems => _issues.containsKey(r.index),
          })
        r,
  ];

  /// Last row ticked: with Shift the range is chosen from there.
  int? _anchor;

  void _select(int index, bool on, List<EditorRow> visible) => setState(() {
    final b = visible.indexWhere((r) => r.index == index);
    var a = b;
    if (HardwareKeyboard.instance.isShiftPressed) {
      final from = visible.indexWhere((r) => r.index == _anchor);
      if (from >= 0) a = from;
    }
    _anchor = index;
    final range = {
      for (final r in visible.sublist(a < b ? a : b, (a < b ? b : a) + 1))
        r.index,
    };
    on ? _selected.addAll(range) : _selected.removeAll(range);
  });

  /// Entries a bulk edit acts on.
  Set<int> _targets(List<EditorRow> visible) => _selected.isNotEmpty
      ? {..._selected}
      : {for (final r in visible) r.index};

  @override
  Widget build(BuildContext context) {
    if (widget.source.kind != SourceKind.derived) return _original(context);
    final view = _view;
    if (!_loaded) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : LoadFailed(_error!, _reload);
    }
    if (view == null) {
      return Center(
        child: Text(
          tr('This child no longer exists.', 'Questa figlia non esiste più.'),
        ),
      );
    }
    final rows = view.rows;
    final visible = _visible(rows);
    final groups = {for (final r in rows) ?r.group}.toList()..sort();
    if (_group != null && !groups.contains(_group)) _group = null;
    final names = {for (final s in _lib.sources) s.id: s.name};
    // A single scrolling area: on phones the toolbar leaves the scene and makes
    // room for the channels.
    final list = Focus(
      onKeyEvent: (_, e) => _onKey(e, visible),
      child: CustomScrollView(
        slivers: [
          for (final w in <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: TextField(
                      key: const Key('editor-search'),
                      controller: _query,
                      focusNode: _searchFocus,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        labelText: tr(
                          'Search (name, group, tvg-id, address)',
                          'Cerca (nome, gruppo, tvg-id, indirizzo)',
                        ),
                        border: const OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: tr(
                                  'Clear the search',
                                  'Svuota la ricerca',
                                ),
                                icon: const Icon(Icons.clear),
                                onPressed: () => setState(_query.clear),
                              ),
                      ),
                    ),
                  ),
                  _UndoButton(
                    key: const Key('editor-undo'),
                    icon: Icons.undo,
                    verb: tr('Undo', 'Annulla'),
                    shortcut: 'Ctrl+Z',
                    label: view.undoLabel,
                    onPressed: () => _undo(),
                  ),
                  _UndoButton(
                    key: const Key('editor-redo'),
                    icon: Icons.redo,
                    verb: tr('Redo', 'Ripeti'),
                    shortcut: 'Ctrl+Y',
                    label: view.redoLabel,
                    onPressed: () => _undo(redo: true),
                  ),
                  OutlinedButton.icon(
                    key: const Key('editor-history'),
                    onPressed: () => showVersionHistory(
                      context,
                      _lib,
                      HistoryScope.editor,
                      widget.source,
                    ),
                    icon: const Icon(Icons.history),
                    label: Text(tr('History', 'Cronologia')),
                  ),
                  FilledButton.icon(
                    key: const Key('editor-add'),
                    onPressed: () => _add(context, rows.length),
                    icon: const Icon(Icons.add),
                    label: Text(tr('Add channel', 'Aggiungi canale')),
                  ),
                  _bulkMenu(context, rows, visible),
                  EditorToolsMenu(library: _lib, source: widget.source),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final f in _Filter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: Key('editor-filter-${f.name}'),
                        label: Text('${f.label} (${_count(rows, f)})'),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ),
                  if (groups.isNotEmpty)
                    DropdownButton<String?>(
                      key: const Key('editor-group'),
                      value: _group,
                      hint: Text(tr('All groups', 'Tutti i gruppi')),
                      items: [
                        DropdownMenuItem(
                          child: Text(tr('All groups', 'Tutti i gruppi')),
                        ),
                        for (final g in groups)
                          DropdownMenuItem(value: g, child: Text(g)),
                      ],
                      onChanged: (g) => setState(() => _group = g),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  tr(
                    '${visible.length} of ${rows.length} channels${_selected.isEmpty ? '' : ' · ${_selected.length} chosen'}',
                    '${visible.length} di ${rows.length} canali'
                        '${_selected.isEmpty ? '' : ' · ${_selected.length} scelti'}',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            if (_filter == _Filter.problems) _problemsHeader(context, view),
          ])
            SliverToBoxAdapter(child: w),
          if (visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  tr(
                    'No channels with these filters.',
                    'Nessun canale con questi filtri.',
                  ),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) =>
                  _row(context, visible[i], rows, names, visible),
            ),
        ],
      ),
    );
    return Stack(
      children: [
        list,
        // Above the list: nothing moves under the pointer.
        if (_working > 0)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(key: Key('editor-working')),
          ),
      ],
    );
  }

  /// Keyboard shortcuts (computer). Inside a text field the field is in charge:
  /// Ctrl+Z undoes the text, Del deletes a character.
  KeyEventResult _onKey(KeyEvent e, List<EditorRow> visible) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed || keys.isMetaPressed;
    final inText =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null;
    final k = e.logicalKey;
    if (ctrl && k == LogicalKeyboardKey.keyF) {
      _searchFocus.requestFocus();
      _query.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _query.text.length,
      );
      return KeyEventResult.handled;
    }
    if (inText) return KeyEventResult.ignored;
    if (ctrl && k == LogicalKeyboardKey.keyZ) {
      _undo(redo: keys.isShiftPressed);
      return KeyEventResult.handled;
    }
    if (ctrl && k == LogicalKeyboardKey.keyY) {
      _undo(redo: true);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.delete && _selected.isNotEmpty) {
      _bulk(context, _rows, {..._selected}, _BulkKind.delete);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _undo({bool redo = false}) async {
    setState(_selected.clear);
    await _run(() async {
      await _lib.undoEdit(_id, redo: redo);
      return true;
    });
  }

  int _count(List<EditorRow> rows, _Filter f) => switch (f) {
    _Filter.all => rows.length,
    _Filter.conflicts => rows.where((r) => r.conflicts.isNotEmpty).length,
    _Filter.missing => rows.where((r) => r.missing).length,
    _Filter.autonomous => rows.where((r) => r.autonomous).length,
    _Filter.problems => _issues.length,
  };

  Widget _row(
    BuildContext context,
    EditorRow r,
    List<EditorRow> rows,
    Map<String, String> names,
    List<EditorRow> visible,
  ) {
    final theme = Theme.of(context);
    final origin = r.parentId == null
        ? tr('added by you', 'aggiunto da te')
        : tr(
            'from ${names[r.parentId] ?? r.parentId}',
            'da ${names[r.parentId] ?? r.parentId}',
          );
    final details = [
      ?r.group,
      if (r.fields['attr:tvg-id'] case final id? when id.isNotEmpty)
        'tvg-id $id',
      origin,
    ].join(' · ');
    final i = r.index;
    final t = r.title;
    // States are written, not only coloured (accessibility).
    final warnings = [
      if (r.conflicts.isNotEmpty)
        tr(
          'Conflict: ${r.conflicts.map(fieldLabel).join(', ')}',
          'Conflitto: ${r.conflicts.map(fieldLabel).join(', ')}',
        ),
      if (r.missing) tr('Gone from the parent', 'Sparito dalla madre'),
      for (final p in _issues[i] ?? const <EditorIssue>[]) p.toString(),
    ];
    void edit(String label, _RowsEdit op) => _editRows(label, rows, {i}, op);
    void move(int by) => edit(tr('Move “$t”', 'Sposta «$t»'), _move(by));
    final actions = <(String, VoidCallback)>[
      (tr('Edit', 'Modifica'), () => _open(context, rows, r)),
      (
        tr('Duplicate', 'Duplica'),
        () => edit(tr('Duplicate “$t”', 'Duplica «$t»'), _duplicate),
      ),
      (
        tr('Delete', 'Elimina'),
        () => edit(tr('Delete “$t”', 'Elimina «$t»'), _remove),
      ),
    ];
    return ContextArea(
      longPress: true,
      items: () => [
        for (final (label, run) in actions) contextItem(label, run),
        const PopupMenuDivider(),
        contextItem(tr('Move up', 'Sposta su'), i == 0 ? null : () => move(-1)),
        contextItem(
          tr('Move down', 'Sposta giù'),
          i >= rows.length - 1 ? null : () => move(1),
        ),
        contextItem(
          _selected.contains(i)
              ? tr('Remove from the choice', 'Togli dalla scelta')
              : tr('Choose', 'Scegli'),
          () => _select(i, !_selected.contains(i), visible),
        ),
      ],
      child: ListTile(
        key: Key('editor-row-$i'),
        leading: Checkbox(
          key: Key('editor-select-$i'),
          value: _selected.contains(i),
          semanticLabel: tr('Choose $t', 'Scegli $t'),
          onChanged: (v) => _select(i, v ?? false, visible),
        ),
        title: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text.rich(
          TextSpan(
            children: [
              if (warnings.isNotEmpty)
                TextSpan(
                  text: '${warnings.join(' · ')}\n',
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              TextSpan(text: details),
            ],
          ),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => _open(context, rows, r),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('editor-up-$i'),
              tooltip: tr('Move $t up', 'Sposta su $t'),
              icon: const Icon(Icons.arrow_upward),
              onPressed: i == 0 ? null : () => move(-1),
            ),
            IconButton(
              key: Key('editor-down-$i'),
              tooltip: tr('Move $t down', 'Sposta giù $t'),
              icon: const Icon(Icons.arrow_downward),
              onPressed: i >= rows.length - 1 ? null : () => move(1),
            ),
            // The entries remember the channel they were opened on.
            PopupMenuButton<VoidCallback>(
              key: Key('editor-menu-$i'),
              tooltip: tr('Other actions for $t', 'Altre azioni per $t'),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                for (final (label, run) in actions)
                  PopupMenuItem(value: run, child: Text(label)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "In bulk" button: it acts on the chosen channels or, if none is chosen, on
  /// those visible with the current filters.
  Widget _bulkMenu(
    BuildContext context,
    List<EditorRow> rows,
    List<EditorRow> visible,
  ) {
    final targets = _targets(visible);
    final n = targets.length;
    final all =
        visible.isNotEmpty && visible.every((r) => _selected.contains(r.index));
    return Wrap(
      spacing: 8,
      children: [
        OutlinedButton.icon(
          key: const Key('editor-select-all'),
          onPressed: visible.isEmpty
              ? null
              : () => setState(
                  () => all
                      ? _selected.clear()
                      : _selected.addAll(visible.map((r) => r.index)),
                ),
          icon: Icon(all ? Icons.deselect : Icons.select_all),
          label: Text(
            all
                ? tr('None', 'Nessuno')
                : tr('Choose the visible ones', 'Scegli i visibili'),
          ),
        ),
        MenuAnchor(
          builder: (context, menu, _) => FilledButton.tonalIcon(
            key: const Key('editor-bulk'),
            onPressed: n == 0
                ? null
                : () => menu.isOpen ? menu.close() : menu.open(),
            icon: const Icon(Icons.auto_fix_high),
            label: Text(
              _selected.isEmpty
                  ? tr(
                      'On all the visible ones ($n)',
                      'Su tutti i visibili ($n)',
                    )
                  : tr('On the chosen ones ($n)', 'Sui scelti ($n)'),
            ),
          ),
          menuChildren: [
            MenuItemButton(
              key: const Key('bulk-group'),
              onPressed: () => _bulk(context, rows, targets, _BulkKind.group),
              child: Text(tr('Change group…', 'Cambia gruppo…')),
            ),
            MenuItemButton(
              key: const Key('bulk-prefix'),
              onPressed: () => _bulk(context, rows, targets, _BulkKind.prefix),
              child: Text(tr('Name prefix…', 'Prefisso del nome…')),
            ),
            MenuItemButton(
              key: const Key('bulk-find'),
              onPressed: () => _bulk(context, rows, targets, _BulkKind.find),
              child: Text(tr('Find and replace…', 'Trova e sostituisci…')),
            ),
            MenuItemButton(
              key: const Key('bulk-headers'),
              onPressed: () => _bulk(context, rows, targets, _BulkKind.headers),
              child: Text(tr('HTTP headers…', 'Header HTTP…')),
            ),
            MenuItemButton(
              key: const Key('bulk-delete'),
              onPressed: () => _bulk(context, rows, targets, _BulkKind.delete),
              child: Text(tr('Delete…', 'Elimina…')),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _bulk(
    BuildContext context,
    List<EditorRow> rows,
    Set<int> ii,
    _BulkKind kind,
  ) async {
    final n = ii.length;
    final on = n == 1
        ? tr('1 channel', '1 canale')
        : tr('$n channels', '$n canali');
    switch (kind) {
      case _BulkKind.group:
        final v = await _FormDialog.show(
          context,
          tr('Group of $on', 'Gruppo di $on'),
          [
            _Text(
              'group',
              tr('New group', 'Nuovo gruppo'),
              hint: tr('Empty = no group', 'Vuoto = senza gruppo'),
            ),
          ],
        );
        if (v == null) return;
        await _editRows(
          tr('Group of $on', 'Gruppo di $on'),
          rows,
          ii,
          _bulkGroup(v['group'] as String),
        );
      case _BulkKind.prefix:
        final v = await _FormDialog.show(
          context,
          tr('Prefix of $on', 'Prefisso di $on'),
          [
            _Text(
              'remove',
              tr('Remove from the start', 'Togli dall\'inizio'),
              hint: tr('E.g. IT: (ignoring case)', 'Es. IT: (senza maiuscole)'),
            ),
            _Text(
              'add',
              tr('Add at the start', 'Aggiungi all\'inizio'),
              hint: tr('E.g. Italy | ', 'Es. Italia | '),
            ),
          ],
        );
        if (v == null) return;
        await _editRows(
          tr('Prefix of $on', 'Prefisso di $on'),
          rows,
          ii,
          _bulkPrefix(v['remove'] as String, v['add'] as String),
        );
      case _BulkKind.find:
        final v = await _FormDialog.show(
          context,
          tr('Find and replace', 'Trova e sostituisci'),
          [
            _Choice('field', tr('Where', 'Dove'), {
              'title': tr('Name', 'Nome'),
              'group': tr('Group', 'Gruppo'),
              'url': tr('Address', 'Indirizzo'),
              'attr:tvg-id': 'tvg-id',
              'attr:tvg-name': 'tvg-name',
              'attr:tvg-logo': 'tvg-logo',
            }),
            _Text('find', tr('Find', 'Trova')),
            _Text(
              'replace',
              tr('Replace with', 'Sostituisci con'),
              hint: tr(
                'With expressions: \$1, \$2…',
                r'Con le espressioni: $1, $2…',
              ),
            ),
            _Switch('regex', tr('Regular expression', 'Espressione regolare')),
            _Switch(
              'case',
              tr('Match case', 'Distingui maiuscole e minuscole'),
            ),
          ],
          note: tr(
            'On $on. A name or an address cannot be left empty.',
            'Su $on. Un nome o un indirizzo non può restare vuoto.',
          ),
        );
        if (v == null) return;
        await _editRows(
          tr('Find and replace on $on', 'Trova e sostituisci su $on'),
          rows,
          ii,
          _bulkFind(
            v['field'] as String,
            v['find'] as String,
            v['replace'] as String,
            regex: v['regex'] as bool,
            caseSensitive: v['case'] as bool,
          ),
        );
      case _BulkKind.headers:
        final v = await _FormDialog.show(
          context,
          tr('HTTP headers of $on', 'Header HTTP di $on'),
          [
            _Text(
              'ua',
              'User-Agent',
              hint: tr('Empty = leave as it is', 'Vuoto = lascia com\'è'),
            ),
            _Text(
              'ref',
              'Referer',
              hint: tr('Empty = leave as it is', 'Vuoto = lascia com\'è'),
            ),
            _Switch(
              'clear',
              tr('Remove User-Agent and Referer', 'Togli User-Agent e Referer'),
            ),
          ],
          note: tr(
            'Written as #EXTVLCOPT, read by this player and by Kodi.',
            'Scritti come #EXTVLCOPT, letti da questo lettore e da Kodi.',
          ),
        );
        if (v == null) return;
        final clear = v['clear'] as bool;
        String? val(String k) {
          final s = (v[k] as String).trim();
          return clear ? '' : (s.isEmpty ? null : s);
        }
        await _editRows(
          tr('HTTP headers of $on', 'Header HTTP di $on'),
          rows,
          ii,
          _bulkHeaders(val('ua'), val('ref')),
        );
      case _BulkKind.delete:
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('Delete $on?', 'Eliminare $on?')),
            content: Text(
              tr(
                'They disappear only from this child; you can undo.',
                'Spariscono solo da questa figlia; puoi annullare.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No'),
              ),
              FilledButton(
                key: const Key('bulk-delete-confirm'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Delete', 'Elimina')),
              ),
            ],
          ),
        );
        if (ok ?? false) {
          _selected.clear();
          await _editRows(tr('Delete $on', 'Elimina $on'), rows, ii, _remove);
        }
    }
  }

  /// Rows that belong to no channel, and missing guide.
  Widget _problemsHeader(BuildContext context, EditorContent view) {
    final loose = [
      for (final i in view.issues)
        if (i.index == null) i,
    ];
    int count(IssueKind k) => view.issues.where((i) => i.kind == k).length;
    final dups = count(IssueKind.duplicate);
    final order = count(IssueKind.directiveOrder);
    if (loose.isEmpty && view.guideLoaded && dups == 0 && order == 0) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!view.guideLoaded)
              Text(
                tr(
                  'No guide loaded: the tvg-ids have not been checked.',
                  'Nessuna guida caricata: i tvg-id non sono stati controllati.',
                ),
              ),
            if (loose.isNotEmpty) ...[
              Text(
                tr(
                  'Lines without a channel (${loose.length})',
                  'Righe senza canale (${loose.length})',
                ),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final i in loose.take(20)) Text(i.detail),
              if (loose.length > 20)
                Text(
                  tr(
                    '…and ${loose.length - 20} more',
                    '…e altre ${loose.length - 20}',
                  ),
                ),
            ],
            if (dups > 0 || order > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (dups > 0)
                      FilledButton.tonalIcon(
                        key: const Key('fix-duplicates'),
                        onPressed: () => _edit(
                          tr('Remove $dups duplicates', 'Togli $dups doppioni'),
                          _removeDuplicates,
                        ),
                        icon: const Icon(Icons.layers_clear),
                        label: Text(
                          tr(
                            'Remove the duplicates ($dups, the first stays)',
                            'Togli i doppioni ($dups, resta il primo)',
                          ),
                        ),
                      ),
                    if (order > 0)
                      FilledButton.tonalIcon(
                        key: const Key('fix-order'),
                        onPressed: () => _edit(
                          tr(
                            'Put the properties in order',
                            'Metti in ordine le proprietà',
                          ),
                          _fixOrder,
                        ),
                        icon: const Icon(Icons.sort),
                        label: Text(
                          tr(
                            'Properties after #EXTINF ($order)',
                            'Proprietà dopo #EXTINF ($order)',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    List<EditorRow> rows,
    EditorRow r,
  ) async {
    final changes = await showDialog<Map<String, String?>>(
      context: context,
      builder: (_) => _EntryDialog(row: r),
    );
    if (changes == null || changes.isEmpty) return;
    await _editRows(tr('Edit “${r.title}”', 'Modifica «${r.title}»'), rows, {
      r.index,
    }, _change(changes));
  }

  Future<void> _add(BuildContext context, int total) async {
    final v = await showDialog<Map<String, String?>>(
      context: context,
      builder: (_) => const _EntryDialog(),
    );
    if (v == null) return;
    final title = v['title'] ?? '';
    final url = v['url'] ?? '';
    final group = v['group'];
    await _edit(
      tr('Add “$title”', 'Aggiungi «$title»'),
      _addEntry(title, url, group),
    );
  }

  Widget _original(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tr(
              'The original playlists are never changed. Create a child: it '
                  'is a logical copy you can change as you like, and you can keep '
                  'it up to date with this one.',
              'Le playlist originali non si modificano mai. Crea una figlia: '
                  'è una copia logica che puoi cambiare a piacere, e la puoi '
                  'tenere aggiornata con questa.',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('editor-export-original'),
            onPressed: () =>
                showExportDialog(context, _lib, widget.source, seen: false),
            icon: const Icon(Icons.file_download_outlined),
            label: Text(tr('Export a copy', 'Esporta una copia')),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            key: const Key('editor-create-child'),
            onPressed: () =>
                showCreateChildDialog(context, _lib, parents: {_id}),
            icon: const Icon(Icons.account_tree_outlined),
            label: Text(
              tr(
                'Create a child to edit it',
                'Crea una figlia per modificarla',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Undo/Redo with the name of the action in the tooltip.
class _UndoButton extends StatelessWidget {
  const _UndoButton({
    super.key,
    required this.icon,
    required this.verb,
    required this.label,
    required this.onPressed,
    required this.shortcut,
  });

  final IconData icon;
  final String verb;
  final String shortcut;
  final String? label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.outlined(
    tooltip: label == null
        ? tr(
            'Nothing to ${verb.toLowerCase()}',
            'Niente da ${verb.toLowerCase()}',
          )
        : '$verb: $label ($shortcut)',
    icon: Icon(icon),
    onPressed: label == null ? null : onPressed,
  );
}

/// Editing (with [row]) or adding (without) a channel. Returns only the changed
/// fields; an emptied field is `null` (attribute removed).
class _EntryDialog extends StatefulWidget {
  const _EntryDialog({this.row});

  final EditorRow? row;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    final keys = r == null
        ? const ['title', 'url', 'group']
        : [
            ...editableFields,
            for (final k in r.fields.keys)
              if (!editableFields.contains(k)) k,
          ];
    _fields = {
      for (final k in keys) k: TextEditingController(text: r?.fields[k] ?? ''),
    };
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final r = widget.row;
    final out = <String, String?>{};
    for (final MapEntry(:key, :value) in _fields.entries) {
      final v = value.text.trim().isEmpty ? null : value.text.trim();
      if (r == null || v != r.fields[key]) out[key] = v;
    }
    Navigator.pop(context, out);
  }

  bool get _changed => _fields.entries.any(
    (f) => f.value.text != (widget.row?.fields[f.key] ?? ''),
  );

  @override
  Widget build(BuildContext context) =>
      AskBeforeLeaving(changed: () => _changed, child: _window(context));

  Widget _window(BuildContext context) {
    final r = widget.row;
    final phone = MediaQuery.sizeOf(context).width < 600;
    final theme = Theme.of(context);
    final form = Form(
      key: _form,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          if (r?.missing ?? false)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                tr(
                  'This channel is gone from the parent: it stays here until you '
                      'delete it.',
                  'Questo canale è sparito dalla madre: qui resta finché non '
                      'lo elimini.',
                ),
              ),
            ),
          for (final MapEntry(:key, :value) in _fields.entries) ...[
            TextFormField(
              key: Key('entry-$key'),
              controller: value,
              autofocus: key == 'title',
              decoration: InputDecoration(
                labelText: _label(key),
                border: const OutlineInputBorder(),
                helperText: (r?.conflicts.contains(key) ?? false)
                    ? tr(
                        'Conflict, the parent has: ${r!.parentValues[key] ?? '(empty)'}',
                        'Conflitto, la madre ha: ${r.parentValues[key] ?? '(vuoto)'}',
                      )
                    : null,
                helperStyle: TextStyle(color: theme.colorScheme.error),
                suffixIcon: (r?.conflicts.contains(key) ?? false)
                    ? IconButton(
                        key: Key('entry-parent-$key'),
                        tooltip: tr(
                          'Use the parent\'s value',
                          'Usa il valore della madre',
                        ),
                        icon: const Icon(Icons.call_merge),
                        onPressed: () => setState(
                          () => value.text = r!.parentValues[key] ?? '',
                        ),
                      )
                    : null,
              ),
              validator: key == 'title' || key == 'url'
                  ? (v) => (v ?? '').trim().isEmpty
                        ? tr('Required', 'Obbligatorio')
                        : null
                  : null,
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
    final title = Text(
      r == null
          ? tr('New channel', 'Nuovo canale')
          : tr('Edit ${r.title}', 'Modifica ${r.title}'),
    );
    final save = FilledButton(
      key: const Key('entry-save'),
      onPressed: _save,
      child: Text(tr('Save', 'Salva')),
    );
    if (phone) {
      return Dialog.fullscreen(
        child: PageScaffold(
          appBar: AppBar(
            title: title,
            leading: IconButton(
              tooltip: tr('Undo', 'Annulla'),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.maybePop(context),
            ),
            actions: [save, const SizedBox(width: 8)],
          ),
          body: form,
        ),
      );
    }
    return AlertDialog(
      title: title,
      contentPadding: EdgeInsets.zero,
      content: SizedBox(width: 520, child: form),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        save,
      ],
    );
  }

  static String _label(String f) => switch (f) {
    'title' => tr('Name', 'Nome'),
    'url' => tr('Stream address', 'Indirizzo dello stream'),
    'group' => tr('Group', 'Gruppo'),
    _ => fieldLabel(f),
  };
}

enum _BulkKind { group, prefix, find, headers, delete }

sealed class _Spec {
  const _Spec(this.key, this.label);
  final String key;
  final String label;
}

final class _Text extends _Spec {
  const _Text(super.key, super.label, {this.hint});
  final String? hint;
}

final class _Switch extends _Spec {
  const _Switch(super.key, super.label);
}

final class _Choice extends _Spec {
  const _Choice(super.key, super.label, this.options);
  final Map<String, String> options;
}

/// Small form for bulk edits: returns texts and choices by key (`null` if
/// cancelled).
class _FormDialog extends StatefulWidget {
  const _FormDialog(this.title, this.specs, this.note);

  final String title;
  final List<_Spec> specs;
  final String? note;

  static Future<Map<String, Object>?> show(
    BuildContext context,
    String title,
    List<_Spec> specs, {
    String? note,
  }) => showDialog<Map<String, Object>>(
    context: context,
    builder: (_) => _FormDialog(title, specs, note),
  );

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  late final Map<String, Object> _values = {
    for (final s in widget.specs)
      s.key: switch (s) {
        _Text() => '',
        _Switch() => false,
        _Choice(:final options) => options.keys.first,
      },
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.note case final n?)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(n)),
          for (final (i, s) in widget.specs.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: switch (s) {
                _Text(:final hint) => TextField(
                  key: Key('bulk-${s.key}'),
                  autofocus: i == 0,
                  decoration: InputDecoration(
                    labelText: s.label,
                    helperText: hint,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) => _values[s.key] = v,
                ),
                _Switch() => SwitchListTile(
                  key: Key('bulk-${s.key}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.label),
                  value: _values[s.key]! as bool,
                  onChanged: (v) => setState(() => _values[s.key] = v),
                ),
                _Choice(:final options) => DropdownButtonFormField<String>(
                  key: Key('bulk-${s.key}'),
                  initialValue: _values[s.key]! as String,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: s.label,
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final MapEntry(:key, :value) in options.entries)
                      DropdownMenuItem(value: key, child: Text(value)),
                  ],
                  onChanged: (v) => setState(() => _values[s.key] = v!),
                ),
              },
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        key: const Key('bulk-ok'),
        onPressed: () => Navigator.pop(context, _values),
        child: Text(tr('Apply', 'Applica')),
      ),
    ],
  );
}
