// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';

/// Finestra per aggiungere una playlist (file locale o link).
Future<void> showAddSourceDialog(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (_) => _AddSourceDialog(library: library),
);

/// Elenco delle playlist con stato, aggiornamento ed eliminazione.
Future<void> showSourcesDialog(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (_) => _SourcesDialog(library: library),
);

class _AddSourceDialog extends StatefulWidget {
  const _AddSourceDialog({required this.library});

  final LibraryController library;

  @override
  State<_AddSourceDialog> createState() => _AddSourceDialogState();
}

class _AddSourceDialogState extends State<_AddSourceDialog> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_location.text.trim().isEmpty) return;
    setState(() => _busy = true);
    await widget.library.addSource(name: _name.text, location: _location.text);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Aggiungi playlist'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome (facoltativo)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _location,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Link (http/https) o percorso del file M3U',
            ),
            onSubmitted: (_) => _add(),
          ),
          const SizedBox(height: 12),
          Text(
            'Utente e password nel link non vengono salvati con la playlist. '
            'Finché non arriva il portachiavi del sistema valgono solo per '
            'questa sessione.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _busy ? null : _add,
        child: const Text('Aggiungi'),
      ),
    ],
  );
}

class _SourcesDialog extends StatelessWidget {
  const _SourcesDialog({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final sources = library.sources;
      return AlertDialog(
        title: const Text('Playlist'),
        content: SizedBox(
          width: 560,
          child: sources.isEmpty
              ? const Text('Nessuna playlist.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final s in sources)
                      _SourceTile(source: s, library: library),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => showAddSourceDialog(context, library),
            child: const Text('Aggiungi'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Chiudi'),
          ),
        ],
      );
    },
  );
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.source, required this.library});

  final PlaylistSource source;
  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final st = library.statusOf(source.id);
    final error = library.errors[source.id] ?? st?.error;
    final parts = [
      source.kind == SourceKind.url ? 'Link' : 'File',
      if (st?.entries case final n?) '$n voci',
      if (st?.updatedAt case final t?) 'aggiornata ${_date(t)}',
    ];
    return ListTile(
      leading: Icon(
        error == null ? Icons.check_circle_outline : Icons.error_outline,
        color: error == null ? null : Theme.of(context).colorScheme.error,
      ),
      title: Text(source.name),
      subtitle: Text(
        [parts.join(' · '), ?error].join('\n'),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: error != null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Aggiorna ora',
            icon: const Icon(Icons.refresh),
            onPressed: () => library.refreshNow(sourceId: source.id),
          ),
          IconButton(
            tooltip: 'Elimina',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => library.removeSource(source.id),
          ),
        ],
      ),
    );
  }

  static String _date(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
  }
}
