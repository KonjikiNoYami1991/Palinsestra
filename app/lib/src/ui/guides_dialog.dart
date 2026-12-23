// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart' show redactUrl;
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'playlist_manager.dart' show formatWhen;
import 'pick_file.dart';

/// Guide TV (XMLTV): quelle delle playlist e quelle aggiunte a mano.
Future<void> showGuidesDialog(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (_) => _GuidesDialog(library: library),
);

class _GuidesDialog extends StatefulWidget {
  const _GuidesDialog({required this.library});

  final LibraryController library;

  @override
  State<_GuidesDialog> createState() => _GuidesDialogState();
}

class _GuidesDialogState extends State<_GuidesDialog> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  late final StreamSubscription<EpgRefreshEvent> _events;
  List<EpgSource>? _guides;
  bool _busy = false;
  String? _error;

  LibraryController get lib => widget.library;

  @override
  void initState() {
    super.initState();
    // Scaricamento finito, bene o male: si aggiorna lo stato.
    _events = lib.backend.epgEvents.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _events.cancel();
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final all = await lib.guides();
    if (mounted) setState(() => _guides = all);
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await action();
      await _load();
    } on Object {
      error = 'Operazione non riuscita';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _add() => _run(() async {
    final error = await lib.addGuide(
      name: _name.text,
      location: _location.text,
    );
    if (error == null && mounted) {
      _name.clear();
      _location.clear();
    }
    return error;
  });

  Future<void> _remove(String name) => _run(() async {
    await lib.removeGuide(name);
    return null;
  });

  /// Nome da mostrare: per le guide delle playlist, quello della playlist.
  String _titleOf(EpgSource g) {
    if (!AppServices.isPlaylistGuide(g.name)) return g.name;
    final id = g.name.split(':')[1];
    final source = lib.sources.where((s) => s.id == id).firstOrNull;
    return 'Dalla playlist ${source?.name ?? ''}'.trim();
  }

  Widget _row(BuildContext context, EpgSource g) {
    final scheme = Theme.of(context).colorScheme;
    final title = _titleOf(g);
    final state = g.error != null
        ? 'Errore: ${g.error}'
        : g.importedAt == null
        ? 'In arrivo…'
        : 'Aggiornata il ${formatWhen(g.importedAt)}';
    final location = g.feed!.kind == EpgFeedKind.url
        ? redactUrl(g.feed!.location)
        : g.feed!.location;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        g.error != null
            ? Icons.error_outline
            : g.importedAt == null
            ? Icons.downloading
            : Icons.event_available,
        color: g.error != null ? scheme.error : null,
      ),
      title: Text(title),
      subtitle: Text('$state\n$location'),
      isThreeLine: true,
      trailing: AppServices.isPlaylistGuide(g.name)
          ? null
          : IconButton(
              tooltip: 'Elimina la guida $title',
              onPressed: _busy ? null : () => _remove(g.name),
              icon: const Icon(Icons.delete_outline),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guides = _guides;
    return AlertDialog(
      title: const Text('Guide TV'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (guides == null)
              const LinearProgressIndicator()
            else if (guides.isEmpty)
              const Text('Nessuna guida, per ora.')
            else
              for (final g in guides) _row(context, g),
            const Divider(height: 8),
            Text('Aggiungi una guida', style: theme.textTheme.titleSmall),
            TextField(
              controller: _location,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Link (http, ftp, WebDAV) o percorso del file XMLTV',
                helperText: 'Vanno bene i file .xml e .xml.gz',
                suffixIcon: BrowseButton(
                  label: 'Guida XMLTV',
                  extensions: const ['xml', 'gz'],
                  onPicked: (path) => _location.text = path,
                ),
              ),
              onSubmitted: (_) => _add(),
            ),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Nome (facoltativo)',
              ),
              onSubmitted: (_) => _add(),
            ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Text(
              'Se un canale è in più guide vale la prima dell\'elenco. Utente, '
              'password e token nel link vanno nel portachiavi del sistema.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Chiudi'),
        ),
        FilledButton(
          onPressed: _busy ? null : _add,
          child: const Text('Aggiungi'),
        ),
      ],
    );
  }
}
