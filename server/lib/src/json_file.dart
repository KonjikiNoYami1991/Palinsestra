// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'access.dart';

import 'package:storage_core/language.dart';

/// JSON content of [file], or `null` if it is missing.
///
/// A damaged file must not prevent the start: it is set aside as `….rotto` and
/// everything starts afresh, saying so with [log].
Object? readJsonFile(File file, void Function(String message) log) {
  if (!file.existsSync()) return null;
  try {
    return jsonDecode(file.readAsStringSync());
  } on FormatException {
    file.renameSync('${file.path}.rotto');
    log(
      tr(
        'Unreadable file set aside: ${file.path}.rotto',
        'File illeggibile messo da parte: ${file.path}.rotto',
      ),
    );
    return null;
  }
}

/// Safe write: temporary file and then rename, so an interruption never leaves
/// a half-written file. With [private] only whoever starts the server can read
/// it.
void writeJsonFile(File file, Object? data, {bool private = false}) {
  file.parent.createSync(recursive: true);
  final tmp = File('${file.path}.tmp')..writeAsStringSync('');
  if (private) restrictToOwner(tmp.path);
  tmp
    ..writeAsStringSync(jsonEncode(data), flush: true)
    ..renameSync(file.path);
}
