// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

import 'json_file.dart';

/// Favourites and reminders shared among devices, one state per user (`null` =
/// whoever uses the common token), each in its own file.
final class SharedStates {
  SharedStates(this._dir, this._log);

  final Directory _dir;
  final void Function(String message) _log;
  final _all = <String?, ({int rev, SyncState state})>{};

  File _file(String? owner) => owner != null
      ? File('${_dir.path}/$owner.json')
      : renamedFile('${_dir.path}/all.json', '${_dir.path}/tutti.json');

  ({int rev, SyncState state}) _of(String? owner) => _all.putIfAbsent(
    owner,
    () {
      final data = readJsonFile(_file(owner), _log);
      return data is Map<String, Object?> && data['rev'] is int
          ? (rev: data['rev']! as int, state: SyncState.fromJson(data['state']))
          : (rev: 0, state: const SyncState());
    },
  );

  Map<String, Object?> read(String? owner) {
    final s = _of(owner);
    return {'rev': s.rev, 'state': s.state.toJson()};
  }

  /// `false` if [rev] is no longer the latest: whoever writes must read again
  /// first.
  bool save(String? owner, int rev, SyncState state) {
    if (_of(owner).rev != rev) return false;
    final next = (rev: rev + 1, state: state);
    writeJsonFile(_file(owner), {
      'rev': next.rev,
      'state': state.toJson(),
    }, private: true);
    _all[owner] = next;
    return true;
  }

  void forget(String owner) {
    _all.remove(owner);
    final file = _file(owner);
    if (file.existsSync()) file.deleteSync();
  }
}
