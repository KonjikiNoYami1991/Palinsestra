// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'context_menu.dart';
import 'editor_tools.dart';
import 'export_dialog.dart';
import 'family_view.dart';
import 'version_history_page.dart';

/// Scheda "Editor": tabella dei canali di una playlist figlia, con ricerca,
/// filtri, modifica, aggiunta, duplicazione, eliminazione, spostamento con
/// i pulsanti su/giù (niente trascinamento obbligatorio, va col telecomando)
/// e annulla/ripeti illimitati. Le playlist originali non si toccano mai:
/// per modificarle si crea una figlia.

// Le modifiche girano nel processo in background: vanno costruite fuori dal
// widget, così la funzione non si porta dietro lo stato dell'interfaccia
// (che non si può spedire).
void Function(DerivedState) _move(int i, int to) =>
    (s) => s.moveEntryTo(i, to);
void Function(DerivedState) _duplicate(int i) =>
    (s) => s.duplicateEntry(i);
void Function(DerivedState) _remove(Set<int> ii) =>
    (s) => s.removeEntries(ii);
void Function(DerivedState) _removeDuplicates() =>
    (s) => s.removeDuplicates();
void Function(DerivedState) _fixOrder() =>
    (s) => s.fixDirectiveOrder();
void Function(DerivedState) _bulkGroup(Set<int> ii, String g) =>
    (s) => s.setGroupOf(ii, g);
void Function(DerivedState) _bulkPrefix(Set<int> ii, String rm, String add) =>
    (s) => s.changePrefix(ii, remove: rm, add: add);
void Function(DerivedState) _bulkFind(
  Set<int> ii,
  String field,
  String find,
  String replace, {
  required bool regex,
  required bool caseSensitive,
}) =>
    (s) => s.findReplace(
      ii,
      field: field,
      find: find,
      replace: replace,
      regex: regex,
      caseSensitive: caseSensitive,
    );
void Function(DerivedState) _bulkHeaders(
  Set<int> ii,
  String? ua,
  String? ref,
) =>
    (s) => s.setHttpHeaders(ii, userAgent: ua, referrer: ref);
void Function(DerivedState) _change(int i, Map<String, String?> changes) =>
    (s) => s.editEntry(i, changes);
void Function(DerivedState) _addEntry(String title, String url, String? g) =>
    (s) => s.addNewEntry(title: title, url: url, group: g);

enum _Filter {
  all('Tutti'),
  conflicts('Conflitti'),
  missing('Spariti dalla madre'),
  autonomous('Aggiunti da te'),
  problems('Problemi');

