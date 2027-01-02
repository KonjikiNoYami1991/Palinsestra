// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';
import 'dart:isolate';

import 'package:backend_core/backend_core.dart' show EditorContent;
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../library_controller.dart';
import 'ask_before_leaving.dart';
import 'editor_rows.dart';
import 'export_dialog.dart';
import 'load_failed.dart';
import 'page_scaffold.dart';
import 'pick_file.dart';
import 'version_history_page.dart';

/// Tools of the child editor: raw view, guide matching, version history.

// Built outside the widgets: they go to the background process.
void Function(DerivedState) _applyRaw(
  String text,
  String seen, {
  required bool anyway,
}) => (s) {
  if (!anyway && s.rawText != seen) throw const _ChangedMeanwhile();
  s.applyRawText(text, seen: seen);
};
void Function(DerivedState) _setTvgIds(Map<EntryId, String> ids) => onEntries(
  [...ids.keys],
  (s, at) => s.setTvgIds({
    for (final MapEntry(key: id, value: i) in at.entries) i: ids[id]!,
  }),
);
Future<({String text, int count})> _readM3u(String path) => Isolate.run(() {
  final doc = M3uDocument.parse(File(path).readAsBytesSync());
  return (text: doc.toText(), count: doc.entries.length);
});

/// The child is no longer the one whose text was being edited.
class _ChangedMeanwhile implements Exception {
  const _ChangedMeanwhile();
}

/// "Tools" menu of the Editor tab.
class EditorToolsMenu extends StatelessWidget {
  const EditorToolsMenu({
    super.key,
    required this.library,
    required this.source,
  });

  final LibraryController library;
  final PlaylistSource source;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    builder: (context, menu, _) => OutlinedButton.icon(
      key: const Key('editor-tools'),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      icon: const Icon(Icons.construction),
      label: Text(tr('Tools', 'Strumenti')),
    ),
    menuChildren: [
      MenuItemButton(
        key: const Key('tool-raw'),
        leadingIcon: const Icon(Icons.code),
        onPressed: () => _open(context, RawTextPage(library, source)),
        child: Text(tr('Raw view', 'Vista grezza')),
      ),
      MenuItemButton(
        key: const Key('tool-guide'),
        leadingIcon: const Icon(Icons.event_note),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _GuideMatchDialog(library, source),
        ),
        child: Text(tr('Match to the guide…', 'Abbina alla guida…')),
      ),
      MenuItemButton(
        key: const Key('tool-versions'),
        leadingIcon: const Icon(Icons.history),
        onPressed: () =>
            showVersionHistory(context, library, HistoryScope.editor, source),
        child: Text(tr('Version history', 'Cronologia delle versioni')),
      ),
      MenuItemButton(
        key: const Key('tool-export'),
        leadingIcon: const Icon(Icons.file_download_outlined),
        onPressed: () =>
            showExportDialog(context, library, source, seen: false),
        child: Text(tr('Export…', 'Esporta…')),
      ),
    ],
  );

  static void _open(BuildContext context, Widget page) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => page, fullscreenDialog: true));
}

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Closes the window of [context], unless it is already being closed: what lies
/// below stays where it is.
void _close(BuildContext context) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
}

// ---------------------------------------------------------------- raw view

/// The child's text, editable by hand. "Apply" reads it again: entries that
/// stayed the same (or with the same stream) keep following the parent.
class RawTextPage extends StatefulWidget {
  const RawTextPage(this.library, this.source, {super.key});

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<RawTextPage> createState() => _RawTextPageState();
}

/// Beyond this many characters a text field stops at every letter typed: the
/// text is edited in a file.
const _fieldLimit = 300000;

enum _Conflict { reload, anyway }

class _RawTextPageState extends State<RawTextPage> {
  final _text = TextEditingController();
  String? _original;
  Object? _error;
  bool _busy = false;

