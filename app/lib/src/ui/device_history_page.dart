// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart';
import 'page_scaffold.dart';

typedef _Json = Map<String, Object?>;

/// A request to the device, such as `history` or `restore`.
typedef HistoryCall = Future<Map<String, Object?>> Function(
  String path,
  Map<String, Object?> data,
);

/// History of a playlist ([list]) of a linked device or, without it, of its
/// order: versions, comparison, names and restore. Everything in rows, so it
/// also suits the remote control. The rich one, with the list of channels, is
/// `version_history_page.dart`.
class DeviceHistoryPage extends StatefulWidget {
  const DeviceHistoryPage({
    super.key,
    required this.call,
    this.list,
    required this.title,
  });

  final HistoryCall call;
  final String? list;
  final String title;

  @override
  State<DeviceHistoryPage> createState() => _DeviceHistoryPageState();
}

class _DeviceHistoryPageState extends State<DeviceHistoryPage> {
  List<_Json>? _versions;
  String? _error;
  bool _busy = false;

  /// The edits made in the editor, instead of the settings.
  bool _content = false;
  bool _hasContent = false;
  bool _withOrder = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  _Json _of([_Json data = const {}]) => {
    'id': ?widget.list,
    if (_content) 'of': 'content',
    ...data,
  };

  Future<void> _load() async {
    final content = _content;
    try {
      final answer = await widget.call('history', _of());
      if (!mounted || content != _content) return;
      setState(() {
        _error = null;
        _hasContent = answer['content'] == true;
        _withOrder = answer['order'] == true;
        _versions = [
          for (final v in answer['items'] as List? ?? const [])
            if (v is _Json) v,
        ];
      });
    } on DeviceException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<bool> _change(String path, _Json data, String done) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var ok = false;
    try {
      await widget.call(path, _of(data));
      ok = true;
      if (mounted) _say(done);
    } on DeviceException catch (e) {
      if (mounted) _say(e.message);
    }
    if (!mounted) return ok;
    setState(() => _busy = false);
    await _load();
    return ok;
  }

  static String _two(int n) => '$n'.padLeft(2, '0');

  static String _when(_Json v) {
    final t = DateTime.fromMillisecondsSinceEpoch(v['at'] as int? ?? 0);
    final now = DateTime.now();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
    final time = '${_two(t.hour)}:${_two(t.minute)}';
    return switch (days) {
      0 => tr('Today, $time', 'Oggi, $time'),
      1 => tr('Yesterday, $time', 'Ieri, $time'),
      _ => '${t.day}/${t.month}/${t.year}, $time',
    };
  }

  static String _title(_Json v) => '${v['name'] ?? v['title']}';

  static String _about(_Json v) => [
    _when(v),
    if (v['author'] case final String who when who.isNotEmpty)
      who
    else if (v['auto'] == true)
      tr('automatic', 'automatica'),
    if (v['name'] != null) '${v['title']}',
    if (v['labels'] case final List<Object?> all)
      ...all.skip(1).map((l) => '$l'),
  ].join(' · ');

