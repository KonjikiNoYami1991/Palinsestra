// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';

import '../folders.dart';
import '../playback.dart';

/// Cartella delle immagini dell'utente: quella di sistema (su Linux anche
/// localizzata, es. `~/Immagini`, via `xdg-user-dir`), altrimenti la home.
Future<Directory> picturesDirectory() async {
  if (AppFolders.mobile) {
    return Directory((await AppFolders.find()).pictures!);
  }
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'] ?? Directory.current.path;
  if (Platform.isLinux) {
    try {
      final r = await Process.run('xdg-user-dir', ['PICTURES']);
      final path = (r.stdout as String).trim();
      if (r.exitCode == 0 && path.isNotEmpty && path != home) {
        return Directory(path);
      }
    } on Object {
      // xdg-user-dir assente: si prova ~/Pictures.
    }
  }
  final pictures = Directory('$home${Platform.pathSeparator}Pictures');
  return await pictures.exists() ? pictures : Directory(home);
}

/// Nome del file, senza estensione: canale e ora.
String screenshotName(String channel, DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  final safe = safeFileName(channel, fallback: 'video').replaceAll(' ', '-');
  final stamp =
      '${at.year}${two(at.month)}${two(at.day)}-'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
  return 'palinsestra-$safe-$stamp';
}

/// Salva il fotogramma attuale e lo dice in basso (con il percorso).
Future<void> takeScreenshot(
  BuildContext context,
  PlaybackController playback, {
  Future<Directory> Function() folder = picturesDirectory,
}) async {
  final channel = playback.channel;
  if (channel == null) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  String text;
  try {
    final bytes = await playback.engine.screenshot();
    if (bytes == null || bytes.isEmpty) {
      text = 'Nessun fotogramma da salvare';
    } else {
      final file = createFreeFile(
        (await folder()).path,
        screenshotName(channel.name, DateTime.now()),
        'png',
      );
      await file.writeAsBytes(bytes, flush: true);
      text = 'Immagine salvata in ${file.path}';
    }
  } on Object {
    text = 'Immagine non salvata: cartella non scrivibile?';
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
