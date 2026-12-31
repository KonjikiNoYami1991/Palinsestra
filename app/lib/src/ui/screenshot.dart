// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../playback.dart';

/// The user's pictures folder: the system's (localised on Linux too, e.g.
/// `~/Immagini`, through `xdg-user-dir`), otherwise the home.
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
      // xdg-user-dir missing: try ~/Pictures.
    }
  }
  final pictures = Directory('$home${Platform.pathSeparator}Pictures');
  return await pictures.exists() ? pictures : Directory(home);
}

/// File name, without extension: channel and time.
String screenshotName(String channel, DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  final safe = safeFileName(channel, fallback: 'video').replaceAll(' ', '-');
  final stamp =
      '${at.year}${two(at.month)}${two(at.day)}-'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
  return 'palinsestra-$safe-$stamp';
}

/// Saves the current frame and says so at the bottom (with the path).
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
      text = tr('No frame to save', 'Nessun fotogramma da salvare');
    } else {
      final file = createFreeFile(
        (await folder()).path,
        screenshotName(channel.name, DateTime.now()),
        'png',
      );
      await file.writeAsBytes(bytes, flush: true);
      text = tr(
        'Picture saved in ${file.path}',
        'Immagine salvata in ${file.path}',
      );
    }
  } on Object {
    text = tr(
      'Picture not saved: is the folder writable?',
      'Immagine non salvata: cartella non scrivibile?',
    );
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
