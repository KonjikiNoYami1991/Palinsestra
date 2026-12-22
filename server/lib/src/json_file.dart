// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'access.dart';

/// Contenuto JSON di [file], o `null` se manca.
///
/// Un file rovinato non deve impedire l'avvio: si mette da parte come
/// `….rotto` e si riparte da capo, dicendolo con [log].
Object? readJsonFile(File file, void Function(String message) log) {
  if (!file.existsSync()) return null;
  try {
    return jsonDecode(file.readAsStringSync());
  } on FormatException {
    file.renameSync('${file.path}.rotto');
    log('File illeggibile messo da parte: ${file.path}.rotto');
    return null;
  }
}

/// Scrittura sicura: file temporaneo e poi rinomina, così un'interruzione non
/// lascia mai un file a metà. Con [private] lo legge solo chi avvia il server.
void writeJsonFile(File file, Object? data, {bool private = false}) {
  file.parent.createSync(recursive: true);
  final tmp = File('${file.path}.tmp')..writeAsStringSync('');
  if (private) restrictToOwner(tmp.path);
  tmp
    ..writeAsStringSync(jsonEncode(data), flush: true)
    ..renameSync(file.path);
}
