// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';

/// "Browse…" button next to a field that wants a file path.
class BrowseButton extends StatelessWidget {
  const BrowseButton({
    super.key,
    required this.label,
    required this.extensions,
    required this.onPicked,
  });

  /// File type, for the system's window.
  final String label;
  final List<String> extensions;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Choose a file', 'Scegli un file'),
    icon: const Icon(Icons.folder_open),
    onPressed: () async {
      final String? path;
      try {
        path = await pickFile(label, extensions);
      } on Object catch (e) {
        if (!context.mounted) return;
        // Usually from a dialog, which would cover a message at the bottom.
        return showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(pickProblem(e)),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      if (path != null) onPicked(path);
    },
  );
}

/// Why no file arrived, from the error of [openFile] or of [pickFile].
String pickProblem(Object error) => switch (error) {
  // Many TVs, and Fire TVs, have no app to choose files.
  PlatformException(code: 'ActivityNotFoundException') => tr(
    'There is no app here to choose files. Do it from your phone or computer, '
        'with Settings › Other devices.',
    'Qui non c\'è un\'app per scegliere i file. Fallo dal telefono o dal '
        'computer, con Impostazioni › Altri dispositivi.',
  ),
  _ => tr('Unreadable file', 'File illeggibile'),
};

/// Path of the chosen file, `null` if cancelled. On phones and TVs the chosen
/// file is a temporary copy: one is kept in the app's data.
Future<String?> pickFile(String label, List<String> extensions) async {
  final file = await openFile(
    acceptedTypeGroups: [
      // Phones filter by type and not by extension: everything is shown there.
      if (!AppFolders.mobile) XTypeGroup(label: label, extensions: extensions),
      if (!AppFolders.mobile)
        XTypeGroup(label: tr('All files', 'Tutti i file')),
    ],
  );
  if (file == null || !AppFolders.mobile) return file?.path;
  final folders = await AppFolders.find();
  return keepPicked(File(file.path), file.name, folders.data);
}

/// Copies [picked] to the app's data. The system's copy would stay in the cache
/// for good, and it may hold the keys of a VPN: it goes away.
@visibleForTesting
Future<String> keepPicked(File picked, String pickedName, DataDir data) async {
  final dir = Directory('${data.root}/file')..createSync(recursive: true);
  final name = pickedName.isEmpty ? 'playlist' : pickedName;
  final dot = name.lastIndexOf('.');
  final target = createFreeFile(
    dir.path,
    safeFileName(dot > 0 ? name.substring(0, dot) : name, fallback: 'file'),
    dot > 0 ? name.substring(dot + 1) : 'm3u',
  );
  try {
    await picked.copy(target.path);
  } finally {
    final own = picked.parent;
    try {
      // On Android it has a folder of its own: <cache>/<id>/<name>.
      own.parent.path == data.cache
          ? own.deleteSync(recursive: true)
          : picked.deleteSync();
    } on FileSystemException {
      // The system empties the cache when it needs room.
    }
  }
  return target.path;
}

/// This device has no app that lets you choose where to save (it happens on
/// TVs).
class NoPlaceToSave implements Exception {
  const NoPlaceToSave();
}

/// The chosen file is the one a playlist of this app is read from: it is never
/// changed.
class OwnPlaylistFile implements Exception {
  const OwnPlaylistFile();

  @override
  String toString() => tr(
    'Palinsestra reads a playlist from that file and never changes it: '
        'choose another name',
    'Palinsestra legge una playlist da quel file e non lo cambia mai: '
        'scegli un altro nome',
  );
}

/// The question of [saveTextFile] before replacing a file.
Future<bool> Function(String name) askReplace(BuildContext context) =>
    (name) async =>
        context.mounted &&
        (await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(tr('Replace “$name”?', 'Sostituire «$name»?')),
                content: Text(
                  tr(
                    'There is already a file with this name.',
                    'C\'è già un file con questo nome.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(tr('Cancel', 'Annulla')),
                  ),
                  FilledButton(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(tr('Replace', 'Sostituisci')),
                  ),
                ],
              ),
            ) ??
            false);

/// Saves [text] to a file chosen in the system's window, initially
/// `<name>.<extension>`. Returns where, or `null` if cancelled.
///
/// [replace] is asked before replacing a file the system said nothing about;
/// [own] are the files of the playlists: writing one throws [OwnPlaylistFile].
Future<String?> saveTextFile(
  String name,
  String extension,
  String text, {
  required Future<bool> Function(String name) replace,
  Iterable<String> own = const [],
}) async {
  // A playlist added from a file is often called "list.m3u" already.
  final base = safeFileName(
    name.replaceFirst(RegExp(r'\.(m3u8?|json|csv)$', caseSensitive: false), ''),
    fallback: 'playlist',
  );
  if (Platform.isAndroid) {
    // The text goes through a temporary file: a list can be huge.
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
  // Windows does not add the extension to a name typed without one.
  final whole = to.path.split(RegExp(r'[/\\]')).last.contains('.');
  final path = whole ? to.path : '${to.path}.$extension';
  final file = File(path), exists = file.existsSync();
  if (own.any(
    (f) =>
        f == path ||
        exists &&
            File(f).existsSync() &&
            FileSystemEntity.identicalSync(f, path),
  )) {
    throw const OwnPlaylistFile();
  }
  final title = path.split(RegExp(r'[/\\]')).last;
  // GTK's window replaces without asking, and nobody knew of the extension.
  if (exists && (Platform.isLinux || !whole) && !await replace(title)) {
    return null;
  }
  // A full disk must not cost the old file.
  final part = createFreeFile(file.parent.path, title, 'tmp');
  try {
    await part.writeAsString(text, flush: true);
    await part.rename(path);
  } on Object {
    if (part.existsSync()) part.deleteSync();
    rethrow;
  }
  return path;
}
