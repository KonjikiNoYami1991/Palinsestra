// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Writes THIRD_PARTY_NOTICES.txt in the folder of the compiled package, next to
// the executable (on macOS next to Palinsestra.app).
//
//   dart tool/notices.dart <linux|windows|macos|ios|android> <folder>
//
// (from the app/ folder, after `flutter build`; better `dart` than `dart run`,
// which would run the packages' build hooks again).
//
// It contains Palinsestra (GPL), that system's native components with the texts
// of assets/licenses/ and, if the folder has it, the list of Dart/Flutter
// libraries that Flutter puts in flutter_assets/NOTICES.Z.

import 'dart:convert';
import 'dart:io';

import 'package:palinsestra/src/license_data.dart';

const _platforms = {
  'linux': 'Linux',
  'windows': 'Windows',
  'macos': 'macOS',
  'ios': 'iOS',
  'android': 'Android',
};

/// Name of the file written in the package folder.
const noticesFileName = 'THIRD_PARTY_NOTICES.txt';

void main(List<String> args) {
  final platform = args.isEmpty ? null : _platforms[args[0]];
  if (platform == null || args.length != 2) {
    stderr.writeln(
      'uso: dart tool/notices.dart <${_platforms.keys.join('|')}> '
      '<cartella del pacchetto>',
    );
    exit(64);
  }
  final bundle = Directory(args[1]);
  if (!bundle.existsSync()) {
    stderr.writeln('cartella inesistente: ${bundle.path}');
    exit(66);
  }
  // The assets are in the root of the app, that is the folder above tool/.
  final root = File.fromUri(Platform.script).parent.parent.path;
  final text = buildNotices(
    platform: platform,
    readText: (f) => File('$root/${licenseAsset(f)}').readAsStringSync(),
    dartNotices: _dartNotices(bundle),
  );
  final out = File('${bundle.path}/$noticesFileName')..writeAsStringSync(text);
  stdout.writeln('✓ ${out.path} (${(text.length / 1024).round()} KB)');
}

/// The package's list of Dart/Flutter licenses (NOTICES.Z is gzip), if there is
/// one: null for example if the folder is not a Flutter build.
String? _dartNotices(Directory bundle) {
  for (final e in bundle.listSync(recursive: true, followLinks: false)) {
    if (e is File && e.uri.pathSegments.last == 'NOTICES.Z') {
      return utf8.decode(gzip.decode(e.readAsBytesSync()));
    }
  }
  return null;
}
