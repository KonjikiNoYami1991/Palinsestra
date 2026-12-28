// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'playlist_manager.dart' show formatWhen;

/// Apre la cronologia delle versioni di una playlist ([source]) o, senza,
/// dell'ordine di playlist, gruppi e canali.
Future<void> showVersionHistory(
  BuildContext context,
  LibraryController library,
  HistoryScope scope, [
  PlaylistSource? source,
]) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) =>
        VersionHistoryPage(library: library, scope: scope, source: source),
  ),
);

/// Versioni a sinistra, che cosa cambia a destra; su uno schermo stretto prima
/// l'elenco e poi la versione. Si ripristina con un pulsante, e anche il
/// ripristino è una versione: non si perde mai niente.
class VersionHistoryPage extends StatefulWidget {
  const VersionHistoryPage({
    super.key,
    required this.library,
    required this.scope,
    this.source,
  });

  final LibraryController library;
  final HistoryScope scope;
  final PlaylistSource? source;

  @override
  State<VersionHistoryPage> createState() => _VersionHistoryPageState();
}

class _VersionHistoryPageState extends State<VersionHistoryPage> {
  List<HistoryVersion>? _all;
  int? _selected;
  bool _namedOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.library.versions(widget.scope, widget.source?.id);
    if (!mounted) return;
    setState(() {
      _all = all;
      if (!all.any((v) => v.id == _selected)) _selected = all.firstOrNull?.id;
    });
  }

  String get _title => switch (widget.scope) {
    HistoryScope.editor => 'Cronologia di «${widget.source!.name}»',
    HistoryScope.playlist => 'Impostazioni di «${widget.source!.name}»',
    HistoryScope.order => 'Cronologia dell\'ordine',
  };

  Widget _detail(HistoryVersion v, {bool pop = false}) {
    final i = _all!.indexWhere((x) => x.id == v.id);
    return _VersionDetail(
      // Dopo un nome o un ripristino il confronto va rifatto.
      key: ValueKey((v.id, _all!.first.id, _all!.first.edits)),
      library: widget.library,
      scope: widget.scope,
      source: widget.source,
      version: v,
      previous: i >= 0 && i + 1 < _all!.length ? _all![i + 1] : null,
      onChanged: () async {
        await _load();
        if (pop && mounted) Navigator.of(context).pop();
      },
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 840;
      final all = _all;
      final shown = [
        for (final v in all ?? const <HistoryVersion>[])
          if (!_namedOnly || v.name != null) v,
      ];
      final selected = all?.where((v) => v.id == _selected).firstOrNull;
      final list = ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                key: const Key('versions-named'),
                label: const Text('Solo quelle con un nome'),
                selected: _namedOnly,
                onSelected: (on) => setState(() => _namedOnly = on),
              ),
            ),
          ),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Ancora nessuna versione: le modifiche si salvano qui da sole.',
              ),
            ),
          for (final (i, v) in shown.indexed) ...[
            if (i == 0 || _day(shown[i - 1].until) != _day(v.until))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  _dayName(v.until),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            _VersionTile(
              v,
              selected: wide && v.id == _selected,
              autofocus: i == 0,
              onTap: () {
                setState(() => _selected = v.id);
                if (wide) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(formatWhen(v.until))),
                      body: _detail(v, pop: true),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(_title),
          actions: [
            IconButton(
              key: const Key('versions-space'),
              tooltip: 'Spazio della cronologia',
              icon: const Icon(Icons.data_usage),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _SpaceDialog(widget.library),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: all == null
            ? const Center(child: CircularProgressIndicator())
            : !wide
            ? list
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 360, child: list),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: selected == null
                        ? const SizedBox.shrink()
                        : _detail(selected),
                  ),
                ],
              ),
      );
    },
  );

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  static String _dayName(DateTime t) {
    final today = _day(DateTime.now()), day = _day(t);
    if (day == today) return 'Oggi';
    if (day == DateTime(today.year, today.month, today.day - 1)) return 'Ieri';
    return formatWhen(t).split(' ').first;
  }
}

String _summary(HistoryVersion v) => [
  formatWhen(v.until).split(' ').last,
  ?v.author,
  if (v.auto) 'da sola',
  if (v.entries case final n?) n == 1 ? '1 canale' : '$n canali',
].join(' · ');

String _what(HistoryVersion v) => switch (v.more) {
  0 => v.title,
  1 => '${v.title} e un\'altra modifica',
  final n => '${v.title} e altre $n modifiche',
};

