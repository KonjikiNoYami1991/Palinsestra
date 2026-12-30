// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'export_dialog.dart';
import 'version_history_page.dart';

/// Strumenti dell'editor delle figlie: vista grezza, abbinamento alla guida,
/// cronologia delle versioni.

// Costruite fuori dai widget: vanno nel processo in background.
void Function(DerivedState) _applyRaw(String text) =>
    (s) => s.applyRawText(text);
void Function(DerivedState) _setTvgIds(Map<int, String> ids) =>
    (s) => s.setTvgIds(ids);

/// Menu "Strumenti" della scheda Editor.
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
      label: const Text('Strumenti'),
    ),
    menuChildren: [
      MenuItemButton(
        key: const Key('tool-raw'),
        leadingIcon: const Icon(Icons.code),
        onPressed: () => _open(context, RawTextPage(library, source)),
        child: const Text('Vista grezza'),
      ),
      MenuItemButton(
        key: const Key('tool-guide'),
        leadingIcon: const Icon(Icons.event_note),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _GuideMatchDialog(library, source),
        ),
        child: const Text('Abbina alla guida…'),
      ),
      MenuItemButton(
        key: const Key('tool-versions'),
        leadingIcon: const Icon(Icons.history),
        onPressed: () =>
            showVersionHistory(context, library, HistoryScope.editor, source),
        child: const Text('Cronologia delle versioni'),
      ),
      MenuItemButton(
        key: const Key('tool-export'),
        leadingIcon: const Icon(Icons.file_download_outlined),
        onPressed: () =>
            showExportDialog(context, library, source, seen: false),
        child: const Text('Esporta…'),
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

// ------------------------------------------------------------ vista grezza

/// Il testo della figlia, modificabile a mano. "Applica" lo rilegge: le voci
/// rimaste uguali (o con lo stesso stream) continuano a seguire la madre.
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
        'Modifica del testo',
        _applyRaw(_text.text),
        alone: true,
      );
      nav.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            changed
                ? 'Testo applicato: puoi annullare dall\'editor'
                : 'Nessun cambiamento',
          ),
        ),
      );
    } catch (e) {
      if (mounted) _say(context, 'Testo non applicato: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('Testo di ${widget.source.name}'),
      leading: IconButton(
        tooltip: 'Chiudi senza applicare',
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.pop(context),
      ),
      actions: [
        FilledButton(
          key: const Key('raw-apply'),
          onPressed: _original == null ? null : _apply,
          child: const Text('Applica'),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: _original == null
        ? const Center(child: CircularProgressIndicator())
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  'Le voci che lasci uguali, o con lo stesso indirizzo, '
                  'continuano a seguire la madre; le altre diventano tue. '
                  'La playlist originale non cambia.',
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
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Testo M3U',
                    ),
                  ),
                ),
              ),
            ],
          ),
  );
}

// ------------------------------------------------------ abbinamento guida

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
      'Abbina ${ids.length} canali alla guida',
      _setTvgIds(ids),
    );
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return AlertDialog(
      title: const Text('Abbina alla guida'),
      scrollable: list == null || list.isEmpty,
      content: SizedBox(
        width: 520,
        child: switch (list) {
          null => const Center(child: CircularProgressIndicator()),
          [] => const Text(
            'Nessuna proposta: i canali hanno già un tvg-id della guida, '
            'oppure nessun nome somiglia a quelli della guida (o non c\'è '
            'una guida caricata).',
          ),
          _ => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Scrive il tvg-id solo nei canali che scegli. I sicuri sono '
                'già spuntati; i nomi con numeri diversi non vengono mai '
                'proposti.',
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    key: const Key('guide-all'),
                    onPressed: () => setState(
                      () => _chosen.addAll(list.map((s) => s.index)),
                    ),
                    child: const Text('Tutti'),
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
                    child: const Text('Solo i sicuri'),
                  ),
                  TextButton(
                    onPressed: () => setState(_chosen.clear),
                    child: const Text('Nessuno'),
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
                          '${s.sure ? 'sicuro' : 'somiglianza ${(s.score * 100).round()}%'}'
                          '${s.current == null ? '' : ' · ora ${s.current}'}',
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
          child: const Text('Chiudi'),
        ),
        if (list != null && list.isNotEmpty)
          FilledButton(
            key: const Key('guide-apply'),
            onPressed: _chosen.isEmpty ? null : _apply,
            child: Text('Abbina (${_chosen.length})'),
          ),
      ],
    );
  }
}
