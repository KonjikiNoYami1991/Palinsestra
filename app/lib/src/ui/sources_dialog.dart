// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'import_dialog.dart';
import 'playlist_manager.dart';

/// Finestra per aggiungere una playlist (file locale o link).
Future<void> showAddSourceDialog(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (_) => _AddSourceDialog(library: library),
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
  bool _choose = true;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_location.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final id = await widget.library.addSource(
      name: _name.text,
      location: _location.text,
      choose: _choose,
    );
    if (!mounted) return;
    navigator.pop();
    final context2 = navigator.context;
    if (!context2.mounted) return;
    // Prima le liste "sorelle": se è la nuova versione di una playlist che
    // c'è già, non serve scegliere di nuovo.
    if (await offerSisters(context2, widget.library, id)) return;
    if (_choose && context2.mounted) {
      await showImportChoice(context2, widget.library, id, isNew: true);
    }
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
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _choose,
            onChanged: (v) => setState(() => _choose = v ?? true),
            title: const Text('Scegli gruppi e canali prima di importare'),
          ),
          Text(
            'Utente, password e token nel link vanno nel portachiavi del '
            'sistema: con la playlist resta solo l\'indirizzo senza segreti.',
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