  const _Filter(this.label);
  final String label;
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
  int _seq = 0;
  final _query = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'editor-search');
  var _filter = _Filter.all;
  String? _group;

  /// Voci scelte per le modifiche in massa (senza scelta: quelle visibili).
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
    final v = await _lib.editorView(_id);
    if (!mounted || seq != _seq) return;
    setState(() {
      _view = v;
      _loaded = true;
      _issues = {};
      for (final i in v?.issues ?? const <EditorIssue>[]) {
        if (i.index case final n?) (_issues[n] ??= []).add(i);
      }
      final total = v?.rows.length ?? 0;
      _selected.removeWhere((i) => i >= total);
    });
  }

  /// Esegue una modifica; gli errori (nome vuoto…) diventano un avviso.
  /// Le modifiche che spostano le voci azzerano la scelta.
  Future<void> _edit(
    String label,
    void Function(DerivedState) op, {
    bool keepSelection = false,
  }) async {
    try {
      final changed = await _lib.editDerived(_id, label, op);
      if (!changed) {
        _say('Nessun canale cambiato');
      } else if (!keepSelection && mounted) {
        setState(_selected.clear);
      }
    } on ArgumentError catch (e) {
      _say('${e.message}');
    } catch (e) {
      _say('Modifica non riuscita: $e');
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

  /// Ultima riga spuntata: con Maiusc si sceglie l'intervallo da lì.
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

  /// Voci su cui agisce una modifica in massa.
  Set<int> _targets(List<EditorRow> visible) => _selected.isNotEmpty
      ? {..._selected}
      : {for (final r in visible) r.index};

  @override
  Widget build(BuildContext context) {
    if (widget.source.kind != SourceKind.derived) return _original(context);
    final view = _view;
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    if (view == null) {
      return const Center(child: Text('Questa figlia non esiste più.'));
    }
    final rows = view.rows;
    final visible = _visible(rows);
    final groups = {for (final r in rows) ?r.group}.toList()..sort();
    if (_group != null && !groups.contains(_group)) _group = null;
    final names = {for (final s in _lib.sources) s.id: s.name};
    // Un'unica area che scorre: sul telefono la barra degli strumenti esce
    // di scena e lascia spazio ai canali.
    return Focus(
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
                        labelText: 'Cerca (nome, gruppo, tvg-id, indirizzo)',
                        border: const OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Svuota la ricerca',
                                icon: const Icon(Icons.clear),
                                onPressed: () => setState(_query.clear),
                              ),
                      ),
                    ),
                  ),
                  _UndoButton(
                    key: const Key('editor-undo'),
                    icon: Icons.undo,
                    verb: 'Annulla',
                    shortcut: 'Ctrl+Z',
                    label: view.undoLabel,
                    onPressed: () => _undo(),
                  ),
                  _UndoButton(
                    key: const Key('editor-redo'),
                    icon: Icons.redo,
                    verb: 'Ripeti',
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
                    label: const Text('Cronologia'),
                  ),
                  FilledButton.icon(
                    key: const Key('editor-add'),
                    onPressed: () => _add(context, rows.length),
                    icon: const Icon(Icons.add),
                    label: const Text('Aggiungi canale'),
                  ),
                  _bulkMenu(context, visible),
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
                      hint: const Text('Tutti i gruppi'),
                      items: [
                        const DropdownMenuItem(child: Text('Tutti i gruppi')),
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
                  '${visible.length} di ${rows.length} canali'
                  '${_selected.isEmpty ? '' : ' · ${_selected.length} scelti'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            if (_filter == _Filter.problems) _problemsHeader(context, view),
          ])
            SliverToBoxAdapter(child: w),
          if (visible.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text('Nessun canale con questi filtri.')),
            )
          else
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) =>
                  _row(context, visible[i], rows.length, names, visible),
            ),
        ],
      ),
    );
  }

  /// Scorciatoie da tastiera (computer). Dentro un campo di testo lasciamo
  /// fare al campo: Ctrl+Z annulla il testo, Canc cancella un carattere.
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
      _bulk(context, {..._selected}, _BulkKind.delete);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _undo({bool redo = false}) async {
    setState(_selected.clear);
    await _lib.undoEdit(_id, redo: redo);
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
    int total,
    Map<String, String> names,
    List<EditorRow> visible,
  ) {
    final theme = Theme.of(context);
    final origin = r.parentId == null
        ? 'aggiunto da te'
        : 'da ${names[r.parentId] ?? r.parentId}';
    final details = [
      ?r.group,
      if (r.fields['attr:tvg-id'] case final id? when id.isNotEmpty)
        'tvg-id $id',
      origin,
    ].join(' · ');
    final i = r.index;
    final t = r.title;
    // Gli stati sono scritti, non solo colorati (accessibilità).
    final warnings = [
      if (r.conflicts.isNotEmpty)
        'Conflitto: ${r.conflicts.map(fieldLabel).join(', ')}',
      if (r.missing) 'Sparito dalla madre',
      for (final p in _issues[i] ?? const <EditorIssue>[]) p.toString(),
    ];
    void run(String action) => switch (action) {
      'edit' => _open(context, r),
      'dup' => _edit('Duplica «$t»', _duplicate(i)),
      'del' => _edit('Elimina «$t»', _remove({i})),
      _ => null,
    };
    const actions = [
      ('edit', 'Modifica'),
      ('dup', 'Duplica'),
      ('del', 'Elimina'),
    ];
    return ContextArea(
      longPress: true,
      items: () => [
        for (final (action, label) in actions)
          contextItem(label, () => run(action)),
        const PopupMenuDivider(),
        contextItem(
          'Sposta su',
          i == 0 ? null : () => _edit('Sposta «$t»', _move(i, i - 1)),
        ),
        contextItem(
          'Sposta giù',
          i >= total - 1 ? null : () => _edit('Sposta «$t»', _move(i, i + 1)),
        ),
        contextItem(
          _selected.contains(i) ? 'Togli dalla scelta' : 'Scegli',
          () => _select(i, !_selected.contains(i), visible),
        ),
      ],
      child: ListTile(
        key: Key('editor-row-$i'),
        leading: Checkbox(
          key: Key('editor-select-$i'),
          value: _selected.contains(i),
          semanticLabel: 'Scegli $t',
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
        onTap: () => _open(context, r),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('editor-up-$i'),
              tooltip: 'Sposta su $t',
              icon: const Icon(Icons.arrow_upward),
              onPressed: i == 0
                  ? null
                  : () => _edit('Sposta «$t»', _move(i, i - 1)),
            ),
            IconButton(
              key: Key('editor-down-$i'),
              tooltip: 'Sposta giù $t',
              icon: const Icon(Icons.arrow_downward),
              onPressed: i >= total - 1
                  ? null
                  : () => _edit('Sposta «$t»', _move(i, i + 1)),
            ),
            PopupMenuButton<String>(
              key: Key('editor-menu-$i'),
              tooltip: 'Altre azioni per $t',
              onSelected: run,
              itemBuilder: (_) => [
                for (final (action, label) in actions)
                  PopupMenuItem(value: action, child: Text(label)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Pulsante "In massa": agisce sui canali scelti o, se nessuno è
  /// scelto, su quelli visibili con i filtri attuali.
  Widget _bulkMenu(BuildContext context, List<EditorRow> visible) {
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
          label: Text(all ? 'Nessuno' : 'Scegli i visibili'),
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
                  ? 'Su tutti i visibili ($n)'
                  : 'Sui scelti ($n)',
            ),
          ),
          menuChildren: [
            MenuItemButton(
              key: const Key('bulk-group'),
              onPressed: () => _bulk(context, targets, _BulkKind.group),
              child: const Text('Cambia gruppo…'),
            ),
            MenuItemButton(
              key: const Key('bulk-prefix'),
              onPressed: () => _bulk(context, targets, _BulkKind.prefix),
              child: const Text('Prefisso del nome…'),
            ),
            MenuItemButton(
              key: const Key('bulk-find'),
              onPressed: () => _bulk(context, targets, _BulkKind.find),
              child: const Text('Trova e sostituisci…'),
            ),
            MenuItemButton(
              key: const Key('bulk-headers'),
              onPressed: () => _bulk(context, targets, _BulkKind.headers),
              child: const Text('Header HTTP…'),
            ),
            MenuItemButton(
              key: const Key('bulk-delete'),
              onPressed: () => _bulk(context, targets, _BulkKind.delete),
              child: const Text('Elimina…'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _bulk(BuildContext context, Set<int> ii, _BulkKind kind) async {
    final n = ii.length;
    final on = n == 1 ? '1 canale' : '$n canali';
    switch (kind) {
      case _BulkKind.group:
        final v = await _FormDialog.show(context, 'Gruppo di $on', const [
          _Text('group', 'Nuovo gruppo', hint: 'Vuoto = senza gruppo'),
        ]);
        if (v == null) return;
        await _edit(
          'Gruppo di $on',
          _bulkGroup(ii, v['group'] as String),
          keepSelection: true,
        );
      case _BulkKind.prefix:
        final v = await _FormDialog.show(context, 'Prefisso di $on', const [
          _Text(
            'remove',
            'Togli dall\'inizio',
            hint: 'Es. IT: (senza maiuscole)',
          ),
          _Text('add', 'Aggiungi all\'inizio', hint: 'Es. Italia | '),
        ]);
        if (v == null) return;
        await _edit(
          'Prefisso di $on',
          _bulkPrefix(ii, v['remove'] as String, v['add'] as String),
          keepSelection: true,
        );
      case _BulkKind.find:
        final v = await _FormDialog.show(context, 'Trova e sostituisci', [
          const _Choice('field', 'Dove', {
            'title': 'Nome',
            'group': 'Gruppo',
            'url': 'Indirizzo',
            'attr:tvg-id': 'tvg-id',
            'attr:tvg-name': 'tvg-name',
            'attr:tvg-logo': 'tvg-logo',
          }),
          const _Text('find', 'Trova'),
          const _Text(
            'replace',
            'Sostituisci con',
            hint: r'Con le espressioni: $1, $2…',
          ),
          const _Switch('regex', 'Espressione regolare'),
          const _Switch('case', 'Distingui maiuscole e minuscole'),
        ], note: 'Su $on. Un nome o un indirizzo non può restare vuoto.');
        if (v == null) return;
        await _edit(
          'Trova e sostituisci su $on',
          _bulkFind(
            ii,
            v['field'] as String,
            v['find'] as String,
            v['replace'] as String,
            regex: v['regex'] as bool,
            caseSensitive: v['case'] as bool,
          ),
          keepSelection: true,
        );
      case _BulkKind.headers:
        final v = await _FormDialog.show(context, 'Header HTTP di $on', const [
          _Text('ua', 'User-Agent', hint: 'Vuoto = lascia com\'è'),
          _Text('ref', 'Referer', hint: 'Vuoto = lascia com\'è'),
          _Switch('clear', 'Togli User-Agent e Referer'),
        ], note: 'Scritti come #EXTVLCOPT, letti da questo lettore e da Kodi.');
        if (v == null) return;
        final clear = v['clear'] as bool;
        String? val(String k) {
          final s = (v[k] as String).trim();
          return clear ? '' : (s.isEmpty ? null : s);
        }
        await _edit(
          'Header HTTP di $on',
          _bulkHeaders(ii, val('ua'), val('ref')),
          keepSelection: true,
        );
      case _BulkKind.delete:
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Eliminare $on?'),
            content: const Text(
              'Spariscono solo da questa figlia; puoi annullare.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No'),
              ),
              FilledButton(
                key: const Key('bulk-delete-confirm'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Elimina'),
              ),
            ],
          ),
        );
        if (ok ?? false) await _edit('Elimina $on', _remove(ii));
    }
  }

  /// Righe che non appartengono a nessun canale e guida mancante.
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
              const Text(
                'Nessuna guida caricata: i tvg-id non sono stati controllati.',
              ),
            if (loose.isNotEmpty) ...[
              Text(
                'Righe senza canale (${loose.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final i in loose.take(20)) Text(i.detail),
              if (loose.length > 20) Text('…e altre ${loose.length - 20}'),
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
                        onPressed: () =>
                            _edit('Togli $dups doppioni', _removeDuplicates()),
                        icon: const Icon(Icons.layers_clear),
                        label: Text('Togli i doppioni ($dups, resta il primo)'),
                      ),
                    if (order > 0)
                      FilledButton.tonalIcon(
                        key: const Key('fix-order'),
                        onPressed: () => _edit(
                          'Metti in ordine le proprietà',
                          _fixOrder(),
                          keepSelection: true,
                        ),
                        icon: const Icon(Icons.sort),
                        label: Text('Proprietà dopo #EXTINF ($order)'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, EditorRow r) async {
    final changes = await showDialog<Map<String, String?>>(
      context: context,
      builder: (_) => _EntryDialog(row: r),
    );
    if (changes == null || changes.isEmpty) return;
    final i = r.index;
    await _edit(
      'Modifica «${r.title}»',
      _change(i, changes),
      keepSelection: true,
    );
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
    await _edit('Aggiungi «$title»', _addEntry(title, url, group));
  }

  Widget _original(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Le playlist originali non si modificano mai. Crea una figlia: '
            'è una copia logica che puoi cambiare a piacere, e la puoi '
            'tenere aggiornata con questa.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('editor-export-original'),
            onPressed: () =>
                showExportDialog(context, _lib, widget.source, seen: false),
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Esporta una copia'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            key: const Key('editor-create-child'),
            onPressed: () =>
                showCreateChildDialog(context, _lib, parents: {_id}),
            icon: const Icon(Icons.account_tree_outlined),
            label: const Text('Crea una figlia per modificarla'),
          ),
        ],
      ),
    ),
  );
}

/// Annulla/Ripeti con il nome dell'azione nel suggerimento.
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
        ? 'Niente da ${verb.toLowerCase()}'
        : '$verb: $label ($shortcut)',
    icon: Icon(icon),
    onPressed: label == null ? null : onPressed,
  );
}