  Future<void> _open(_Json v) async {
    final current = v['current'] == true;
    final pick = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('${_title(v)}\n${_when(v)}'),
        children: [
          for (final (key, icon, text) in [
            if (!current) ...[
              (
                'diff',
                Icons.difference_outlined,
                tr(
                  'What has changed since then',
                  'Che cosa è cambiato da allora',
                ),
              ),
              ('restore', Icons.restore, tr('Restore', 'Ripristina')),
            ],
            (
              'name',
              Icons.bookmark_outline,
              v['name'] == null
                  ? tr('Give a name', 'Dai un nome')
                  : tr('Change name', 'Cambia nome'),
            ),
          ])
            ListTile(
              key: ValueKey('version-$key'),
              autofocus: key == (current ? 'name' : 'diff'),
              leading: Icon(icon),
              title: Text(text),
              onTap: () => Navigator.of(context).pop(key),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'diff':
        await _diff(v);
      case 'restore':
        await _restore(v);
      case 'name':
        await _name(v);
    }
  }

  Future<void> _diff(_Json v) async {
    final _Json answer;
    try {
      answer = await widget.call('compare', _of({'version': v['id']}));
    } on DeviceException catch (e) {
      if (mounted) _say(e.message);
      return;
    }
    if (!mounted) return;
    final items = [
      for (final c in answer['items'] as List? ?? const [])
        if (c is _Json) c,
    ];
    final more = (answer['total'] as int? ?? items.length) - items.length;
    final restore = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr(
            'From the version of ${_when(v).toLowerCase()} to now',
            'Dalla versione di ${_when(v).toLowerCase()} ad adesso',
          ),
        ),
        content: SizedBox(
          width: 480,
          child: items.isEmpty
              ? Text(
                  tr(
                    'It is the same as the current one.',
                    'È uguale a quella di adesso.',
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in items) _changeRow(c),
                    if (more > 0)
                      ListTile(
                        title: Text(tr('and $more more', 'e altre $more')),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Close', 'Chiudi')),
          ),
          if (items.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr('Restore…', 'Ripristina…')),
            ),
        ],
      ),
    );
    if (restore == true && mounted) await _restore(v);
  }

  static Widget _changeRow(_Json c) {
    final (icon, what) = switch (c['kind']) {
      'added' => (Icons.add_circle_outline, tr('Added', 'Aggiunto')),
      'removed' => (Icons.remove_circle_outline, tr('Removed', 'Tolto')),
      'moved' => (Icons.swap_vert, tr('Moved', 'Spostato')),
      _ => (Icons.edit_outlined, tr('Changed', 'Cambiato')),
    };
    final detail = c['detail'];
    // With the remote control's arrows a list only scrolls if its rows take the
    // focus.
    return Focus(
      child: Builder(
        builder: (context) => ListTile(
          dense: true,
          selected: Focus.of(context).hasFocus,
          leading: Icon(icon, semanticLabel: what),
          title: Text('${c['title']}'),
          subtitle: detail is String && detail.isNotEmpty ? Text(detail) : null,
        ),
      ),
    );
  }

  Future<void> _restore(_Json v) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('Restore this version?', 'Ripristinare questa versione?'),
        ),
        content: Text(
          tr(
            '${_title(v)}, ${_when(v).toLowerCase()}.\nA version is added: '
                'you can go back to the current one.',
            '${_title(v)}, ${_when(v).toLowerCase()}.\n'
                'Si aggiunge una versione: potrai tornare a quella di adesso.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Restore', 'Ripristina')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _change('restore', {
      'version': v['id'],
    }, tr('Version restored', 'Versione ripristinata'));
  }

  Future<void> _name(_Json v) async {
    final field = TextEditingController(text: v['name'] as String? ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Name of the version', 'Nome della versione')),
        content: TextField(
          controller: field,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: tr('Name', 'Nome'),
            helperText: tr(
              'A version with a name is never deleted by itself.',
              'Una versione con un nome non si cancella mai da sola.',
            ),
            helperMaxLines: 3,
          ),
          onSubmitted: (text) => Navigator.of(context).pop(text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text),
            child: Text(tr('Save', 'Salva')),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    await _change('keep', {
      'version': v['id'],
      'name': name.trim(),
    }, tr('Saved', 'Salvato'));
  }

  @override
  Widget build(BuildContext context) {
    final versions = _versions;
    return PageScaffold(
      appBar: AppBar(
        title: Text(widget.title),
        bottom: _busy || (versions == null && _error == null)
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (_error case final error?)
            ListTile(
              title: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              trailing: OutlinedButton(
                onPressed: _load,
                child: Text(tr('Try again', 'Riprova')),
              ),
            ),
          if (_hasContent)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(tr('Settings', 'Impostazioni')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(tr('Channels', 'Canali')),
                  ),
                ],
                selected: {_content},
                onSelectionChanged: (v) {
                  setState(() {
                    _content = v.first;
                    _versions = null;
                  });
                  unawaited(_load());
                },
              ),
            ),
          if (versions != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                versions.isEmpty
                    ? tr(
                        'No changes yet: from now on every version is kept.',
                        'Ancora nessuna modifica: da qui in poi si tiene ogni '
                            'versione.',
                      )
                    : tr(
                        'Restoring deletes nothing: it adds a version.${widget.list != null && !_withOrder && !_content ? ' The order of groups and channels has its own history, on the page with all the playlists.' : ''}',
                        'Ripristinare non cancella niente: aggiunge una versione.'
                            '${widget.list != null && !_withOrder && !_content ? ' L\'ordine di gruppi e canali ha la sua cronologia, nella pagina con tutte le playlist.' : ''}',
                      ),
              ),
            ),
          for (final (i, v) in (versions ?? const <_Json>[]).indexed)
            ListTile(
              key: ValueKey('version-${v['id']}'),
              autofocus: i == 0,
              enabled: !_busy,
              leading: Icon(v['name'] == null ? Icons.history : Icons.bookmark),
              title: Text(_title(v)),
              subtitle: Text(_about(v)),
              trailing: v['current'] == true
                  ? Text(tr('Current', 'Attuale'))
                  : null,
              onTap: () => _open(v),
            ),
        ],
      ),
    );
  }
}