  bool get _long => (_original?.length ?? 0) > _fieldLimit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final t = await widget.library.derivedText(widget.source.id) ?? '';
      if (!mounted) return;
      setState(() {
        _error = null;
        _original = t;
        if (!_long) _text.text = t;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _apply(String text, {bool anyway = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    var conflict = false;
    String? said;
    try {
      final changed = await widget.library.editDerived(
        widget.source.id,
        tr('Text edit', 'Modifica del testo'),
        _applyRaw(text, _original!, anyway: anyway),
        alone: true,
      );
      said = changed
          ? tr(
              'Text applied: you can undo it from the editor',
              'Testo applicato: puoi annullare dall\'editor',
            )
          : tr('No changes', 'Nessun cambiamento');
      if (mounted) _close(context);
    } on _ChangedMeanwhile {
      conflict = mounted;
      if (!mounted) {
        said = tr(
          'Text not applied: the playlist had changed meanwhile',
          'Testo non applicato: nel frattempo la playlist era cambiata',
        );
      }
    } catch (e) {
      said = tr('Text not applied: $e', 'Testo non applicato: $e');
    }
    if (said != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(said)));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (conflict) await _askConflict(text);
  }

  Future<void> _askConflict(String text) async {
    final chosen = await showDialog<_Conflict>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr(
            'The playlist has changed meanwhile',
            'Nel frattempo la playlist è cambiata',
          ),
        ),
        content: Text(
          tr(
            'It was updated after you opened this text. Your text can take its '
                'place: the channels that arrived meanwhile come back at the next '
                'update of the parents.',
            'Si è aggiornata dopo che hai aperto questo testo. Il tuo testo può '
                'prendere il suo posto: i canali arrivati nel frattempo tornano al '
                'prossimo aggiornamento delle madri.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          if (!_long)
            TextButton(
              key: const Key('raw-reload'),
              onPressed: () => Navigator.pop(context, _Conflict.reload),
              child: Text(
                tr(
                  'Reload the text and lose mine',
                  'Ricarica il testo e perdi il mio',
                ),
              ),
            ),
          FilledButton(
            key: const Key('raw-anyway'),
            onPressed: () => Navigator.pop(context, _Conflict.anyway),
            child: Text(tr('Apply mine anyway', 'Applica comunque il mio')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (chosen) {
      case _Conflict.reload:
        await _load();
      case _Conflict.anyway:
        await _apply(text, anyway: true);
      case null:
    }
  }

  Future<void> _toFile() async {
    String? said;
    try {
      if (await saveTextFile(
            widget.source.name,
            'm3u',
            _original!,
            replace: askReplace(context),
            own: widget.library.ownFiles,
          )
          case final where?) {
        said = tr('Saved: $where', 'Salvato: $where');
      }
    } on NoPlaceToSave {
      said = tr(
        'There is no app here to choose where to save the file',
        'Qui non c\'è un\'app per scegliere dove salvare il file',
      );
    } on OwnPlaylistFile catch (e) {
      said = '$e';
    } on Object catch (e) {
      said = tr('Not saved: $e', 'Non salvato: $e');
    }
    if (said != null && mounted) _say(context, said);
  }

  Future<void> _fromFile() async {
    final String? path;
    try {
      path = await pickFile('M3U', const ['m3u', 'm3u8', 'txt']);
    } on Object {
      if (!mounted) return;
      return _say(
        context,
        tr(
          'There is no app here to choose a file',
          'Qui non c\'è un\'app per scegliere un file',
        ),
      );
    }
    if (path == null) return;
    final ({String text, int count}) file;
    try {
      file = await _readM3u(path);
      // There it is a copy made for us.
      if (AppFolders.mobile) await File(path).delete();
    } on Object catch (e) {
      if (!mounted) return;
      return _say(
        context,
        tr('The file cannot be read: $e', 'Il file non si legge: $e'),
      );
    }
    if (!mounted) return;
    if (file.count == 0) {
      return _say(
        context,
        tr(
          'There are no channels in that file',
          'In quel file non ci sono canali',
        ),
      );
    }
    final now = _channels;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Replace with the file?', 'Sostituire con il file?')),
        content: Text(
          tr(
            'Channels in the file: ${file.count}. Channels here: $now. Those '
                'missing from the file are removed from this child; you can undo it '
                'from the editor.',
            'Canali nel file: ${file.count}. Canali qui: $now. Quelli che nel '
                'file mancano vengono tolti da questa figlia; puoi annullare '
                'dall\'editor.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            key: const Key('raw-file-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Replace', 'Sostituisci')),
          ),
        ],
      ),
    );
    if ((ok ?? false) && mounted) await _apply(file.text);
  }

  int get _channels =>
      RegExp('^#EXTINF', multiLine: true).allMatches(_original!).length;

  Widget _tooLong() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'This text is too long to be edited here ($_channels channels). '
                  'Save it to a file, change it with another program and apply it '
                  'from there.',
              'Questo testo è troppo lungo per modificarlo qui ($_channels '
                  'canali). Salvalo su un file, cambialo con un altro programma e '
                  'applicalo da lì.',
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('raw-to-file'),
            autofocus: true,
            onPressed: _busy ? null : _toFile,
            icon: const Icon(Icons.save_alt),
            label: Text(
              tr('Save the text to a file…', 'Salva il testo su un file…'),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            key: const Key('raw-from-file'),
            onPressed: _busy ? null : _fromFile,
            icon: const Icon(Icons.file_open_outlined),
            label: Text(tr('Apply from a file…', 'Applica da un file…')),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AskBeforeLeaving(
    // While it is being applied there is nothing left to lose.
    changed: () =>
        !_busy && !_long && _original != null && _text.text != _original,
    child: _page(context),
  );

  Widget _page(BuildContext context) => PageScaffold(
    appBar: AppBar(
      title: Text(
        tr('Text of ${widget.source.name}', 'Testo di ${widget.source.name}'),
      ),
      leading: IconButton(
        tooltip: tr('Close without applying', 'Chiudi senza applicare'),
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.maybePop(context),
      ),
      actions: [
        if (!_long)
          FilledButton(
            key: const Key('raw-apply'),
            onPressed: _original == null || _busy
                ? null
                : () => _apply(_text.text),
            child: Text(tr('Apply', 'Applica')),
          ),
        const SizedBox(width: 8),
      ],
      bottom: _busy
          ? const PreferredSize(
              preferredSize: Size.fromHeight(4),
              child: LinearProgressIndicator(),
            )
          : null,
    ),
    body: _original == null
        ? _error == null
              ? const Center(child: CircularProgressIndicator())
              : LoadFailed(_error!, _load)
        : _long
        ? _tooLong()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  tr(
                    'The entries you leave the same, or with the same address, keep '
                        'following the parent; the others become yours. The original playlist '
                        'does not change.',
                    'Le voci che lasci uguali, o con lo stesso indirizzo, '
                        'continuano a seguire la madre; le altre diventano tue. '
                        'La playlist originale non cambia.',
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    key: const Key('raw-text'),
                    controller: _text,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      labelText: tr('M3U text', 'Testo M3U'),
                    ),
                  ),
                ),
              ),
            ],
          ),
  );
}

