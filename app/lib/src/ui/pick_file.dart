// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';

import '../folders.dart';

/// Pulsante "Sfoglia…" accanto a un campo che vuole il percorso di un file.
class BrowseButton extends StatelessWidget {
  const BrowseButton({
    super.key,
    required this.label,
    required this.extensions,
    required this.onPicked,
  });

  /// Tipo di file, per la finestra del sistema.
  final String label;
  final List<String> extensions;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Scegli un file',
    icon: const Icon(Icons.folder_open),
    onPressed: () async {
      final path = await pickFile(label, extensions);
      if (path != null) onPicked(path);
    },
  );
}

/// Percorso del file scelto, `null` se si annulla. Su telefoni e TV il file
/// scelto è una copia provvisoria: se ne tiene una nei dati dell'app.
Future<String?> pickFile(String label, List<String> extensions) async {
  final file = await openFile(
    acceptedTypeGroups: [
      // I telefoni filtrano per tipo e non per estensione: lì si vede tutto.
      if (!AppFolders.mobile) XTypeGroup(label: label, extensions: extensions),
      if (!AppFolders.mobile) const XTypeGroup(label: 'Tutti i file'),
    ],
  );
  if (file == null || !AppFolders.mobile) return file?.path;
  final folders = await AppFolders.find();
  final dir = Directory('${folders.data.root}/file')
    ..createSync(recursive: true);
  final name = file.name.isEmpty ? 'playlist' : file.name;
  final dot = name.lastIndexOf('.');
  final target = createFreeFile(
    dir.path,
    safeFileName(dot > 0 ? name.substring(0, dot) : name, fallback: 'file'),
    dot > 0 ? name.substring(dot + 1) : 'm3u',
  );
  await target.writeAsBytes(await file.readAsBytes());
  return target.path;
}
