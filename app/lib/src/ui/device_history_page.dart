// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../device_manager.dart';

typedef _Json = Map<String, Object?>;

/// Una richiesta al dispositivo, come `history` o `restore`.
typedef HistoryCall = Future<Map<String, Object?>> Function(
  String path,
  Map<String, Object?> data,
);

/// Cronologia di una playlist ([list]) di un dispositivo collegato o, senza,
/// del suo ordine: versioni, confronto, nomi e ripristino. Tutto in righe, così
/// va bene anche col telecomando. Quella ricca, con l'elenco dei canali, è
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

  /// Le modifiche fatte nell'editor, invece delle impostazioni.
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
      0 => 'Oggi, $time',
      1 => 'Ieri, $time',
      _ => '${t.day}/${t.month}/${t.year}, $time',
    };
  }

  static String _title(_Json v) => '${v['name'] ?? v['title']}';

  static String _about(_Json v) => [
    _when(v),
    if (v['author'] case final String who when who.isNotEmpty)
      who
    else if (v['auto'] == true)
      'automatica',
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
                'Che cosa è cambiato da allora',
              ),
              ('restore', Icons.restore, 'Ripristina'),
            ],
            (
              'name',
              Icons.bookmark_outline,
              v['name'] == null ? 'Dai un nome' : 'Cambia nome',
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
        title: Text('Dalla versione di ${_when(v).toLowerCase()} ad adesso'),
        content: SizedBox(
          width: 480,
          child: items.isEmpty
              ? const Text('È uguale a quella di adesso.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in items) _changeRow(c),
                    if (more > 0) ListTile(title: Text('e altre $more')),
                  ],
                ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Chiudi'),
          ),
          if (items.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Ripristina…'),
            ),
        ],
      ),
    );
    if (restore == true && mounted) await _restore(v);
  }

  static Widget _changeRow(_Json c) {
    final (icon, what) = switch (c['kind']) {
      'added' => (Icons.add_circle_outline, 'Aggiunto'),
      'removed' => (Icons.remove_circle_outline, 'Tolto'),
      'moved' => (Icons.swap_vert, 'Spostato'),
      _ => (Icons.edit_outlined, 'Cambiato'),
    };
    final detail = c['detail'];
    // Con le frecce del telecomando un elenco scorre solo se le righe prendono
    // il focus.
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
        title: const Text('Ripristinare questa versione?'),
        content: Text(
          '${_title(v)}, ${_when(v).toLowerCase()}.\n'
          'Si aggiunge una versione: potrai tornare a quella di adesso.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ripristina'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _change('restore', {'version': v['id']}, 'Versione ripristinata');
  }

  Future<void> _name(_Json v) async {
    final field = TextEditingController(text: v['name'] as String? ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nome della versione'),
        content: TextField(
          controller: field,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Nome',
            helperText: 'Una versione con un nome non si cancella mai da sola.',
            helperMaxLines: 3,
          ),
          onSubmitted: (text) => Navigator.of(context).pop(text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    await _change('keep', {'version': v['id'], 'name': name.trim()}, 'Salvato');
  }

  @override
  Widget build(BuildContext context) {
    final versions = _versions;
    return Scaffold(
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
                child: const Text('Riprova'),
              ),
            ),
          if (_hasContent)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Impostazioni')),
                  ButtonSegment(value: true, label: Text('Canali')),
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
                    ? 'Ancora nessuna modifica: da qui in poi si tiene ogni '
                          'versione.'
                    : 'Ripristinare non cancella niente: aggiunge una versione.'
                          '${widget.list != null && !_withOrder && !_content ? ' L\'ordine di gruppi e canali ha la sua cronologia, nella pagina con tutte le playlist.' : ''}',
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
              trailing: v['current'] == true ? const Text('Attuale') : null,
              onTap: () => _open(v),
            ),
        ],
      ),
    );
  }
}
