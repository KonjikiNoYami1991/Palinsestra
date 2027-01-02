// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:storage_core/language.dart';

/// Reads with [parse] one of the small JSON files of the data folder (`data` is
/// `null` if there is none, or if it is no good).
///
/// A damaged file, or one [parse] does not understand, is set aside as
/// `….rotto` (the last one only). One that exists but cannot be read now (on
/// Windows another program may hold it) is tried again for a moment and then
/// left alone: `file`, where to save, is then `null`, because the next save
/// would write over content that is still good. `lost` is true in both cases.
///
/// [name] is what the file holds, [redo] what the user can do to have it again;
/// [log] gets what happened, in words for the user.
Future<({T? data, File? file, bool lost})> readDataFile<T extends Object>(
  File file,
  T Function(Object? json) parse, {
  required String name,
  required String redo,
  required void Function(String message) log,
}) async {
  for (var tries = 1; ; tries++) {
    try {
      if (!await file.exists()) return (data: null, file: file, lost: false);
      final json = jsonDecode(utf8.decode(await file.readAsBytes()));
      return (data: parse(json), file: file, lost: false);
    } on FileSystemException {
      if (tries <= 3) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        continue;
      }
    } on Object {
      try {
        await file.rename('${file.path}.rotto');
        log(
          tr(
            '$name: the file was damaged and starts again empty. $redo (the '
                'damaged file is ${file.path}.rotto)',
            '$name: il file era rovinato e riparte vuoto. $redo (il file '
                'rovinato è ${file.path}.rotto)',
          ),
        );
        return (data: null, file: file, lost: true);
      } on FileSystemException {
        // It stays where it is, and nothing is written over it.
      }
    }
    log(
      tr(
        '$name: the file cannot be read now, perhaps because another program is '
            'using it. Close Palinsestra and open it again: until then the '
            'changes are not kept',
        '$name: il file adesso non si legge, forse perché lo sta usando un '
            'altro programma. Chiudi Palinsestra e riaprilo: fino ad allora le '
            'modifiche non si conservano',
      ),
    );
    return (data: null, file: null, lost: true);
  }
}
