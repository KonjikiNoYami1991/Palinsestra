// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../app_tools.dart';

/// Backup, restore and WorldLiveTV check, inside Settings.
class ToolsSection extends StatefulWidget {
  const ToolsSection({
    super.key,
    required this.tools,
    this.pickFolder = _systemFolder,
  });

  final AppTools tools;

  /// Folder choice (replaceable in tests).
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
    final folder = await widget.pickFolder(tr('Save here', 'Salva qui'));
    if (folder == null) return;
    try {
      final path = await widget.tools.backup(folder);
      _backup = tr('Saved in $path', 'Salvato in $path');
    } on Object {
      _backup = tr(
        'Backup failed: cannot write to $folder',
        'Backup non riuscito: non riesco a scrivere in $folder',
      );
    }
  });

  Future<void> _restore() => _run(() async {
    final folder = await widget.pickFolder(
      tr('Restore this backup', 'Ripristina questo backup'),
    );
    if (folder == null) return;
    try {
      await widget.tools.restore(folder);
      _staged = true;
      _backup = tr(
        'Ready: the restore takes place at the next start and replaces '
            'the current playlists, favourites and settings.',
        'Pronto: il ripristino avviene alla prossima apertura e sostituisce '
            'playlist, preferiti e impostazioni di adesso.',
      );
    } on FormatException catch (e) {
      _backup = e.message;
    } on Object {
      _backup = tr(
        'Restore failed: cannot read $folder',
        'Ripristino non riuscito: non riesco a leggere $folder',
      );
    }
  });

  Future<void> _check() => _run(() async {
    _world = tr('Checking…', 'Controllo…');
    setState(() {});
    try {
      _world =
          await widget.tools.checkWorldLive() ??
          tr(
            'All ready for the WorldLiveTV channels',
            'Tutto pronto per i canali WorldLiveTV',
          );
    } on Object {
      _world = tr('Check failed', 'Controllo non riuscito');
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
        Text(
          tr(
            'Playlists, favourites, orders, reminders, rules and settings. '
                'The passwords stay in the system keychain: on another computer '
                'they must be typed again, and the VPNs imported again.',
            'Playlist, preferiti, ordini, promemoria, regole e impostazioni. '
                'Le password restano nel portachiavi del sistema: su un altro '
                'computer andranno riscritte, e le VPN importate di nuovo.',
          ),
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
              label: Text(tr('Save a backup…', 'Salva un backup…')),
            ),
            OutlinedButton.icon(
              key: const Key('settings-restore'),
              onPressed: _busy ? null : _restore,
              icon: const Icon(Icons.settings_backup_restore),
              label: Text(tr('Restore…', 'Ripristina…')),
            ),
            if (_staged)
              FilledButton(
                onPressed: widget.tools.quit,
                child: Text(
                  tr('Close Palinsestra now', 'Chiudi Palinsestra adesso'),
                ),
              ),
          ],
        ),
        status(_backup),
        heading(tr('WorldLiveTV channels', 'Canali WorldLiveTV')),
        OutlinedButton.icon(
          key: const Key('settings-worldlive'),
          onPressed: _busy ? null : _check,
          icon: const Icon(Icons.fact_check_outlined),
          label: Text(tr('Check if they work', 'Controlla se funzionano')),
        ),
        status(_world),
      ],
    );
  }
}
