// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart' show DeviceException;
import 'app_menu.dart';
import 'device_lists_page.dart' show ListsCall;
import 'page_scaffold.dart';
import 'tv_menu.dart';
import 'tv_scope.dart';

typedef _Json = Map<String, Object?>;

/// What to import from a playlist, of this device or of another one: groups and
/// channels to tick. Like the page `tv/remote/` and the LG TV: whoever has the
/// playlist keeps the choice (`import`) and gives only the rows needed here;
/// nothing changes until `choose`.
///
/// On TV: OK ticks, → tells what else can be done with the row, Back finishes.
/// It closes with how many channels were imported (`null` = nothing changed).
class ListImportPage extends StatefulWidget {
  const ListImportPage({
    super.key,
    required this.call,
    required this.list,
    required this.name,
    required this.isNew,
  });

  final ListsCall call;
  final String list;
  final String name;

  /// Just added: until something is chosen it shows no channel.
  final bool isNew;

  @override
  State<ListImportPage> createState() => _ListImportPageState();
}

enum _Exit { save, later, remove }

class _ListImportPageState extends State<ListImportPage> {
  static const _more = 200;

  final _search = TextEditingController();
  Timer? _typing;
  _Json? _now;
  List<_Json> _rows = const [];
  String? _error;
  bool _channels = false;
  bool _reading = false;
  bool _leaving = false;
  bool _sending = false;
  int _busy = 0;
  int _ops = 0;
  Future<void> _queue = Future.value();

  /// Last row ticked: a range starts from here.
  ({String row, bool on})? _last;

  /// What the rows on screen are the answer to.
  (String, bool)? _asked;

  String get _q => _search.text.trim();
  int _n(String key) => _now?[key] as int? ?? 0;

  @override
  void initState() {
    super.initState();
    unawaited(_step());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// One step at a time; [data] is the choice made.
  Future<void> _step([_Json? data, bool more = false]) {
    setState(() => _busy++);
    return _queue = _queue.then((_) async {
      if (!mounted) return;
      final asked = (_q, _channels);
      final size = asked == _asked ? _rows.length : 0;
      try {
        final answer = await widget.call('import', {
          'id': widget.list,
          'draft': ?_now?['draft'],
          'op': '${identityHashCode(this)}-${_ops++}',
          'q': asked.$1,
          'channels': asked.$2,
          'count': max(_more, size + (more ? _more : 0)),
          ...?data,
        });
        _now = answer;
        _rows = [
          if (answer['items'] case final List<Object?> all)
            ...all.whereType<_Json>(),
        ];
        _asked = asked;
        _error = null;
      } on DeviceException catch (e) {
        if (_now == null) _error = e.message;
        if (_now != null && mounted) _say(e.message);
      }
      if (mounted) setState(() => _busy--);
    });
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _find(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 300), _step);
  }

  void _clear() {
    _typing?.cancel();
    _search.clear();
    unawaited(_step());
  }

