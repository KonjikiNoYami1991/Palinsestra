// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_tools.dart';

/// Backup, ripristino e controllo di WorldLiveTV in una finestra loro (dai
/// menù).
Future<void> showToolsDialog(BuildContext context, AppTools tools) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Backup e controlli'),
        scrollable: true,
        content: SizedBox(width: 480, child: ToolsSection(tools: tools)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );

/// Backup, ripristino e controllo di WorldLiveTV, dentro le Impostazioni.
class ToolsSection extends StatefulWidget {
  const ToolsSection({
    super.key,
    required this.tools,
    this.pickFolder = _systemFolder,
  });

  final AppTools tools;

  /// Scelta della cartella (sostituibile nei test).
  final Future<String?> Function(String button) pickFolder;

  static Future<String?> _systemFolder(String button) =>
      getDirectoryPath(confirmButtonText: button);

  @override
  State<ToolsSection> createState() => _ToolsSectionState();
}

class _ToolsSectionState extends State<ToolsSection> {
  bool _busy = false;
  bool _staged = false;
  String? _backup;
  String? _world;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(() async {
    final folder = await widget.pickFolder('Salva qui');
    if (folder == null) return;
    try {
      _backup = 'Salvato in ${await widget.tools.backup(folder)}';
    } on Object {
      _backup = 'Backup non riuscito: non riesco a scrivere in $folder';
    }
  });

  Future<void> _restore() => _run(() async {
    final folder = await widget.pickFolder('Ripristina questo backup');
    if (folder == null) return;
    try {
      await widget.tools.restore(folder);
      _staged = true;
      _backup =
          'Pronto: il ripristino avviene alla prossima apertura e sostituisce '
          'playlist, preferiti e impostazioni di adesso.';
    } on FormatException catch (e) {
      _backup = e.message;
    } on Object {
      _backup = 'Ripristino non riuscito: non riesco a leggere $folder';
    }
  });

  Future<void> _check() => _run(() async {
    _world = 'Controllo…';
    setState(() {});
    try {
      _world =
          await widget.tools.checkWorldLive() ??
          'Tutto pronto per i canali WorldLiveTV';
    } on Object {
      _world = 'Controllo non riuscito';
    }
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(text, style: t.titleSmall),
    );
    Widget status(String? text) => text == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(text)),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Backup'),
        const Text(
          'Playlist, preferiti, ordini, promemoria, regole e impostazioni. '
          'Le password restano nel portachiavi del sistema: su un altro '
          'computer andranno riscritte.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('settings-backup'),
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Salva un backup…'),
            ),
            OutlinedButton.icon(
              key: const Key('settings-restore'),
              onPressed: _busy ? null : _restore,
              icon: const Icon(Icons.settings_backup_restore),
              label: const Text('Ripristina…'),
            ),
            if (_staged)
              FilledButton(
                onPressed: widget.tools.quit,
                child: const Text('Chiudi Palinsestra adesso'),
              ),
          ],
        ),
        status(_backup),
        heading('Canali WorldLiveTV'),
        OutlinedButton.icon(
          key: const Key('settings-worldlive'),
          onPressed: _busy ? null : _check,
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Controlla se funzionano'),
        ),
        status(_world),
      ],
    );
  }
}
