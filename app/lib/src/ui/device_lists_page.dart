// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart' show XtreamLogin;
import 'package:material_ui/material_ui.dart';

import '../device_manager.dart';
import 'device_history_page.dart';

typedef _Json = Map<String, Object?>;

/// Playlist di un dispositivo collegato e, scendendo, i gruppi e i canali di
/// una playlist. Come la pagina `tv/remote/`, ma dentro l'app.
class DeviceListsPage extends StatefulWidget {
  const DeviceListsPage({
    super.key,
    required this.manager,
    required this.device,
    this.list,
    this.parent,
    this.group,
    this.title,
  });

  final DeviceManager manager;
  final ManagedDevice device;

  /// Playlist aperta (`null`: il loro elenco).
  final String? list;

  /// Gruppo di cui si vedono i sottogruppi.
  final String? parent;

  /// Gruppo di cui si vedono i canali.
  final String? group;
  final String? title;

  @override
  State<DeviceListsPage> createState() => _DeviceListsPageState();
}

/// Riga dell'elenco: playlist, gruppo o canale.
class _Row {
  const _Row({
    required this.key,
    required this.name,
    this.note,
    this.bad = false,
    this.on,
    this.number,
    this.sub = false,
  });

  final String key;
  final String name;
  final String? note;
  final bool bad;

  /// Accesa o spenta (`null`: niente interruttore).
  final bool? on;
  final num? number;
  final bool sub;
}

class _DeviceListsPageState extends State<DeviceListsPage> {
  final _search = TextEditingController();
  Timer? _typing;
  Timer? _follow;
  _Json? _state;
  List<_Row> _rows = const [];
  int _total = 0;
  int _of = 0;
  String? _error;
  bool _loading = true;
  int _pending = 0;
  Future<void> _queue = Future.value();

  bool get _atLists => widget.list == null;
  bool get _atList =>
      !_atLists && widget.parent == null && widget.group == null;
  bool get _atChannels => widget.group != null;

