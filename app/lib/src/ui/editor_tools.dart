// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';

import '../library_controller.dart';
import 'playlist_manager.dart' show formatWhen;

/// Strumenti dell'editor delle figlie: vista grezza, abbinamento alla guida,
/// versioni salvate ed esportazione.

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
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _VersionsDialog(library, source),
        ),
        child: const Text('Versioni salvate…'),
      ),
      MenuItemButton(
        key: const Key('tool-export'),
        leadingIcon: const Icon(Icons.file_download_outlined),
        onPressed: () => showExportDialog(context, library, source),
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
        version: true,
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

// --------------------------------------------------------------- versioni

class _VersionsDialog extends StatefulWidget {
  const _VersionsDialog(this.library, this.source);

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<_VersionsDialog> createState() => _VersionsDialogState();
}

class _VersionsDialogState extends State<_VersionsDialog> {
  List<DerivedVersion>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await widget.library.derivedVersions(widget.source.id);
    if (mounted) setState(() => _list = l);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return AlertDialog(
      title: const Text('Versioni salvate'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Una versione si salva da sola prima delle modifiche (al più '
              'una ogni dieci minuti), sempre prima del testo a mano e dei '
              'ripristini; si tengono le ultime ${LibraryStore.keptVersions}. '
              'Ripristinare si può annullare.',
            ),
            const SizedBox(height: 8),
            if (list == null)
              const Center(child: CircularProgressIndicator())
            else if (list.isEmpty)
              const Text('Ancora nessuna versione.')
            else
              for (final v in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(v.label),
                  subtitle: Text(
                    '${formatWhen(v.at.toLocal())} · ${v.entries} canali',
                  ),
                  trailing: TextButton(
                    key: Key('version-restore-${v.id}'),
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      await widget.library.restoreVersion(
                        widget.source.id,
                        v.id,
                      );
                      nav.pop();
                    },
                    child: const Text('Ripristina'),
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('version-save'),
          onPressed: () async {
            final saved = await widget.library.saveDerivedVersion(
              widget.source.id,
              'Salvata a mano',
            );
            if (!context.mounted) return;
            _say(
              context,
              saved ? 'Versione salvata' : 'Uguale all\'ultima versione',
            );
            await _load();
          },
          child: const Text('Salva adesso'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- esportazione

/// Esporta una playlist (figlia o originale) in M3U, M3U per Kodi, JSON o CSV.
Future<void> showExportDialog(
  BuildContext context,
  LibraryController library,
  PlaylistSource source,
) => showDialog<void>(
  context: context,
  builder: (_) => _ExportDialog(library, source),
);

class _ExportDialog extends StatefulWidget {
  const _ExportDialog(this.library, this.source);

  final LibraryController library;
  final PlaylistSource source;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  var _credentials = false;
  var _format = M3uExportFormat.original;

  static bool get _desktop =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  /// Etichetta e spiegazione di ogni formato, per il menù.
  static const _formats = {
    M3uExportFormat.original: (
      'M3U così com\'è',
      'Lo stesso testo della playlist.',
    ),
    M3uExportFormat.standard: (
      'M3U per i lettori più comuni',
      'Gruppo sempre in group-title, User-Agent e Referer come #EXTVLCOPT.',
    ),
    M3uExportFormat.kodi: (
      'M3U per Kodi (IPTV Simple)',
      'Gli header vanno in fondo all\'indirizzo dopo "|".',
    ),
    M3uExportFormat.json: ('JSON', 'Per script e altri programmi.'),
    M3uExportFormat.csv: (
      'CSV',
      'Per i fogli di calcolo: nome, gruppo, tvg-*, durata, indirizzo.',
    ),
  };

  /// Testo nel formato scelto (le credenziali sono già tolte, se richiesto).
  Future<String?> _text() async {
    final text = await widget.library.exportDerived(
      widget.source.id,
      withCredentials: _credentials,
    );
    if (text == null || _format == M3uExportFormat.original) return text;
    return exportDocument(M3uDocument.parseString(text), _format);
  }

  Future<void> _copy() async {
    final text = await _text();
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _say(context, 'Testo copiato negli appunti');
  }

  Future<void> _save() async {
    final ext = _format.extension;
    String? path;
    if (_desktop) {
      final loc = await getSaveLocation(
        suggestedName:
            '${safeFileName(widget.source.name, fallback: 'playlist')}.$ext',
        acceptedTypeGroups: [
          switch (_format) {
            M3uExportFormat.json => const XTypeGroup(
              label: 'JSON',
              extensions: ['json'],
            ),
            M3uExportFormat.csv => const XTypeGroup(
              label: 'CSV',
              extensions: ['csv'],
            ),
            _ => const XTypeGroup(
              label: 'Playlist M3U',
              extensions: ['m3u', 'm3u8'],
            ),
          },
        ],
      );
      if (loc == null) return;
      path = loc.path;
    }
    try {
      var out = await widget.library.exportDerivedFile(
        widget.source.id,
        withCredentials: _credentials,
        path: path,
      );
      if (out != null && _format != M3uExportFormat.original) {
        // Il file M3U appena scritto diventa il formato scelto.
        final text = await _text();
        if (text == null) return;
        var target = out;
        if (path == null) {
          final file = File(out);
          target = createFreeFile(
            file.parent.path,
            safeFileName(widget.source.name, fallback: 'playlist'),
            ext,
          ).path;
          file.deleteSync();
        }
        File(target).writeAsStringSync(text, flush: true);
        out = target;
      }
      if (mounted && out != null) _say(context, 'Salvata in $out');
    } catch (e) {
      if (mounted) _say(context, 'Esportazione non riuscita: $e');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Esporta ${widget.source.name}'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Di base utenti, password e token negli indirizzi diventano '
            '"xxx". La playlist non cambia: si esporta una copia.',
          ),
          const SizedBox(height: 16),
          DropdownMenu<M3uExportFormat>(
            key: const Key('export-format'),
            label: const Text('Formato'),
            expandedInsets: EdgeInsets.zero,
            initialSelection: _format,
            onSelected: (f) => setState(() => _format = f ?? _format),
            dropdownMenuEntries: [
              for (final MapEntry(:key, :value) in _formats.entries)
                DropdownMenuEntry(value: key, label: value.$1),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_formats[_format]!.$2),
          ),
          SwitchListTile(
            key: const Key('export-credentials'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Includi le credenziali'),
            subtitle: const Text(
              'Solo per un file che resta tuo: chi lo riceve può usare il '
              'tuo abbonamento.',
            ),
            value: _credentials,
            onChanged: (v) => setState(() => _credentials = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Chiudi'),
      ),
      TextButton(
        key: const Key('export-copy'),
        onPressed: _copy,
        child: const Text('Copia il testo'),
      ),
      FilledButton(
        key: const Key('export-save'),
        onPressed: _save,
        child: Text(_desktop ? 'Salva come…' : 'Salva il file'),
      ),
    ],
  );
}