class _VersionTile extends StatelessWidget {
  const _VersionTile(
    this.version, {
    required this.selected,
    required this.autofocus,
    required this.onTap,
  });

  final HistoryVersion version;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final v = version;
    return ListTile(
      key: Key('version-${v.id}'),
      selected: selected,
      autofocus: autofocus,
      leading: Icon(
        v.current
            ? Icons.radio_button_checked
            : v.name != null
            ? Icons.bookmark
            : v.auto
            ? Icons.update
            : Icons.history,
      ),
      title: Text(v.name ?? _what(v)),
      subtitle: Text(
        [
          if (v.current) 'Com\'è adesso',
          if (v.name != null) _what(v),
          _summary(v),
        ].join('\n'),
      ),
      onTap: onTap,
    );
  }
}

/// Che cosa si guarda di una versione.
enum _View { now, before, channels }

class _VersionDetail extends StatefulWidget {
  const _VersionDetail({
    super.key,
    required this.library,
    required this.scope,
    required this.source,
    required this.version,
    required this.previous,
    required this.onChanged,
  });

  final LibraryController library;
  final HistoryScope scope;
  final PlaylistSource? source;
  final HistoryVersion version;
  final HistoryVersion? previous;
  final Future<void> Function() onChanged;

  @override
  State<_VersionDetail> createState() => _VersionDetailState();
}

class _VersionDetailState extends State<_VersionDetail> {
  late _View _view = widget.version.current && widget.previous != null
      ? _View.before
      : _View.now;
  late Future<Object?> _content = _read();
  bool _busy = false;

  Future<Object?> _read() {
    final id = widget.source?.id, v = widget.version;
    final lib = widget.library;
    return switch (_view) {
      _View.now => lib.compareVersions(widget.scope, id, v.id),
      _View.before => switch (widget.previous) {
        final p? => lib.compareVersions(widget.scope, id, p.id, v.id),
        null => Future.value(),
      },
      _View.channels => lib.backend.versionRows(id!, v.id),
    };
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    var text = 'Versione ripristinata: quella di prima resta in cronologia';
    try {
      text =
          await widget.library.restoreVersion(
            widget.scope,
            widget.source?.id,
            widget.version.id,
          ) ??
          text;
    } on RemoteRefused catch (e) {
      text = e.message;
    } on Object {
      text = 'Ripristino non riuscito: non è cambiato niente';
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    if (mounted) setState(() => _busy = false);
    await widget.onChanged();
  }

  Future<void> _name() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(widget.version.name ?? ''),
    );
    if (name == null) return;
    await widget.library.backend.nameVersion(widget.version.id, name);
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.version;
    final text = Theme.of(context).textTheme;
    return FutureBuilder(
      future: _content,
      builder: (context, snap) {
        final rows = snap.connectionState != ConnectionState.done
            ? const <Widget>[LinearProgressIndicator()]
            : _rows(snap.data);
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length + 1,
          itemBuilder: (context, i) => i > 0
              ? rows[i - 1]
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.name ?? formatWhen(v.until), style: text.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (v.name != null) formatWhen(v.until),
                        if (v.current) 'com\'è adesso',
                        _summary(v),
                      ].join(' · '),
                    ),
                    const SizedBox(height: 8),
                    for (final l in v.labels) Text('• $l'),
                    if (v.edits > v.labels.length && v.labels.length > 1)
                      Text('${v.edits} modifiche in tutto'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!v.current)
                          FilledButton.icon(
                            key: const Key('version-restore'),
                            onPressed: _busy ? null : _restore,
                            icon: const Icon(Icons.settings_backup_restore),
                            label: const Text('Ripristina questa versione'),
                          ),
                        OutlinedButton.icon(
                          key: const Key('version-name'),
                          onPressed: _busy ? null : _name,
                          icon: const Icon(Icons.bookmark_add_outlined),
                          label: Text(
                            v.name == null ? 'Dai un nome…' : 'Cambia nome…',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (view, label) in [
                          if (!v.current) (_View.now, 'Differenze da adesso'),
                          if (widget.previous != null)
                            (_View.before, 'Che cosa cambiò'),
                          if (widget.scope == HistoryScope.editor)
                            (_View.channels, 'Tutti i canali'),
                        ])
                          ChoiceChip(
                            key: Key('version-view-${view.name}'),
                            label: Text(label),
                            selected: _view == view,
                            onSelected: (_) => setState(() {
                              _view = view;
                              _content = _read();
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
        );
      },
    );
  }