  List<_Json> get _lists => switch (_state?['lists']) {
    final List<Object?> all => all.whereType<_Json>().toList(),
    _ => const [],
  };
  _Json? get _list => _lists.where((l) => l['id'] == widget.list).firstOrNull;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _follow?.cancel();
    _search.dispose();
    super.dispose();
  }

  static String _channels(Object? n) => n == 1 ? '1 canale' : '$n canali';

  static String _about(_Json list, bool loading) => switch (list) {
    {'enabled': false} => 'Spenta',
    {'error': final String error} => error,
    {'count': final int n} => _channels(n),
    _ => loading ? 'Si sta caricando…' : 'Non ancora caricata',
  };

  Future<_Json> _call(String path, [_Json? data]) =>
      widget.manager.call(widget.device, 'api/$path', data);

  _Json _where(_Json data) => {
    'id': ?widget.list,
    'in': ?widget.parent,
    'group': ?widget.group,
    ...data,
  };

  Future<void> _load({bool more = false}) async {
    final q = _search.text.trim();
    try {
      _state = await _call('state');
      if (_atLists) {
        _rows = [
          for (final l in _lists)
            _Row(
              key: '${l['id']}',
              name: '${l['name']}',
              note: _about(l, _state?['loading'] == true),
              bad: l['enabled'] == true && l['error'] != null,
              on: l['enabled'] == true,
            ),
        ];
        _total = _of = _rows.length;
      } else if (_list?['enabled'] == false) {
        _rows = const [];
        _total = _of = 0;
      } else {
        // Dopo una modifica si rilegge quanto era a schermo.
        final want = more ? _rows.length + 1 : _rows.length;
        final next = more ? [..._rows] : <_Row>[];
        while (true) {
          final answer = await _call(
            _atChannels ? 'channels' : 'groups',
            _where({'q': q, 'from': next.length}),
          );
          final items = answer['items'];
          if (items is! List) break;
          for (final i in items.whereType<_Json>()) {
            next.add(
              _Row(
                key: '${i['key']}',
                name: '${i['name']}',
                note: _atChannels ? null : _channels(i['count']),
                on: _atChannels ? null : i['shown'] == true,
                number: i['number'] as num?,
                sub: i['sub'] == true,
              ),
            );
          }
          _total = answer['total'] as int? ?? next.length;
          _of = answer['of'] as int? ?? _total;
          if (items.isEmpty || next.length >= want || next.length >= _total) {
            break;
          }
        }
        if (q != _search.text.trim()) return;
        _rows = next;
      }
      _error = null;
    } on DeviceException catch (e) {
      _error = e.message;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    // Un aggiornamento in corso si segue finché finisce.
    _follow?.cancel();
    if (_state?['loading'] == true) {
      _follow = Timer(const Duration(seconds: 2), _load);
    }
  }

  /// Una modifica alla volta, poi si rilegge.
  Future<bool> _change(String path, _Json data, {String? done, _Undo? undo}) {
    final result = _queue.then((_) async {
      try {
        _state = await _call(path, data);
        if (mounted) _say(done, undo);
        return true;
      } on DeviceException catch (e) {
        if (mounted) _say(e.message);
        return false;
      }
    });
    setState(() => _pending++);
    _queue = result.then((_) async {
      if (--_pending == 0 && mounted) await _load();
    });
    return result;
  }

  void _say(String? text, [_Undo? undo]) {
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    if (text == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Annulla',
                onPressed: () => unawaited(_change(undo.path, undo.data)),
              ),
      ),
    );
  }

  void _toggle(_Row row, bool on) {
    _replace(row, on);
    unawaited(
      _atLists
          ? _change('edit', {'id': row.key, 'enabled': on})
          : _change('show', _where({'key': row.key, 'shown': on})),
    );
  }

  void _replace(_Row row, bool on) => setState(() {
    _rows = [
      for (final r in _rows)
        r == row
            ? _Row(key: r.key, name: r.name, note: r.note, on: on, sub: r.sub)
            : r,
    ];
  });

  void _move(_Row row, int to) {
    final from = _rows.indexOf(row);
    final searching = _search.text.trim().isNotEmpty;
    (String, _Json) send(int n) => _atLists
        ? ('move', {'id': row.key, 'to': n})
        : ('place', _where({'key': row.key, 'to': n}));
    if (!searching && to >= 0) {
      setState(() {
        final all = [..._rows]..removeAt(from);
        _rows = all..insert(to, row);
      });
    }
    final (path, data) = send(to);
    final (backPath, back) = send(from);
    unawaited(
      _change(
        path,
        data,
        done: 'Spostato «${row.name}»',
        // Il posto di prima si conosce solo guardando l'elenco intero.
        undo: searching ? null : (path: backPath, data: back),
      ),
    );
  }

  void _open(_Row row) => unawaited(
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceListsPage(
              manager: widget.manager,
              device: widget.device,
              list: widget.list ?? row.key,
              parent: !_atLists && row.sub ? row.key : null,
              group: !_atLists && !row.sub ? row.key : null,
              title: row.name,
            ),
          ),
        )
        .then((_) => mounted ? _load() : null),
  );

  void _history() => unawaited(
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceHistoryPage(
              call: _call,
              list: widget.list,
              title: _atLists
                  ? 'Cronologia dell\'ordine'
                  : 'Cronologia di «${_list?['name'] ?? widget.title}»',
            ),
          ),
        )
        .then((_) => mounted ? _load() : null),
  );

  Future<void> _edit([_Json? list]) async {
    final data = await showDialog<_Json>(
      context: context,
      builder: (_) => _ListDialog(list: list, guide: _state?['guide'] == true),
    );
    if (data == null || !mounted) return;
    _say('Controllo la lista…');
    await _change(
      list == null ? 'add' : 'edit',
      {...data, 'id': ?list?['id']},
      done: list == null
          ? 'Aggiunta: tocca la lista per scegliere i gruppi'
          : 'Salvato',
    );
  }

  Future<void> _remove(_Json list) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Togliere «${list['name']}»?'),
        content: Text('Sparisce da ${widget.device.name}, non da questa app.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Togli'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (await _change('remove', {'id': list['id']}) && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 300), () {
      _rows = const [];
      unawaited(_load());
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final q = _search.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? 'Playlist su ${widget.device.name}'),
        actions: [
          if (_state?['history'] == true && (_atLists || _atList))
            IconButton(
              key: const ValueKey('device-history'),
              tooltip: _atLists ? 'Cronologia dell\'ordine' : 'Cronologia',
              icon: const Icon(Icons.history),
              onPressed: _history,
            ),
          if (_atLists)
            IconButton(
              tooltip: 'Aggiorna tutte',
              icon: const Icon(Icons.refresh),
              onPressed: _state == null || _state?['loading'] == true
                  ? null
                  : () => _change('refresh', {}),
            ),
          if (_atList && list != null) ...[
            IconButton(
              tooltip: 'Modifica',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(list),
            ),
            IconButton(
              tooltip: 'Togli',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _remove(list),
            ),
          ],
        ],
        bottom: _pending > 0 || _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      floatingActionButton: _atLists && _state != null
          ? FloatingActionButton.extended(
              onPressed: _edit,
              icon: const Icon(Icons.add),
              label: const Text('Aggiungi playlist'),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('Riprova'),
                  ),
                ],
              ),
            ),
          if (_atList && list != null && list['enabled'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _SortField(
                value: '${list['sort']}',
                orders: _state?['orders'],
                onChanged: (sort) => _change('sort', {
                  'id': list['id'],
                  'sort': sort,
                }, done: 'Ordine cambiato'),
              ),
            ),
          if (!_atLists && (q.isNotEmpty || _of > 11))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  labelText: 'Cerca',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: _typed,
              ),
            ),
          if (!_atLists && _of > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!_atChannels) ...[
                    OutlinedButton(
                      onPressed: () =>
                          _change('show', _where({'q': q, 'shown': true})),
                      child: Text(
                        q.isEmpty ? 'Mostra tutti' : 'Mostra trovati',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          _change('show', _where({'q': q, 'shown': false})),
                      child: Text(
                        q.isEmpty ? 'Nascondi tutti' : 'Nascondi trovati',
                      ),
                    ),
                  ],
                  if (q.isEmpty)
                    OutlinedButton(
                      onPressed: () => _change(
                        'place',
                        _where({'reset': true}),
                        done: 'Ordine originale',
                      ),
                      child: const Text('Ordine originale'),
                    ),
                ],
              ),
            ),
          Expanded(child: _body(q)),
        ],
      ),
    );
  }

  Widget _body(String q) {
    if (_rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _loading || _error != null
                ? ''
                : _atLists
                ? 'Nessuna playlist su questo dispositivo.'
                : _list?['enabled'] == false
                ? 'Accendi la playlist per scegliere gruppi e canali.'
                : q.isEmpty
                ? 'Qui non c\'è niente.'
                : 'Nessun risultato.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final more = _rows.length < _total;
    return ReorderableListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 88),
      buildDefaultDragHandles: false,
      itemCount: _rows.length,
      onReorderItem: (from, to) => _move(_rows[from], to),
      footer: more
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton(
                onPressed: () => _load(more: true),
                child: Text('Mostra altri (${_rows.length} di $_total)'),
              ),
            )
          : null,
      itemBuilder: (context, i) => _tile(i, q.isEmpty),
    );
  }

  Widget _tile(int i, bool whole) {
    final row = _rows[i];
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: ValueKey(row.key),
      onTap: _atChannels || row.on == false && !_atLists
          ? null
          : () => _open(row),
      leading: whole
          ? ReorderableDragStartListener(
              index: i,
              child: Tooltip(
                message: 'Trascina per spostare',
                child: Icon(
                  Icons.drag_indicator,
                  semanticLabel: 'Trascina ${row.name}',
                ),
              ),
            )
          : null,
      title: Text(
        row.number == null ? row.name : '${row.number}  ${row.name}',
        style: row.on == false ? TextStyle(color: scheme.outline) : null,
      ),
      subtitle: switch (row.note) {
        final note? => Text(
          note,
          style: row.bad ? TextStyle(color: scheme.error) : null,
        ),
        _ => null,
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (row.on case final on?)
            Semantics(
              label: row.name,
              child: Switch(value: on, onChanged: (v) => _toggle(row, v)),
            ),
          MenuAnchor(
            builder: (context, menu, _) => IconButton(
              tooltip: 'Sposta ${row.name}',
              icon: const Icon(Icons.swap_vert),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            ),
            menuChildren: [
              for (final (label, to, on) in [
                ('In cima', 0, i > 0 || !whole),
                ('Su', i - 1, whole && i > 0),
                ('Giù', i + 1, whole && i < _rows.length - 1),
                ('In fondo', -1, i < _total - 1 || !whole),
              ])
                if (on)
                  MenuItemButton(
                    onPressed: () => _move(row, to),
                    child: Text(label),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

typedef _Undo = ({String path, _Json data});

/// Ordine della lista o numeri del digitale terrestre, per paese e regione.
class _SortField extends StatelessWidget {
  const _SortField({
    required this.value,
    required this.orders,
    required this.onChanged,
  });

  final String value;
  final Object? orders;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final items = <String, (String, bool)>{'list': ('Come nella lista', false)};
    if (orders case final List<Object?> all) {
      for (final country in all) {
        if (country case {'items': final List<Object?> orders}) {
          for (final (i, o) in orders.indexed) {
            if (o case {'sort': final String sort, 'name': final String name}) {
              items[sort] = (i == 0 ? 'Numeri LCN: $name' : name, i > 0);
            }
          }
        }
      }
    }
    return DropdownButtonFormField<String>(
      key: ValueKey(value),
      initialValue: items.containsKey(value) ? value : 'list',
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Ordine e numeri dei canali',
      ),
      items: [
        for (final MapEntry(:key, value: (name, inner)) in items.entries)
          DropdownMenuItem(
            value: key,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: inner ? 16 : 0),
              child: Text(name),
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null && v != value) onChanged(v);
      },
    );
  }
}

/// Aggiunge una playlist al dispositivo, o ne modifica una.
class _ListDialog extends StatefulWidget {
  const _ListDialog({this.list, required this.guide});

  final _Json? list;

  /// Il dispositivo accetta il link di una guida.
  final bool guide;

  @override
  State<_ListDialog> createState() => _ListDialogState();
}

class _ListDialogState extends State<_ListDialog> {
  late String _type = '${widget.list?['type'] ?? 'm3u'}';
  final _fields = {
    for (final f in ['name', 'url', 'server', 'username', 'password', 'guide'])
      f: TextEditingController(),
  };
  bool _new = true;

  @override
  void initState() {
    super.initState();
    if (widget.list case final list?) {
      _new = false;
      _fields['name']!.text = '${list['name']}';
    }
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Un link `get.php` è un Xtream Codes: i campi si riempiono da soli.
  void _pasted(String text) {
    final login = _new ? XtreamLogin.fromLink(text) : null;
    if (login == null) return;
    setState(() {
      _type = 'xtream';
      _fields['server']!.text = '${login.base}';
      _fields['username']!.text = login.username;
      _fields['password']!.text = login.password;
      _fields['url']!.clear();
    });
  }

  void _done() {
    final names = [
      'name',
      if (_type == 'm3u') 'url',
      if (_type == 'xtream') ...['server', 'username', 'password'],
      if (widget.guide && _type != 'other') 'guide',
    ];
    final data = <String, Object?>{
      if (_new) 'type': _type,
      for (final f in names)
        if (_fields[f]!.text.trim() case final v when v.isNotEmpty) f: v,
    };
    if (data['url'] case final String url when !url.contains('://')) {
      data['url'] = 'http://$url';
    }
    Navigator.of(context).pop(data);
  }

  Widget _field(
    String name,
    String label, {
    String? hint,
    bool secret = false,
    ValueChanged<String>? onChanged,
  }) => TextField(
    key: Key('device-list-$name'),
    controller: _fields[name],
    obscureText: secret,
    autocorrect: false,
    decoration: InputDecoration(labelText: label, hintText: hint),
    onChanged: onChanged,
    onSubmitted: (_) => _done(),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_new ? 'Aggiungi una playlist' : 'Modifica la playlist'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_new)
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'm3u', label: Text('Link M3U')),
                ButtonSegment(value: 'xtream', label: Text('Xtream Codes')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            )
          else if (_type != 'other')
            const Text(
              'Indirizzi e password salvati non si possono rileggere: lascia '
              'vuoto ciò che non cambia.',
            ),
          if (_type == 'm3u')
            _field(
              'url',
              'Link della playlist',
              hint: 'https://…',
              onChanged: _pasted,
            ),
          if (_type == 'xtream') ...[
            _field('server', 'Server', hint: 'tv.esempio.it:8080'),
            _field('username', 'Utente'),
            _field('password', 'Password', secret: true),
          ],
          _field('name', _new ? 'Nome (facoltativo)' : 'Nome'),
          if (widget.guide && _type != 'other')
            _field(
              'guide',
              'Link della guida XMLTV (facoltativo)',
              hint: 'Di solito lo dice la lista',
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      FilledButton(onPressed: _done, child: Text(_new ? 'Aggiungi' : 'Salva')),
    ],
  );
}