/// Modifica (con [row]) o aggiunta (senza) di un canale. Restituisce i soli
/// campi cambiati; un campo svuotato vale `null` (attributo tolto).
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

  @override
  Widget build(BuildContext context) {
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
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Questo canale è sparito dalla madre: qui resta finché non '
                'lo elimini.',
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
                    ? 'Conflitto, la madre ha: ${r!.parentValues[key] ?? '(vuoto)'}'
                    : null,
                helperStyle: TextStyle(color: theme.colorScheme.error),
                suffixIcon: (r?.conflicts.contains(key) ?? false)
                    ? IconButton(
                        key: Key('entry-parent-$key'),
                        tooltip: 'Usa il valore della madre',
                        icon: const Icon(Icons.call_merge),
                        onPressed: () => setState(
                          () => value.text = r!.parentValues[key] ?? '',
                        ),
                      )
                    : null,
              ),
              validator: key == 'title' || key == 'url'
                  ? (v) => (v ?? '').trim().isEmpty ? 'Obbligatorio' : null
                  : null,
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
    final title = Text(r == null ? 'Nuovo canale' : 'Modifica ${r.title}');
    final save = FilledButton(
      key: const Key('entry-save'),
      onPressed: _save,
      child: const Text('Salva'),
    );
    if (phone) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: title,
            leading: IconButton(
              tooltip: 'Annulla',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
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
          child: const Text('Annulla'),
        ),
        save,
      ],
    );
  }

  static String _label(String f) => switch (f) {
    'title' => 'Nome',
    'url' => 'Indirizzo dello stream',
    'group' => 'Gruppo',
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

/// Piccolo modulo per le modifiche in massa: restituisce testo e scelte
/// per chiave (`null` se annullato).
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
        child: const Text('Annulla'),
      ),
      FilledButton(
        key: const Key('bulk-ok'),
        onPressed: () => Navigator.pop(context, _values),
        child: const Text('Applica'),
      ),
    ],
  );
}