  List<Widget> _rows(Object? data) {
    if (data is List<EditorRow>) {
      return [
        for (final r in data)
          ListTile(
            dense: true,
            leading: Text('${r.index + 1}'),
            title: Text(r.title),
            subtitle: r.group == null ? null : Text(r.group!),
          ),
      ];
    }
    if (data is! VersionDiff) {
      return const [Text('Niente da confrontare.')];
    }
    if (data.isEmpty) {
      return [
        Text(
          _view == _View.now
              ? 'Uguale a com\'è adesso.'
              : 'Nessuna differenza.',
        ),
      ];
    }
    final more = data.total - data.changes.length;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          [if (_view == _View.now) 'Da allora', summarizeDiff(data)].join(': '),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      for (final c in data.changes)
        ListTile(
          dense: true,
          leading: Icon(
            switch (c.kind) {
              VersionChangeKind.added => Icons.add_circle_outline,
              VersionChangeKind.removed => Icons.remove_circle_outline,
              VersionChangeKind.changed => Icons.edit_outlined,
              VersionChangeKind.moved => Icons.swap_vert,
            },
            semanticLabel: switch (c.kind) {
              VersionChangeKind.added => 'Aggiunto',
              VersionChangeKind.removed => 'Tolto',
              VersionChangeKind.changed => 'Modificato',
              VersionChangeKind.moved => 'Spostato',
            },
          ),
          title: Text(c.title),
          subtitle: c.detail == null ? null : Text(c.detail!),
        ),
      if (more > 0) ListTile(dense: true, title: Text('… e altre $more')),
    ];
  }
}

/// Per esempio `3 aggiunti · 1 tolto · 12 spostati`.
String summarizeDiff(VersionDiff d) => [
  if (d.added > 0) d.added == 1 ? '1 aggiunto' : '${d.added} aggiunti',
  if (d.removed > 0) d.removed == 1 ? '1 tolto' : '${d.removed} tolti',
  if (d.changed > 0)
    d.changed == 1 ? '1 modificato' : '${d.changed} modificati',
  if (d.moved > 0) d.moved == 1 ? '1 spostato' : '${d.moved} spostati',
].join(' · ');

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.name);

  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nome della versione'),
    content: TextField(
      key: const Key('version-name-field'),
      controller: _text,
      autofocus: true,
      maxLength: 80,
      decoration: const InputDecoration(
        helperText: 'Una versione con un nome non si cancella mai da sola.',
        helperMaxLines: 3,
      ),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      if (widget.name.isNotEmpty)
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Togli il nome'),
        ),
      FilledButton(
        key: const Key('version-name-save'),
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Salva'),
      ),
    ],
  );
}

class _SpaceDialog extends StatefulWidget {
  const _SpaceDialog(this.library);

  final LibraryController library;

  @override
  State<_SpaceDialog> createState() => _SpaceDialogState();
}

class _SpaceDialogState extends State<_SpaceDialog> {
  ({int bytes, int limitMb})? _space;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await widget.library.backend.historySpace();
    if (mounted) setState(() => _space = s);
  }

  @override
  Widget build(BuildContext context) {
    final s = _space;
    final used = (s?.bytes ?? 0) / (1024 * 1024);
    return AlertDialog(
      title: const Text('Spazio della cronologia'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: s == null
            ? const LinearProgressIndicator()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Occupa ${used < 0.1 ? 'meno di 0,1' : used.toStringAsFixed(1).replaceAll('.', ',')} MB, '
                    'per tutte le playlist.',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Per due giorni restano tutte le versioni; poi una al '
                    'giorno per un mese, una alla settimana per un anno e una '
                    'al mese. Oltre lo spazio massimo escono le più vecchie. '
                    'Quelle con un nome restano sempre.',
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: const Key('versions-limit'),
                    initialValue: s.limitMb,
                    decoration: const InputDecoration(
                      labelText: 'Spazio massimo',
                    ),
                    items: [
                      for (final mb in {
                        50,
                        100,
                        200,
                        500,
                        1000,
                        s.limitMb,
                      }.toList()..sort())
                        DropdownMenuItem(value: mb, child: Text('$mb MB')),
                    ],
                    onChanged: (mb) async {
                      if (mb == null) return;
                      await widget.library.backend.setHistoryLimit(mb);
                      await _load();
                    },
                  ),
                ],
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
      ],
    );
  }
}
