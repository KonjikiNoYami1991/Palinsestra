// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Scrive THIRD_PARTY_NOTICES.txt nella cartella del pacchetto compilato,
// accanto all'eseguibile (su macOS accanto a Palinsestra.app).
//
//   dart tool/notices.dart <linux|windows|macos|ios|android> <cartella>
//
// (dalla cartella app/, dopo `flutter build`; meglio `dart` e non `dart run`,
// che rifarebbe gli hook di build dei pacchetti).
//
// Contiene Palinsestra (GPL), i componenti nativi di quel sistema con i testi
// di assets/licenses/ e, se nella cartella c'è, l'elenco delle librerie
// Dart/Flutter che Flutter mette in flutter_assets/NOTICES.Z.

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

/// Nome del file scritto nella cartella del pacchetto.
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
  // Gli asset stanno nella radice dell'app, cioè la cartella sopra tool/.
  final root = File.fromUri(Platform.script).parent.parent.path;
  final text = buildNotices(
    platform: platform,
    readText: (f) => File('$root/${licenseAsset(f)}').readAsStringSync(),
    dartNotices: _dartNotices(bundle),
  );
  final out = File('${bundle.path}/$noticesFileName')..writeAsStringSync(text);
  stdout.writeln('✓ ${out.path} (${(text.length / 1024).round()} KB)');
}

/// L'elenco delle licenze Dart/Flutter del pacchetto (NOTICES.Z è gzip), se
/// c'è: null per esempio se la cartella non è una build di Flutter.
String? _dartNotices(Directory bundle) {
  for (final e in bundle.listSync(recursive: true, followLinks: false)) {
    if (e is File && e.uri.pathSegments.last == 'NOTICES.Z') {
      return utf8.decode(gzip.decode(e.readAsBytesSync()));
    }
  }
  return null;
}