// --------------------------------------------------------- guide matching

class _GuideMatchDialog extends StatefulWidget {
  const _GuideMatchDialog(this.library, this.source);

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<_GuideMatchDialog> createState() => _GuideMatchDialogState();
}

class _GuideMatchDialogState extends State<_GuideMatchDialog> {
  List<TvgSuggestion>? _list;
  List<EditorRow> _rows = const [];
  Object? _error;
  bool _busy = false;
  final _chosen = <int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final id = widget.source.id;
      final (EditorContent? view, all) = await (
        widget.library.editorView(id),
        widget.library.tvgSuggestions(id),
      ).wait;
      if (!mounted) return;
      final rows = view?.rows ?? const <EditorRow>[];
      final l = [
        // An update between the two answers would put them out of step.
        for (final s in all)
          if (s.index < rows.length && rows[s.index].title == s.title) s,
      ];
      setState(() {
        _rows = rows;
        _list = l;
        _chosen.addAll([
          for (final s in l)
            if (s.sure) s.index,
        ]);
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _apply() async {
    if (_busy) return;
    setState(() => _busy = true);
    final at = rowIds(_rows);
    final ids = {
      for (final s in _list!)
        if (_chosen.contains(s.index)) at[s.index]: s.id,
    };
    String? said;
    try {
      await widget.library.editDerived(
        widget.source.id,
        tr(
          'Match ${ids.length} channels to the guide',
          'Abbina ${ids.length} canali alla guida',
        ),
        _setTvgIds(ids),
      );
      if (mounted) _close(context);
      return;
    } on ArgumentError catch (e) {
      said = '${e.message}';
    } on Object catch (e) {
      said = tr('Edit failed: $e', 'Modifica non riuscita: $e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(context, said);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return AlertDialog(
      title: Text(tr('Match to the guide', 'Abbina alla guida')),
      scrollable: list == null || list.isEmpty,
      content: SizedBox(
        width: 520,
        child: switch (list) {
          null when _error != null => LoadFailed(_error!, _load),
          null => const Center(child: CircularProgressIndicator()),
          [] => Text(
            tr(
              'No suggestions: the channels already have a tvg-id of the guide, '
                  'or no name resembles those of the guide (or no guide is loaded).',
              'Nessuna proposta: i canali hanno già un tvg-id della guida, '
                  'oppure nessun nome somiglia a quelli della guida (o non c\'è '
                  'una guida caricata).',
            ),
          ),
          _ => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'It writes the tvg-id only in the channels you choose. The safe '
                      'ones are already ticked; names with different numbers are never '
                      'suggested.',
                  'Scrive il tvg-id solo nei canali che scegli. I sicuri sono '
                      'già spuntati; i nomi con numeri diversi non vengono mai '
                      'proposti.',
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    key: const Key('guide-all'),
                    onPressed: () => setState(
                      () => _chosen.addAll(list.map((s) => s.index)),
                    ),
                    child: Text(tr('All', 'Tutti')),
                  ),
                  TextButton(
                    key: const Key('guide-sure'),
                    onPressed: () => setState(() {
                      _chosen
                        ..clear()
                        ..addAll([
                          for (final s in list)
                            if (s.sure) s.index,
                        ]);
                    }),
                    child: Text(tr('Only the safe ones', 'Solo i sicuri')),
                  ),
                  TextButton(
                    onPressed: () => setState(_chosen.clear),
                    child: Text(tr('None', 'Nessuno')),
                  ),
                ],
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final s in list)
                      CheckboxListTile(
                        key: Key('guide-${s.index}'),
                        value: _chosen.contains(s.index),
                        onChanged: (v) => setState(
                          () => v ?? false
                              ? _chosen.add(s.index)
                              : _chosen.remove(s.index),
                        ),
                        title: Text('${s.title} → ${s.name}'),
                        subtitle: Text(
                          '${s.id} · '
                          '${s.sure ? tr('certain', 'sicuro') : tr('similarity ${(s.score * 100).round()}%', 'somiglianza ${(s.score * 100).round()}%')}'
                          '${s.current == null ? '' : tr(' · now ${s.current}', ' · ora ${s.current}')}',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close', 'Chiudi')),
        ),
        if (list != null && list.isNotEmpty)
          FilledButton(
            key: const Key('guide-apply'),
            onPressed: _chosen.isEmpty || _busy ? null : _apply,
            child: Text(
              tr('Match (${_chosen.length})', 'Abbina (${_chosen.length})'),
            ),
          ),
      ],
    );
  }
}