  /// Near the end the following rows arrive by themselves.
  void _near(int i) {
    if (_reading || i < _rows.length - 20 || _rows.length >= _n('total')) {
      return;
    }
    _reading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await _step(null, true);
      _reading = false;
    });
  }

  // -------------------------------------------------------------- choice

  /// On everything listed: the whole playlist, or what was found.
  void _all(_Json data) {
    _last = null;
    unawaited(_step(data));
  }

  void _tick(_Json r) {
    final on = r['on'] != true;
    _last = (row: '${r['row']}', on: on);
    unawaited(_step({'do': 'pick', 'row': r['row'], 'on': on}));
  }

  List<MenuCommand> _options(_Json r) {
    final group = r['count'] != null, last = _last;
    final row = r['row'];
    return [
      if (group && _q.isEmpty)
        MenuCommand(
          r['open'] == true
              ? tr('Close the group', 'Chiudi il gruppo')
              : tr(
                  'Open: choose the single channels',
                  'Apri: scegli i singoli canali',
                ),
          () => _step({'do': 'open', 'row': row, 'on': r['open'] != true}),
        ),
      if (group && r['branch'] == true)
        MenuCommand(tr('Open the whole branch', 'Apri tutto il ramo'), () {
          _search.clear();
          unawaited(_step({'do': 'branch', 'row': row}));
        }),
      MenuCommand(
        group
            ? tr('Only this group', 'Solo questo gruppo')
            : tr('Only this channel', 'Solo questo canale'),
        () => _all({'do': 'only', 'row': row}),
      ),
      if (last != null &&
          last.row != row &&
          _rows.any((x) => x['row'] == last.row))
        MenuCommand(
          last.on
              ? tr(
                  'Add from the last ticked up to here',
                  'Aggiungi dall\'ultimo spuntato fino a qui',
                )
              : tr(
                  'Remove from the last removed up to here',
                  'Togli dall\'ultimo tolto fino a qui',
                ),
          () => _step({
            'do': 'range',
            'from': last.row,
            'row': row,
            'on': last.on,
          }),
        ),
    ];
  }

  void _menu(_Json r) => unawaited(
    showTvMenu(context, title: '${r['name']}', entries: () => _options(r)),
  );

  // ------------------------------------------------------------- the end

  Future<void> _send(String path, _Json data, [int? imported]) async {
    setState(() => _busy++);
    try {
      await widget.call(path, {'id': widget.list, ...data});
      if (mounted) _close(imported);
    } on DeviceException catch (e) {
      if (mounted) _say(e.message);
    }
    if (mounted) setState(() => _busy--);
  }

  void _close([int? imported]) {
    if (_leaving) return;
    _leaving = true;
    Navigator.of(context).pop(imported);
  }

  Future<void> _save() async {
    if (_sending) return; // A double tap: the bar above says it is under way.
    _sending = true;
    try {
      // The last ticks may still be on their way.
      await _queue;
      if (!mounted || _now == null || _leaving) return;
      await _send('choose', {'draft': _now!['draft']}, _n('selected'));
    } finally {
      _sending = false;
    }
  }

  /// Back: first it clears the search, then it asks what to do.
  Future<void> _back() async {
    if (_now == null) return _close();
    if (_q.isNotEmpty) return _clear();
    final chosen = await showDialog<_Exit>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          widget.isNew
              ? tr('Import this playlist?', 'Importare questa playlist?')
              : tr('Save the choice?', 'Salvare la scelta?'),
        ),
        children: [
          for (final (label, exit) in [
            (
              tr(
                'Import ${_n('selected')} of ${_n('all')}',
                'Importa ${_n('selected')} su ${_n('all')}',
              ),
              _Exit.save,
            ),
            (tr('Go on choosing', 'Continua a scegliere'), null),
            (
              widget.isNew
                  ? tr('Decide later', 'Decido dopo')
                  : tr('Leave without saving', 'Esci senza salvare'),
              _Exit.later,
            ),
            if (widget.isNew)
              (
                tr(
                  'Do not import: remove the playlist',
                  'Non importare: togli la playlist',
                ),
                _Exit.remove,
              ),
          ])
            ListTile(
              autofocus: exit == _Exit.save,
              title: Text(label),
              onTap: () => Navigator.pop(context, exit),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (chosen) {
      case _Exit.save:
        await _save();
      case _Exit.later:
        _close();
      case _Exit.remove:
        await _send('remove', {});
      case null:
    }
  }

  // ---------------------------------------------------------------- view

  @override
  Widget build(BuildContext context) {
    final tv = TvScope.of(context);
    final save = tr(
      'Import ${_n('selected')} of ${_n('all')}',
      'Importa ${_n('selected')} su ${_n('all')}',
    );
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: PageScaffold(
        appBar: AppBar(
          title: Text(
            tr(
              'What to import: ${widget.name}',
              'Cosa importare: ${widget.name}',
            ),
          ),
          bottom: _busy > 0
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(4),
                  child: LinearProgressIndicator(),
                )
              : null,
        ),
        body: _now == null
            ? _waiting()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ListView.builder(
                      itemCount: _rows.length + 1,
                      itemBuilder: (context, i) =>
                          i == 0 ? _header(tv ? save : null) : _row(i - 1, tv),
                    ),
                  ),
                  if (tv)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Text(
                        tr(
                          'OK tick · → single channels and other choices · Back finish',
                          'OK spunta · → singoli canali e altre scelte · Indietro finisci',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  else
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: FilledButton(
                          key: const Key('import-save'),
                          onPressed: _save,
                          child: Text(save),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _waiting() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(
            _error ?? tr('Reading the list…', 'Leggo la lista…'),
            textAlign: TextAlign.center,
          ),
          if (_error != null && _busy == 0)
            FilledButton(
              autofocus: true,
              onPressed: _step,
              child: Text(tr('Try again', 'Riprova')),
            ),
        ],
      ),
    ),
  );

  /// Everything that is not a row. [save] = the button to import is here.
  Widget _header(String? save) {
    final found = _q.isNotEmpty;
    final total = _n('total');
    Widget button(String label, _Json data) => OutlinedButton(
      onPressed: total == 0 ? null : () => _all(data),
      child: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (save != null)
            FilledButton(
              key: const Key('import-save'),
              autofocus: true,
              onPressed: _save,
              child: Text(save),
            ),
          Text(
            tr(
              '${_n('fresh')} new · ${_n('present')} already present · '
                  '${_n('similar')} similar (same name, to be checked)',
              '${_n('fresh')} nuovi · ${_n('present')} già presenti · '
                  '${_n('similar')} simili (stesso nome, da verificare)',
            ),
          ),
          TextField(
            key: const Key('import-search'),
            controller: _search,
            decoration: InputDecoration(
              labelText: _channels
                  ? tr('Search among the channels', 'Cerca tra i canali')
                  : tr(
                      'Search among the groups (e.g. italy sport)',
                      'Cerca tra i gruppi (es. italia sport)',
                    ),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: _find,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(tr('Groups', 'Gruppi')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(tr('Channels', 'Canali')),
                  ),
                ],
                selected: {_channels},
                onSelectionChanged: (s) {
                  _channels = s.first;
                  unawaited(_step());
                },
              ),
              if (found)
                button(tr('Only these $total', 'Solo questi $total'), {
                  'do': 'only',
                }),
              button(
                found ? tr('Add these', 'Aggiungi questi') : tr('All', 'Tutti'),
                {'do': 'pick', 'on': true},
              ),
              button(
                found
                    ? tr('Remove these', 'Togli questi')
                    : tr('None', 'Nessuno'),
                {'do': 'pick', 'on': false},
              ),
              button(tr('Invert', 'Inverti'), {'do': 'invert'}),
            ],
          ),
          if (_n('present') > 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _now?['skip'] == true,
              title: Text(
                tr(
                  'Skip the channels already present',
                  'Salta i canali già presenti',
                ),
              ),
              onChanged: (v) => _step({'do': 'skip', 'on': v}),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _now?['new'] == true,
            title: Text(
              tr(
                'Import the groups the list will add',
                'Importa i gruppi che la lista aggiungerà',
              ),
            ),
            onChanged: (v) => _step({'do': 'new', 'on': v}),
          ),
          if (total == 0)
            Text(tr('Nothing with these words.', 'Niente con queste parole.')),
        ],
      ),
    );
  }

  Widget _row(int i, bool tv) {
    _near(i);
    final r = _rows[i];
    final count = r['count'] as int?;
    final on = r['on'] as bool?;
    final name = '${r['name']}';
    final note = count == null
        ? r['note'] as String? ?? ''
        : on == null
        ? tr('${r['picked']} of $count', '${r['picked']} su $count')
        : count == 1
        ? tr('1 channel', '1 canale')
        : tr('$count channels', '$count canali');
    final open = r['open'] == true;
    final tile = ListTile(
      contentPadding: EdgeInsetsDirectional.only(
        start: 16 + 24.0 * min(r['depth'] as int? ?? 0, 6),
        end: 16,
      ),
      leading: ExcludeFocus(
        excluding: tv,
        child: Checkbox(
          value: on,
          tristate: true,
          semanticLabel: name,
          onChanged: (_) => _tick(r),
        ),
      ),
      title: Text(name),
      subtitle: note.isEmpty ? null : Text(note),
      onTap: () => _tick(r),
      onLongPress: () => _menu(r),
      trailing: tv
          ? count == null || _q.isNotEmpty
                ? null
                : Icon(open ? Icons.expand_less : Icons.chevron_right)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (count != null && _q.isEmpty)
                  IconButton(
                    tooltip: open
                        ? tr('Close $name', 'Chiudi $name')
                        : tr('Open $name', 'Apri $name'),
                    icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                    onPressed: () =>
                        _step({'do': 'open', 'row': r['row'], 'on': !open}),
                  ),
                IconButton(
                  tooltip: tr(
                    'Quick choices for $name',
                    'Scelte rapide per $name',
                  ),
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => _menu(r),
                ),
              ],
            ),
    );
    return Focus(
      key: ValueKey(r['row']),
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) {
        if (!tv ||
            e is! KeyDownEvent ||
            e.logicalKey != LogicalKeyboardKey.arrowRight) {
          return KeyEventResult.ignored;
        }
        _menu(r);
        return KeyEventResult.handled;
      },
      child: tile,
    );
  }
}
