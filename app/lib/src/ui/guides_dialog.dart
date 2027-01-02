// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart' show redactUrl;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../library_controller.dart';
import 'guide_sources_dialog.dart';
import 'several_dialog.dart';
import 'playlist_manager.dart' show formatWhen;
import 'pick_file.dart';

/// TV guides (XMLTV): those of the playlists and those added by hand.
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

  /// Files chosen here and not added (yet).
  final _picked = <String>{};

  LibraryController get lib => widget.library;

  @override
  void initState() {
    super.initState();
    // Download finished, for better or worse: the state is refreshed.
    _events = lib.backend.epgEvents.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _events.cancel();
    _picked.forEach(AppFolders.forgetPicked);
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
      error = tr('Operation failed', 'Operazione non riuscita');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _add() => _run(() async {
    final location = _location.text;
    final picked = _picked.remove(location.trim());
    final error = await lib.addGuide(name: _name.text, location: location);
    if (error == null && mounted) {
      _name.clear();
      _location.clear();
    }
    if (error != null && picked) {
      mounted
          ? _picked.add(location.trim())
          : await AppFolders.forgetPicked(location.trim());
    }
    return error;
  });

  Future<void> _choose() async {
    final picked = await chooseGuideSources(
      context,
      (path, [data]) async => path == 'guideCheck'
          ? lib.guideSources.check(data?['ids'])
          : lib.guideSources.countries(await lib.guides()),
    );
    if (picked == null) return;
    await _run(() async {
      try {
        await lib.guideSources.add(picked, lib);
        return null;
      } on RemoteRefused catch (e) {
        return e.message;
      }
    });
  }

  Future<void> _remove(String name) => _run(() async {
    await lib.removeGuide(name);
    return null;
  });

  Future<void> _removeSeveral(List<String> names) async {
    final ticked = await chooseGuidesToRemove(context, names);
    if (ticked == null) return;
    await _run(() async {
      for (final name in ticked) {
        await lib.removeGuide(name);
      }
      return null;
    });
  }

  /// Name to show: for the playlists' guides, the playlist's own.
  String _titleOf(EpgSource g) {
    if (!AppServices.isPlaylistGuide(g.name)) return g.name;
    final id = g.name.split(':')[1];
    final source = lib.sources.where((s) => s.id == id).firstOrNull;
    return tr(
      'From the playlist ${source?.name ?? ''}',
      'Dalla playlist ${source?.name ?? ''}',
    ).trim();
  }

  Widget _row(BuildContext context, EpgSource g) {
    final scheme = Theme.of(context).colorScheme;
    final title = _titleOf(g);
    final state = g.error != null
        ? tr('Error: ${g.error}', 'Errore: ${g.error}')
        : g.importedAt == null
        ? tr('On its way…', 'In arrivo…')
        : tr(
            'Updated on ${formatWhen(g.importedAt)}',
            'Aggiornata il ${formatWhen(g.importedAt)}',
          );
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
              tooltip: tr('Delete the guide $title', 'Elimina la guida $title'),
              onPressed: _busy ? null : () => _remove(g.name),
              icon: const Icon(Icons.delete_outline),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guides = _guides;
    final own = [
      for (final g in guides ?? const <EpgSource>[])
        if (!AppServices.isPlaylistGuide(g.name)) g.name,
    ];
    return AlertDialog(
      title: Text(tr('TV guides', 'Guide TV')),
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
              Text(tr('No guides, for now.', 'Nessuna guida, per ora.'))
            else
              for (final g in guides) _row(context, g),
            if (own.length > 1)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _removeSeveral(own),
                icon: const Icon(Icons.checklist),
                label: Text(tr('Remove several…', 'Togli più guide…')),
              ),
            const Divider(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _choose,
              icon: const Icon(Icons.public),
              label: Text(tr('Choose by country…', 'Scegli per Paese…')),
            ),
            Text(
              tr('Add a guide', 'Aggiungi una guida'),
              style: theme.textTheme.titleSmall,
            ),
            TextField(
              controller: _location,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: tr(
                  'Link (http, ftp, WebDAV) or path of the XMLTV file',
                  'Link (http, ftp, WebDAV) o percorso del file XMLTV',
                ),
                helperText: tr(
                  '.xml, .xml.gz and .xz files are fine',
                  'Vanno bene i file .xml, .xml.gz e .xz',
                ),
                suffixIcon: BrowseButton(
                  label: tr('XMLTV guide', 'Guida XMLTV'),
                  extensions: const ['xml', 'gz', 'xz'],
                  onPicked: (path) {
                    _picked.add(path);
                    _location.text = path;
                  },
                ),
              ),
              onSubmitted: (_) => _add(),
            ),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: tr('Name (optional)', 'Nome (facoltativo)'),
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
              tr(
                'If a channel is in several guides the first in the list applies. '
                    'User, password and token in the link go into the system keychain.',
                'Se un canale è in più guide vale la prima dell\'elenco. Utente, '
                    'password e token nel link vanno nel portachiavi del sistema.',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Close', 'Chiudi')),
        ),
        FilledButton(
          onPressed: _busy ? null : _add,
          child: Text(tr('Add', 'Aggiungi')),
        ),
      ],
    );
  }
}
