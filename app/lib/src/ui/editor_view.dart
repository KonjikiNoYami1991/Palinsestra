// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../backend.dart';
import '../library_controller.dart';
import 'family_view.dart';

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
void Function(DerivedState) _remove(int i) =>
    (s) => s.removeEntries({i});
void Function(DerivedState) _change(int i, Map<String, String?> changes) =>
    (s) => s.editEntry(i, changes);
void Function(DerivedState) _addEntry(String title, String url, String? g) =>
    (s) => s.addNewEntry(title: title, url: url, group: g);

enum _Filter {
  all('Tutti'),
  conflicts('Conflitti'),
  missing('Spariti dalla madre'),
  autonomous('Aggiunti da te');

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
  var _filter = _Filter.all;
  String? _group;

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
    });
  }

  /// Esegue una modifica; gli errori (nome vuoto…) diventano un avviso.
  Future<void> _edit(String label, void Function(DerivedState) op) async {
    try {
      await _lib.editDerived(_id, label, op);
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
          })
        r,
  ];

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
    return Column(
      children: [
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
                label: view.undoLabel,
                onPressed: () => _lib.undoEdit(_id),
              ),
              _UndoButton(
                key: const Key('editor-redo'),
                icon: Icons.redo,
                verb: 'Ripeti',
                label: view.redoLabel,
                onPressed: () => _lib.undoEdit(_id, redo: true),
              ),
              FilledButton.icon(
                key: const Key('editor-add'),
                onPressed: () => _add(context, rows.length),
                icon: const Icon(Icons.add),
                label: const Text('Aggiungi canale'),
              ),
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
              '${visible.length} di ${rows.length} canali',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? const Center(child: Text('Nessun canale con questi filtri.'))
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, i) =>
                      _row(context, visible[i], rows.length, names),
                ),
        ),
      ],
    );
  }

  int _count(List<EditorRow> rows, _Filter f) => switch (f) {
    _Filter.all => rows.length,
    _Filter.conflicts => rows.where((r) => r.conflicts.isNotEmpty).length,
    _Filter.missing => rows.where((r) => r.missing).length,
    _Filter.autonomous => rows.where((r) => r.autonomous).length,
  };

  Widget _row(
    BuildContext context,
    EditorRow r,
    int total,
    Map<String, String> names,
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
    return ListTile(
      key: Key('editor-row-$i'),
      leading: r.conflicts.isNotEmpty
          ? Tooltip(
              message: 'In conflitto con la madre',
              child: Icon(Icons.call_split, color: theme.colorScheme.error),
            )
          : r.missing
          ? const Tooltip(
              message: 'Sparito dalla madre',
              child: Icon(Icons.help_outline),
            )
          : Icon(r.autonomous ? Icons.edit_note : Icons.live_tv_outlined),
      title: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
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
            onSelected: (a) => switch (a) {
              'edit' => _open(context, r),
              'dup' => _edit('Duplica «$t»', _duplicate(i)),
              'del' => _edit('Elimina «$t»', _remove(i)),
              _ => null,
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Modifica')),
              PopupMenuItem(value: 'dup', child: Text('Duplica')),
              PopupMenuItem(value: 'del', child: Text('Elimina')),
            ],
          ),
        ],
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
    await _edit('Modifica «${r.title}»', _change(i, changes));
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
  });

  final IconData icon;
  final String verb;
  final String? label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.outlined(
    tooltip: label == null
        ? 'Niente da ${verb.toLowerCase()}'
        : '$verb: $label',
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
