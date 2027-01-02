// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart' show Protection, XtreamLogin;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart' show DeviceException;
import 'app_menu.dart';
import 'device_history_page.dart';
import 'export_dialog.dart';
import 'list_import_page.dart';
import 'list_settings_page.dart';
import 'page_scaffold.dart';
import 'several_dialog.dart';
import 'tv_menu.dart';
import 'tv_scope.dart';

typedef _Json = Map<String, Object?>;

/// A request of the `tv/remote/` page, to another device or to this one. If it
/// fails it throws [DeviceException].
typedef ListsCall = Future<Map<String, Object?>> Function(
  String path, [
  Map<String, Object?>? data,
]);

/// Something else to manage, below the playlists.
typedef ManageEntry = ({IconData icon, String label, VoidCallback open});

/// Playlists of a linked device and, going down, the groups and channels of a
/// playlist. Like the `tv/remote/` page, but inside the app.
///
/// On TV the remote control is enough: OK opens the row, → or ☰ tell what can
/// be done with it, and "Move with the arrows" takes it where you want.
class DeviceListsPage extends StatefulWidget {
  const DeviceListsPage({
    super.key,
    required this.call,
    this.name,
    this.entries = const [],
    this.groups,
    this.own,
    this.list,
    this.parent,
    this.group,
    this.title,
  });

  final ListsCall call;

  /// Name of the device (`null`: it is this one).
  final String? name;
  final List<ManageEntry> entries;

  /// Names of all the groups of a playlist, if they can be requested.
  final Future<List<String>> Function(String list)? groups;

  /// Files this device's playlists are read from, see [showListExport].
  final List<String> Function()? own;

  /// Open playlist (`null`: the list of playlists).
  final String? list;

  /// Group whose subgroups are shown.
  final String? parent;

  /// Group whose channels are shown.
  final String? group;
  final String? title;

  @override
  State<DeviceListsPage> createState() => _DeviceListsPageState();
}

/// Row of the list: playlist, group or channel.
class _Row {
  const _Row({
    required this.key,
    required this.name,
    this.note,
    this.bad = false,
    this.on,
    this.number,
    this.sub = false,
    this.ruled = false,
    this.vpn,
  });

  final String key;
  final String name;
  final String? note;
  final bool bad;

  /// On or off (`null`: no switch).
  final bool? on;
  final num? number;
  final bool sub;

  /// It has a choice of its own about its route: [vpn], or the normal network
  /// if it is `null`.
  final bool ruled;
  final String? vpn;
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
  bool _reading = false;

  /// Row being moved with the arrows, and the list as it was before.
  String? _moving;
  List<_Row> _before = const [];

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

  static String _channels(Object? n) =>
      n == 1 ? tr('1 channel', '1 canale') : tr('$n channels', '$n canali');

  static String _about(_Json list, bool loading) => switch (list) {
    {'enabled': false} => tr('Off', 'Spenta'),
    {'error': final String error} => error,
    {'pending': true} => tr(
      'Waiting: choose what to import',
      'In attesa: scegli che cosa importare',
    ),
    {'count': final int n} => _channels(n),
    _ =>
      loading
          ? tr('Loading…', 'Si sta caricando…')
          : tr('Not loaded yet', 'Non ancora caricata'),
  };

  Future<_Json> _call(String path, [_Json? data]) => widget.call(path, data);

  _Json _where(_Json data) => {
    'id': ?widget.list,
    'in': ?widget.parent,
    'group': ?widget.group,
    ...data,
  };

