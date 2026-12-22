// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../playback.dart';

/// Cartella delle immagini dell'utente: quella di sistema (su Linux anche
/// localizzata, es. `~/Immagini`, via `xdg-user-dir`), altrimenti la home.
Future<Directory> picturesDirectory() async {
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

/// Nome del file: canale e ora, senza caratteri vietati nei nomi di file.
String screenshotName(String channel, DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  final safe = channel
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '')
      .replaceAll(RegExp(r'\s+'), '-')
      .trim();
  final stamp =
      '${at.year}${two(at.month)}${two(at.day)}-'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
  return 'palinsestra-${safe.isEmpty ? 'video' : safe}-$stamp.png';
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
      final dir = await folder();
      await dir.create(recursive: true);
      final file = File(
        '${dir.path}${Platform.pathSeparator}'
        '${screenshotName(channel.name, DateTime.now())}',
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
