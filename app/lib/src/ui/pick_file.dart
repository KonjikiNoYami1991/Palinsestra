// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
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

/// Su questo dispositivo non c'è un'app che faccia scegliere dove salvare
/// (succede sulle TV).
class NoPlaceToSave implements Exception {
  const NoPlaceToSave();
}

/// Salva [text] in un file che si sceglie con la finestra del sistema, di
/// partenza `<name>.<extension>`. Restituisce dove, o `null` se si annulla.
Future<String?> saveTextFile(String name, String extension, String text) async {
  final base = safeFileName(name, fallback: 'playlist');
  if (Platform.isAndroid) {
    // Il testo passa da un file provvisorio: una lista può essere enorme.
    final dir = await Directory.systemTemp.createTemp('esporta');
    try {
      final file = File('${dir.path}/file');
      await file.writeAsString(text, flush: true);
      return await const MethodChannel('palinsestra/window')
          .invokeMethod<String>('saveFile', {
            'path': file.path,
            'name': '$base.$extension',
          });
    } on PlatformException catch (e) {
      if (e.code == 'noapp') throw const NoPlaceToSave();
      rethrow;
    } finally {
      await dir.delete(recursive: true);
    }
  }
  if (Platform.isIOS) {
    final folders = await AppFolders.find();
    final file = createFreeFile(
      '${folders.data.root}/esportazioni',
      base,
      extension,
    );
    await file.writeAsString(text, flush: true);
    return file.path;
  }
  final to = await getSaveLocation(
    suggestedName: '$base.$extension',
    acceptedTypeGroups: [
      XTypeGroup(
        label: extension.toUpperCase(),
        extensions: [extension, if (extension == 'm3u') 'm3u8'],
      ),
    ],
  );
  if (to == null) return null;
  // Windows non aggiunge l'estensione a un nome scritto senza.
  final path = to.path.split(RegExp(r'[/\\]')).last.contains('.')
      ? to.path
      : '${to.path}.$extension';
  await File(path).writeAsString(text, flush: true);
  return path;
}