  Future<void> _load({bool more = false}) async {
    if (_moving != null) return;
    final q = _search.text.trim();
    try {
      _state = await _call('state');
      if (_moving != null) return;
      if (_atLists) {
        _rows = [
          for (final l in _lists)
            _Row(
              key: '${l['id']}',
              name: '${l['name']}',
              note: _about(l, _state?['loading'] == true),
              bad: l['enabled'] == true && l['error'] != null,
              on: l['enabled'] == true,
              ruled: l.containsKey('vpn'),
              vpn: l['vpn'] as String?,
            ),
        ];
        _total = _of = _rows.length;
      } else if (_list?['enabled'] == false) {
        _rows = const [];
        _total = _of = 0;
      } else {
        // After a change, what was on screen is read again.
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
                note: _atChannels ? _marks(i) : _channels(i['count']),
                on: i['shown'] as bool?,
                number: i['number'] as num?,
                sub: i['sub'] == true,
                ruled: i.containsKey('vpn'),
                vpn: i['vpn'] as String?,
              ),
            );
          }
          _total = answer['total'] as int? ?? next.length;
          _of = answer['of'] as int? ?? _total;
          if (items.isEmpty || next.length >= want || next.length >= _total) {
            break;
          }
        }
        if (q != _search.text.trim() || _moving != null) return;
        _rows = next;
      }
      _error = null;
    } on DeviceException catch (e) {
      _error = e.message;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    // An update in progress is followed until it ends.
    _follow?.cancel();
    if (_state?['loading'] == true) {
      _follow = Timer(const Duration(seconds: 2), _load);
    }
  }

  /// One change at a time, then read again.
  Future<bool> _change(
    String path,
    _Json data, {
    String? done,
    _Undo? undo,
    void Function(String why)? refused,
  }) {
    final result = _queue.then((_) async {
      try {
        _state = await _call(path, data);
        if (mounted) _say(done, undo);
        return true;
      } on DeviceException catch (e) {
        if (mounted) _say(e.message);
        refused?.call(e.message);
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
                label: tr('Undo', 'Annulla'),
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
        r.key == row.key
            ? _Row(
                key: r.key,
                name: r.name,
                note: r.note,
                on: on,
                number: r.number,
                sub: r.sub,
                ruled: r.ruled,
                vpn: r.vpn,
              )
            : r,
    ];
  });

  /// This device also has the other settings (older ones do not).
  bool get _full => _state?['settings'] == true;

  void _settings(_Json list) {
    final id = '${list['id']}';
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => ListSettingsPage(
                call: widget.call,
                list: id,
                name: '${list['name']}',
                own: widget.own,
                export: _state?['export'] == true && list['enabled'] == true,
                groups: switch (widget.groups) {
                  final ask? => () => ask(id),
                  _ => null,
                },
              ),
            ),
          )
          .then((_) => mounted ? _load() : null),
    );
  }

  /// This device lets one choose groups and channels before they get in.
  bool get _chooses => _state?['import'] == true;

  Future<void> _import(_Json list) async {
    final n = await Navigator.of(context).push(
      MaterialPageRoute<int>(
        builder: (_) => ListImportPage(
          call: widget.call,
          list: '${list['id']}',
          name: '${list['name']}',
          isNew: list['pending'] == true,
        ),
      ),
    );
    if (!mounted) return;
    if (n != null) {
      _say(tr('Done: channels imported: $n', 'Fatto, canali importati: $n'));
    }
    await _load();
  }

  void _refresh(_Json list) => unawaited(
    _change('refresh', {
      'id': list['id'],
    }, done: tr('Updating “${list['name']}”…', 'Aggiorno «${list['name']}»…')),
  );

  /// Channel number; empty goes back to the list's or the LCN's.
  Future<void> _number(_Row row) async {
    final text = await askText(
      context,
      title: tr('Number of “${row.name}”', 'Numero di «${row.name}»'),
      initial: row.number == null ? '' : '${row.number}',
      help: tr(
        'From 1 to 99999. Empty = the previous number.',
        'Da 1 a 99999. Vuoto = il numero di prima.',
      ),
      keyboard: TextInputType.number,
    );
    if (text == null || !mounted) return;
    final n = int.tryParse(text);
    if (n == null && text.isNotEmpty) {
      _say(tr('The number goes from 1 to 99999', 'Il numero va da 1 a 99999'));
      return;
    }
    unawaited(
      _change(
        'number',
        _where({'key': row.key, 'number': n}),
        done: tr('Saved', 'Salvato'),
      ),
    );
  }

  void _move(_Row row, int to) {
    // By key: an update in progress makes the rows again every two seconds.
    final from = _rows.indexWhere((r) => r.key == row.key);
    if (from < 0) {
      return _say(tr('It is no longer in the list', 'Non è più nell\'elenco'));
    }
    final searching = _search.text.trim().isNotEmpty;
    (String, _Json) send(int n) => _atLists
        ? ('move', {'id': row.key, 'to': n})
        : ('place', _where({'key': row.key, 'to': n}));
    if (!searching && to >= 0) {
      setState(() {
        final all = [..._rows];
        _rows = all..insert(to, all.removeAt(from));
      });
    }
    final (path, data) = send(to);
    final (backPath, back) = send(from);
    unawaited(
      _change(
        path,
        data,
        done: tr('“${row.name}” moved', 'Spostato «${row.name}»'),
        // The previous place can only be known by looking at the whole list.
        undo: searching ? null : (path: backPath, data: back),
      ),
    );
  }

  // ------------------------------------------------------------------- VPN

  _Json? get _vpn => switch (_state?['vpn']) {
    final _Json vpn => vpn,
    _ => null,
  };

  List<({String id, String name})> get _vpns => switch (_vpn?['profiles']) {
    final List<Object?> all => [
      for (final p in all)
        if (p case {'id': final String id, 'name': final String name})
          (id: id, name: name),
    ],
    _ => const [],
  };

  String _vpnName(Object? id) =>
      switch (_vpns.where((p) => p.id == id).firstOrNull) {
        final p? => 'VPN ${p.name}',
        _ => tr('normal network', 'rete normale'),
      };

  /// "Goes through" of a playlist, a group or a channel.
  Future<void> _chooseWay(_Row row) async {
    const inherit = '-', normal = '';
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('What “${row.name}” goes through', 'Da dove passa «${row.name}»'),
        ),
        scrollable: true,
        content: RadioGroup<String>(
          groupValue: row.ruled ? row.vpn ?? normal : inherit,
          onChanged: (v) => Navigator.pop(context, v),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_vpn?['on'] == false)
                Text(
                  tr(
                    'VPNs are off now: the choice applies when they are turned back on.',
                    'Le VPN adesso sono spente: la scelta vale quando si '
                        'riaccendono.',
                  ),
                ),
              for (final (value, label) in [
                (
                  inherit,
                  _atChannels
                      ? tr('Like the group', 'Come il gruppo')
                      : _atLists
                      ? tr(
                          'Like everything else (${_vpnName(_vpn?['everything'])})',
                          'Come tutto il resto '
                              '(${_vpnName(_vpn?['everything'])})',
                        )
                      : tr('Like the playlist', 'Come la playlist'),
                ),
                (normal, tr('Normal network', 'Rete normale')),
                for (final p in _vpns) (p.id, 'VPN ${p.name}'),
              ])
                RadioListTile(
                  value: value,
                  autofocus: value == inherit,
                  title: Text(label),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', 'Annulla')),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    unawaited(
      _change('vpn', {
        'do': 'rule',
        if (_atLists) ...{
          'of': 'playlist',
          'id': row.key,
        } else ...{
          'of': _atChannels ? 'channel' : 'group',
          ..._where({'key': row.key}),
        },
        if (picked == inherit)
          'inherit': true
        else
          'vpn': picked == normal ? null : picked,
      }, done: tr('Done', 'Fatto')),
    );
  }

  // -------------------------------------------------------- remote control

  /// What can be done with a row.
  void _options(_Row row) {
    final i = _rows.indexOf(row);
    if (i < 0) return;
    final whole = _search.text.trim().isEmpty;
    final list = _atLists
        ? _lists.where((l) => l['id'] == row.key).firstOrNull
        : null;
    unawaited(
      showTvMenu(
        context,
        title: row.name,
        entries: () => [
          if (!_atChannels && (_atLists || row.on != false))
            MenuCommand(tr('Open', 'Apri'), () => _open(row)),
          if (row.on case final on?)
            MenuCommand(
              _atLists
                  ? (on ? tr('Turn off', 'Spegni') : tr('Turn on', 'Accendi'))
                  : (on ? tr('Hide', 'Nascondi') : tr('Show', 'Mostra')),
              () => _toggle(row, !on),
            ),
          if (whole && _rows.length > 1)
            MenuCommand(
              tr('Move with the arrows', 'Sposta con le frecce'),
              () => _grab(row),
            ),
          if (i > 0 || !whole)
            MenuCommand(
              tr('Take to the top', 'Porta in cima'),
              () => _move(row, 0),
            ),
          if (i < _total - 1 || !whole)
            MenuCommand(
              tr('Take to the bottom', 'Porta in fondo'),
              () => _move(row, -1),
            ),
          if (_vpns.isNotEmpty && row.on != false)
            MenuCommand(
              tr('Goes through…', 'Passa da…'),
              () => _chooseWay(row),
            ),
          if (_atChannels && _full && row.on != false)
            MenuCommand(tr('Number…', 'Numero…'), () => _number(row)),
          if (list != null) ...[
            if (_full) ...[
              if (_chooses && row.on == true)
                MenuCommand(
                  tr('Choose what to import…', 'Scegli che cosa importare…'),
                  () => _import(list),
                ),
              if (row.on == true)
                MenuCommand(
                  tr('Update now', 'Aggiorna adesso'),
                  () => _refresh(list),
                ),
              MenuCommand(
                tr('Other settings…', 'Altre impostazioni…'),
                () => _settings(list),
              ),
            ],
            if (_state?['export'] == true && row.on == true)
              MenuCommand(
                tr('Export to file…', 'Esporta su file…'),
                () => showListExport(
                  context,
                  widget.call,
                  '${list['id']}',
                  '${list['name']}',
                  own: widget.own,
                ),
              ),
            MenuCommand(tr('Edit…', 'Modifica…'), () => _edit(list)),
            if (_state?['history'] == true)
              MenuCommand(tr('History…', 'Cronologia…'), () => _history(list)),
            MenuCommand(tr('Remove…', 'Togli…'), () => _remove(list)),
          ],
        ],
      ),
    );
  }

  void _grab(_Row row) => setState(() {
    _moving = row.key;
    _before = _rows;
  });

  void _drop({bool cancel = false}) {
    final key = _moving;
    if (key == null) return;
    final to = _rows.indexWhere((r) => r.key == key);
    final from = _before.indexWhere((r) => r.key == key);
    setState(() {
      _moving = null;
      _rows = _before;
    });
    if (cancel || to == from) {
      unawaited(_load());
    } else {
      _move(_rows[from], to);
    }
  }

  void _step(int delta) {
    final from = _rows.indexWhere((r) => r.key == _moving);
    final to = (from + delta).clamp(0, _rows.length - 1);
    if (to == from) return;
    setState(() {
      final all = [..._rows];
      _rows = all..insert(to, all.removeAt(from));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = FocusManager.instance.primaryFocus?.context;
      if (row != null && _moving != null) {
        unawaited(Scrollable.ensureVisible(row, alignment: 0.5));
      }
    });
  }

  KeyEventResult _onKey(_Row row, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (_moving == null) {
      if (k != LogicalKeyboardKey.arrowRight || e is! KeyDownEvent) {
        return KeyEventResult.ignored;
      }
      _options(row);
      return KeyEventResult.handled;
    }
    switch (k) {
      case LogicalKeyboardKey.arrowUp:
        _step(-1);
      case LogicalKeyboardKey.arrowDown:
        _step(1);
      case LogicalKeyboardKey.channelUp || LogicalKeyboardKey.pageUp:
        _step(-8);
      case LogicalKeyboardKey.channelDown || LogicalKeyboardKey.pageDown:
        _step(8);
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        break;
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Near the end the following rows arrive by themselves.
  Future<void> _near(int i) async {
    if (_reading || i < _rows.length - 8 || _rows.length >= _total) return;
    _reading = true;
    await _load(more: true);
    _reading = false;
  }

  Widget _tvTile(int i) {
    final row = _rows[i];
    final scheme = Theme.of(context).colorScheme;
    final moving = _moving == row.key;
    return Focus(
      key: ValueKey(row.key),
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => _onKey(row, e),
      child: ListTile(
        autofocus: i == 0,
        selected: moving,
        selectedTileColor: scheme.secondaryContainer,
        onFocusChange: (on) => on ? unawaited(_near(i)) : null,
        onTap: _moving != null
            ? _drop
            : _atChannels || row.on == false && !_atLists
            ? () => _options(row)
            : () => _open(row),
        onLongPress: _moving != null ? null : () => _options(row),
        leading: moving ? const Icon(Icons.swap_vert) : null,
        title: Text(
          row.number == null ? row.name : '${row.number}  ${row.name}',
          style: row.on == false ? TextStyle(color: scheme.outline) : null,
        ),
        subtitle: _note(row),
        trailing: switch (row.on) {
          true => Text(
            _atLists ? tr('On', 'Accesa') : tr('Visible', 'Visibile'),
          ),
          false => Text(
            _atLists ? tr('Off', 'Spenta') : tr('Hidden', 'Nascosto'),
          ),
          null => null,
        },
      ),
    );
  }

  static String? _marks(_Json channel) {
    final marks = [
      if (channel['geo'] == true)
        tr('Blocked by country', 'Bloccato per Paese'),
      ?Protection.fromCode(channel['drm'] as String?).mark,
      if (channel['variants'] case final int n)
        tr('$n versions', '$n versioni'),
      if (channel['nolcn'] == true)
        tr('Without an LCN number', 'Senza numero LCN'),
    ];
    return marks.isEmpty ? null : marks.join(' · ');
  }

  Widget? _note(_Row row) {
    final text = [
      ?row.note,
      if (row.ruled && _vpns.isNotEmpty)
        tr(
          'Goes through: ${_vpnName(row.vpn)}',
          'Passa da: ${_vpnName(row.vpn)}',
        ),
    ].join(' · ');
    if (text.isEmpty) return null;
    return Text(
      text,
      style: row.bad
          ? TextStyle(color: Theme.of(context).colorScheme.error)
          : null,
    );
  }

  void _open(_Row row) {
    final list = _atLists
        ? _lists.where((l) => l['id'] == row.key).firstOrNull
        : null;
    // Nothing of this playlist has come in yet: first you choose.
    if (_chooses && list?['pending'] == true && list?['enabled'] == true) {
      unawaited(_import(list!));
    } else {
      _enter(row);
    }
  }

  void _enter(_Row row) => unawaited(
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceListsPage(
              call: widget.call,
              name: widget.name,
              groups: widget.groups,
              own: widget.own,
              list: widget.list ?? row.key,
              parent: !_atLists && row.sub ? row.key : null,
              group: !_atLists && !row.sub ? row.key : null,
              title: row.name,
            ),
          ),
        )
        .then((_) => mounted ? _load() : null),
  );

  /// History of playlist [list] or, without it, of the order of everything.
  void _history([_Json? list]) => unawaited(
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => DeviceHistoryPage(
              call: _call,
              list: list?['id'] as String?,
              title: list == null
                  ? tr('History of the order', 'Cronologia dell\'ordine')
                  : tr(
                      'History of “${list['name']}”',
                      'Cronologia di «${list['name']}»',
                    ),
            ),
          ),
        )
        .then((_) => mounted ? _load() : null),
  );

  /// [typed]: what had been written, if the device refused it ([why]).
  Future<void> _edit([_Json? list, _Json? typed, String? why]) async {
    final data = await showDialog<_Json>(
      context: context,
      builder: (_) => _ListDialog(
        list: list,
        guide: _state?['guide'] == true,
        typed: typed,
        why: why,
      ),
    );
    if (data == null || !mounted) return;
    _say(tr('Checking the list…', 'Controllo la lista…'));
    final choose = list == null && _chooses;
    final before = {for (final l in _lists) l['id']};
    String? refused;
    final ok = await _change(
      list == null ? 'add' : 'edit',
      {...data, 'id': ?list?['id'], if (choose) 'choose': true},
      done: choose
          ? null
          : list == null
          ? tr(
              'Added: open the list to choose the groups',
              'Aggiunta: apri la lista per scegliere i gruppi',
            )
          : tr('Saved', 'Salvato'),
      refused: (message) => refused = message,
    );
    if (!mounted) return;
    if (!ok && (ModalRoute.of(context)?.isCurrent ?? false)) {
      return _edit(list, data, refused);
    }
    if (!ok || !choose) return;
    final added = _lists.where((l) => !before.contains(l['id'])).firstOrNull;
    if (added != null) await _import(added);
  }

  Future<void> _remove(_Json list) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('Remove “${list['name']}”?', 'Togliere «${list['name']}»?'),
        ),
        content: Text(
          widget.name == null
              ? tr(
                  'It disappears from this device, with the choices made about groups '
                      'and channels.',
                  'Sparisce da questo dispositivo, con le scelte fatte su gruppi '
                      'e canali.',
                )
              : tr(
                  'It disappears from ${widget.name}, not from this app.',
                  'Sparisce da ${widget.name}, non da questa app.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Remove', 'Togli')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (await _change('remove', {'id': list['id']}) && mounted && _atList) {
      Navigator.of(context).pop();
    }
  }

  /// Several playlists or groups together.
  Future<void> _several() async {
    final shown = <String, bool>{}, names = <String, String>{};
    try {
      if (_atLists) {
        for (final r in _rows) {
          names[r.key] = r.name;
          shown[r.key] = r.on == true;
        }
      } else {
        // All of them: the screen has only the first ones.
        for (var total = 1, from = 0; from < total;) {
          final answer = await _call('groups', _where({'from': from}));
          final items = (answer['items'] as List? ?? const []).cast<_Json>();
          if (items.isEmpty) break;
          for (final i in items) {
            names['${i['key']}'] = '${i['name']}';
            shown['${i['key']}'] = i['shown'] == true;
          }
          from += items.length;
          total = answer['total'] as int? ?? 0;
        }
      }
    } on DeviceException catch (e) {
      if (mounted) _say(e.message);
      return;
    }
    if (!mounted) return;
    bool on(String id) => shown[id]!;
    final chosen = await chooseSeveral(
      context,
      title: _atLists
          ? tr('Select playlists', 'Scegli le playlist')
          : tr('Select groups', 'Scegli i gruppi'),
      items: [
        for (final MapEntry(:key, :value) in names.entries)
          (
            id: key,
            name: value,
            note: on(key)
                ? ''
                : _atLists
                ? tr('Off', 'Spenta')
                : tr('Hidden', 'Nascosto'),
            easy: true,
          ),
      ],
      actions: _atLists
          ? playlistActions(
              remove: tr('Remove', 'Togli'),
              on: on,
              ask: (ids) => askRemovePlaylists([
                for (final id in ids) names[id]!,
              ], from: widget.name ?? tr('this device', 'questo dispositivo')),
            )
          : [
              SeveralAction(tr('Show', 'Mostra'), on: (id) => !on(id)),
              SeveralAction(tr('Hide', 'Nascondi'), on: on),
            ],
    );
    if (chosen == null || !mounted) return;
    if (!_atLists) {
      await _change(
        'show',
        _where({'keys': chosen.ids, 'shown': chosen.action == 0}),
      );
      return;
    }
    for (final id in chosen.ids) {
      // The first failure already says why: the device may be gone.
      final ok = await (chosen.action == 2
          ? _change('remove', {'id': id})
          : _change('edit', {'id': id, 'enabled': chosen.action == 0}));
      if (!ok || !mounted) return;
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
    final tv = TvScope.of(context);
    final several = OutlinedButton.icon(
      key: const Key('lists-several'),
      onPressed: _several,
      icon: const Icon(Icons.checklist),
      label: Text(tr('Select several…', 'Scegli più voci…')),
    );
    final page = PageScaffold(
      appBar: AppBar(
        title: Text(
          widget.title ??
              (widget.name == null
                  ? tr('Manage', 'Gestisci')
                  : tr(
                      'Playlists on ${widget.name}',
                      'Playlist su ${widget.name}',
                    )),
        ),
        actions: [
          if (_state?['history'] == true && (_atLists || list != null))
            IconButton(
              key: const ValueKey('device-history'),
              tooltip: _atLists
                  ? tr('History of the order', 'Cronologia dell\'ordine')
                  : tr('History', 'Cronologia'),
              icon: const Icon(Icons.history),
              onPressed: () => _history(list),
            ),
          if (_atLists)
            IconButton(
              tooltip: tr('Update all', 'Aggiorna tutte'),
              icon: const Icon(Icons.refresh),
              onPressed: _state == null || _state?['loading'] == true
                  ? null
                  : () => _change('refresh', {}),
            ),
          if (_atList && list != null) ...[
            if (_chooses && list['enabled'] == true)
              IconButton(
                tooltip: tr(
                  'Choose what to import',
                  'Scegli che cosa importare',
                ),
                icon: const Icon(Icons.checklist),
                onPressed: () => _import(list),
              ),
            if (_full) ...[
              IconButton(
                tooltip: tr('Update now', 'Aggiorna adesso'),
                icon: const Icon(Icons.refresh),
                onPressed: _state?['loading'] == true
                    ? null
                    : () => _refresh(list),
              ),
              IconButton(
                tooltip: tr('Other settings', 'Altre impostazioni'),
                icon: const Icon(Icons.tune),
                onPressed: () => _settings(list),
              ),
            ],
            IconButton(
              tooltip: tr('Edit', 'Modifica'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(list),
            ),
            IconButton(
              tooltip: tr('Remove', 'Togli'),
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
      // On TV it is a row of the list: the arrows reach it.
      floatingActionButton: _atLists && _state != null && !tv
          ? FloatingActionButton.extended(
              onPressed: _edit,
              icon: const Icon(Icons.add),
              label: Text(tr('Add playlist', 'Aggiungi playlist')),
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
                    child: Text(tr('Try again', 'Riprova')),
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
                unnumbered: _state?['unnumbered'],
                onChanged: (sort) => _change('sort', {
                  'id': list['id'],
                  'sort': sort,
                }, done: tr('Order changed', 'Ordine cambiato')),
              ),
            ),
          if (!_atLists && (q.isNotEmpty || _of > 11))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  labelText: tr('Search', 'Cerca'),
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: _typed,
              ),
            ),
          if (_atLists && _rows.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: several,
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
                    if (_state?['several'] == true) several,
                    OutlinedButton(
                      onPressed: () =>
                          _change('show', _where({'q': q, 'shown': true})),
                      child: Text(
                        q.isEmpty
                            ? tr('Show all', 'Mostra tutti')
                            : tr('Show found', 'Mostra trovati'),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          _change('show', _where({'q': q, 'shown': false})),
                      child: Text(
                        q.isEmpty
                            ? tr('Hide all', 'Nascondi tutti')
                            : tr('Hide found', 'Nascondi trovati'),
                      ),
                    ),
                  ],
                  if (q.isEmpty)
                    OutlinedButton(
                      onPressed: () => _change(
                        'place',
                        _where({'reset': true}),
                        done: tr('Original order', 'Ordine originale'),
                      ),
                      child: Text(tr('Original order', 'Ordine originale')),
                    ),
                ],
              ),
            ),
          Expanded(child: _body(q, tv)),
          if (tv && _rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                _moving != null
                    ? tr(
                        '↑ ↓ move · OK leave here · Back cancel',
                        '↑ ↓ sposta · OK lascia qui · Indietro annulla',
                      )
                    : _atChannels
                    ? tr(
                        'OK move, hide, number and other choices · Back return',
                        'OK sposta, nascondi, numero e altre scelte · Indietro torna',
                      )
                    : tr(
                        'OK open · → move and other choices · Back return',
                        'OK apre · → sposta e altre scelte · Indietro torna',
                      ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
    return PopScope(
      canPop: _moving == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _drop(cancel: true);
      },
      child: page,
    );
  }

  /// Below the playlists: adding one, and everything else that can be managed.
  Widget _more(bool tv) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (tv && _state != null)
        ListTile(
          autofocus: _rows.isEmpty,
          leading: const Icon(Icons.add),
          title: Text(tr('Add a playlist', 'Aggiungi una playlist')),
          onTap: _edit,
        ),
      if (tv && _state?['history'] == true && _rows.isNotEmpty)
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(tr('History of the order', 'Cronologia dell\'ordine')),
          onTap: _history,
        ),
      for (final e in widget.entries)
        ListTile(leading: Icon(e.icon), title: Text(e.label), onTap: e.open),
    ],
  );

  Widget _body(String q, bool tv) {
    if (_atLists &&
        _rows.isEmpty &&
        !_loading &&
        (tv || widget.entries.isNotEmpty)) {
      return ListView(children: [_more(tv)]);
    }
    if (_rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _loading || _error != null
                ? ''
                : _atLists
                ? tr(
                    'No playlists on this device.',
                    'Nessuna playlist su questo dispositivo.',
                  )
                : _list?['enabled'] == false
                ? tr(
                    'Turn the playlist on to choose groups and channels.',
                    'Accendi la playlist per scegliere gruppi e canali.',
                  )
                : q.isEmpty
                ? tr('There is nothing here.', 'Qui non c\'è niente.')
                : tr('No results.', 'Nessun risultato.'),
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
      footer: _atLists
          ? _more(tv)
          : more && !tv
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton(
                onPressed: () => _load(more: true),
                child: Text(
                  tr(
                    'Show more (${_rows.length} of $_total)',
                    'Mostra altri (${_rows.length} di $_total)',
                  ),
                ),
              ),
            )
          : null,
      itemBuilder: (context, i) => tv ? _tvTile(i) : _tile(i, q.isEmpty),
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
                message: tr('Drag to move', 'Trascina per spostare'),
                child: Icon(
                  Icons.drag_indicator,
                  semanticLabel: tr('Drag ${row.name}', 'Trascina ${row.name}'),
                ),
              ),
            )
          : null,
      title: Text(
        row.number == null ? row.name : '${row.number}  ${row.name}',
        style: row.on == false ? TextStyle(color: scheme.outline) : null,
      ),
      subtitle: _note(row),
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
              tooltip: tr(
                'Move and other choices: ${row.name}',
                'Sposta e altre scelte: ${row.name}',
              ),
              icon: const Icon(Icons.more_vert),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            ),
            menuChildren: [
              for (final (label, to, on) in [
                (tr('To the top', 'In cima'), 0, i > 0 || !whole),
                (tr('Up', 'Su'), i - 1, whole && i > 0),
                (tr('Down', 'Giù'), i + 1, whole && i < _rows.length - 1),
                (tr('To the bottom', 'In fondo'), -1, i < _total - 1 || !whole),
              ])
                if (on)
                  MenuItemButton(
                    onPressed: () => _move(row, to),
                    child: Text(label),
                  ),
              if (_vpns.isNotEmpty && row.on != false)
                MenuItemButton(
                  onPressed: () => _chooseWay(row),
                  child: Text(tr('Goes through…', 'Passa da…')),
                ),
              if (_atChannels && _full && row.on != false)
                MenuItemButton(
                  onPressed: () => _number(row),
                  child: Text(tr('Number…', 'Numero…')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

typedef _Undo = ({String path, _Json data});

/// List order or digital terrestrial numbers: first the country, then
/// "National" or a region. Where there are none, the reason is given.
class _SortField extends StatefulWidget {
  const _SortField({
    required this.value,
    required this.orders,
    required this.unnumbered,
    required this.onChanged,
  });

  final String value;
  final Object? orders;
  final Object? unnumbered;
  final ValueChanged<String> onChanged;

  @override
  State<_SortField> createState() => _SortFieldState();
}

typedef _Country = ({
  String name,
  String? note,
  List<({String sort, String name})> items,
});

class _SortFieldState extends State<_SortField> {
  /// Country without numbering that is being looked at: it changes nothing.
  String? _peeked;

  List<_Country> get _countries => [
    if (widget.orders case final List<Object?> all)
      for (final c in all)
        if (c
            case {'name': final String name, 'items': final List<Object?> items}
            when items.isNotEmpty)
          (
            name: name,
            note: c['note'] as String?,
            items: [
              for (final o in items)
                if (o case {
                  'sort': final String sort,
                  'name': final String name,
                })
                  (sort: sort, name: name),
            ],
          ),
  ];

  Map<String, String> get _none => {
    if (widget.unnumbered case final List<Object?> all)
      for (final c in all)
        if (c case {'name': final String name, 'note': final String note})
          name: note,
  };

  @override
  Widget build(BuildContext context) {
    final countries = _countries, none = _none;
    final at = countries.indexWhere(
      (c) => c.items.any((o) => o.sort == widget.value),
    );
    final country = _peeked == null && at >= 0 ? countries[at] : null;
    final first = _peeked != null && none.containsKey(_peeked)
        ? 'n:$_peeked'
        : country != null
        ? 'c:$at'
        : 'list';
    final note = _peeked != null
        ? none[_peeked]
        : country != null && country.items.length < 2
        ? country.note ??
              tr(
                'For this country there are only the national numbers.',
                'Per questo paese ci sono solo i numeri nazionali.',
              )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('country $first'),
          initialValue: first,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: tr(
              'Order and numbers of the channels',
              'Ordine e numeri dei canali',
            ),
          ),
          items: [
            DropdownMenuItem(
              value: 'list',
              child: Text(tr('As in the list', 'Come nella lista')),
            ),
            for (final (i, c) in countries.indexed)
              DropdownMenuItem(
                value: 'c:$i',
                child: Text(
                  tr('LCN numbers: ${c.name}', 'Numeri LCN: ${c.name}'),
                ),
              ),
            for (final name in none.keys)
              DropdownMenuItem(
                value: 'n:$name',
                child: Text(
                  tr('$name (no numbering)', '$name (senza numerazione)'),
                ),
              ),
          ],
          onChanged: (v) {
            if (v == null || v == first) return;
            setState(
              () => _peeked = v.startsWith('n:') ? v.substring(2) : null,
            );
            if (v == 'list') {
              if (widget.value != v) widget.onChanged(v);
            } else if (v.startsWith('c:')) {
              final picked = countries[int.parse(v.substring(2))];
              if (!picked.items.any((o) => o.sort == widget.value)) {
                widget.onChanged(picked.items.first.sort);
              }
            }
          },
        ),
        if (country != null && country.items.length > 1)
          DropdownButtonFormField<String>(
            key: ValueKey('region ${widget.value}'),
            initialValue: widget.value,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr('National or region', 'Nazionale o regione'),
            ),
            items: [
              for (final (i, o) in country.items.indexed)
                DropdownMenuItem(
                  value: o.sort,
                  child: Text(i == 0 ? tr('National', 'Nazionale') : o.name),
                ),
            ],
            onChanged: (v) {
              if (v != null && v != widget.value) widget.onChanged(v);
            },
          ),
        if (note != null)
          Text(note, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Adds a playlist to the device, or edits one.
class _ListDialog extends StatefulWidget {
  const _ListDialog({this.list, required this.guide, this.typed, this.why});

  final _Json? list;

  /// The device accepts the link of a guide.
  final bool guide;

  /// What had been written, and why the device refused it.
  final _Json? typed;
  final String? why;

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
    if (widget.typed case final typed?) {
      _type = typed['type'] as String? ?? _type;
      for (final MapEntry(key: name, value: field) in _fields.entries) {
        if (typed[name] case final String text) field.text = text;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// A `get.php` link is an Xtream Codes one: the fields fill themselves in.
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
    title: Text(
      _new
          ? tr('Add a playlist', 'Aggiungi una playlist')
          : tr('Edit the playlist', 'Modifica la playlist'),
    ),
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
                ButtonSegment(value: 'm3u', label: Text('Link')),
                ButtonSegment(value: 'xtream', label: Text('Xtream Codes')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            )
          else if (_type != 'other')
            Text(
              tr(
                'Saved addresses and passwords cannot be read back: leave empty '
                    'what does not change.',
                'Indirizzi e password salvati non si possono rileggere: lascia '
                    'vuoto ciò che non cambia.',
              ),
            ),
          if (_type == 'm3u')
            _field(
              'url',
              tr('Playlist link', 'Link della playlist'),
              hint: 'https://…',
              onChanged: _pasted,
            ),
          if (_type == 'xtream') ...[
            _field('server', 'Server', hint: 'tv.esempio.it:8080'),
            _field('username', tr('User', 'Utente')),
            _field('password', 'Password', secret: true),
          ],
          _field(
            'name',
            _new
                ? tr('Name (optional)', 'Nome (facoltativo)')
                : tr('Name', 'Nome'),
          ),
          if (widget.guide && _type != 'other')
            _field(
              'guide',
              tr(
                'Link of the XMLTV guide (optional)',
                'Link della guida XMLTV (facoltativo)',
              ),
              hint: tr(
                'The list usually says it',
                'Di solito lo dice la lista',
              ),
            ),
          if (widget.why case final why?)
            Semantics(
              liveRegion: true,
              child: Text(
                why,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        onPressed: _done,
        child: Text(_new ? tr('Add', 'Aggiungi') : tr('Save', 'Salva')),
      ),
    ],
  );
}
