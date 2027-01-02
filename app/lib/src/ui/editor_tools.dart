// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'export_dialog.dart';
import 'page_scaffold.dart';
import 'version_history_page.dart';

/// Tools of the child editor: raw view, guide matching, version history.

// Built outside the widgets: they go to the background process.
void Function(DerivedState) _applyRaw(String text) =>
    (s) => s.applyRawText(text);
void Function(DerivedState) _setTvgIds(Map<int, String> ids) =>
    (s) => s.setTvgIds(ids);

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

class _RawTextPageState extends State<RawTextPage> {
  final _text = TextEditingController();
  String? _original;

  @override
  void initState() {
    super.initState();
    widget.library.derivedText(widget.source.id).then((t) {
      if (!mounted) return;
      setState(() {
        _original = t ?? '';
        _text.text = _original!;
      });
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final changed = await widget.library.editDerived(
        widget.source.id,
        tr('Text edit', 'Modifica del testo'),
        _applyRaw(_text.text),
        alone: true,
      );
      nav.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            changed
                ? tr(
                    'Text applied: you can undo it from the editor',
                    'Testo applicato: puoi annullare dall\'editor',
                  )
                : tr('No changes', 'Nessun cambiamento'),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        _say(context, tr('Text not applied: $e', 'Testo non applicato: $e'));
      }
    }
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    appBar: AppBar(
      title: Text(
        tr('Text of ${widget.source.name}', 'Testo di ${widget.source.name}'),
      ),
      leading: IconButton(
        tooltip: tr('Close without applying', 'Chiudi senza applicare'),
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.pop(context),
      ),
      actions: [
        FilledButton(
          key: const Key('raw-apply'),
          onPressed: _original == null ? null : _apply,
          child: Text(tr('Apply', 'Applica')),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: _original == null
        ? const Center(child: CircularProgressIndicator())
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
  final _chosen = <int>{};

  @override
  void initState() {
    super.initState();
    widget.library.tvgSuggestions(widget.source.id).then((l) {
      if (!mounted) return;
      setState(() {
        _list = l;
        _chosen.addAll([
          for (final s in l)
            if (s.sure) s.index,
        ]);
      });
    });
  }

  Future<void> _apply() async {
    final list = _list!;
    final ids = {
      for (final s in list)
        if (_chosen.contains(s.index)) s.index: s.id,
    };
    final nav = Navigator.of(context);
    await widget.library.editDerived(
      widget.source.id,
      tr(
        'Match ${ids.length} channels to the guide',
        'Abbina ${ids.length} canali alla guida',
      ),
      _setTvgIds(ids),
    );
    nav.pop();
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
                          '${s.sure ? 'sicuro' : tr('similarity ${(s.score * 100).round()}%', 'somiglianza ${(s.score * 100).round()}%')}'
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
            onPressed: _chosen.isEmpty ? null : _apply,
            child: Text(
              tr('Match (${_chosen.length})', 'Abbina (${_chosen.length})'),
            ),
          ),
      ],
    );
  }
}
