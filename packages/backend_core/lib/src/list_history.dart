// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'backend.dart';
import 'remote_view.dart';

/// The version history for whoever shows playlists ([view]): it records changes
/// of order, which are not all in the database, and answers the requests of the
/// `tv/remote/` page, the same as those of the app for LG TVs
/// (`tv/webos/service/history.js`).
///
/// What it is about is said by `id` (the playlist) and `of`: `content` is its
/// content in the editor. Without `id` it is the order of everything.
class ListHistory {
  ListHistory(
    this.view, {
    required this.save,
    String Function()? user,
    this.log,
  }) : _user = user ?? (() => '');

  final RemoteView view;

  /// Writes to disk what [view] remembers.
  final Future<void> Function() save;

  /// Whose order it is: in the app every user has their own.
  final String Function() _user;
  final void Function(String message)? log;

  Backend get _backend => view.library.backend;

  Timer? _timer;
  bool _started = false, _restoring = false, _closed = false;

  /// To be called when the library changes: if the order has changed it is
  /// recorded, after a moment so as to gather consecutive edits.
  void changed() {
    if (_closed || _restoring || view.library.library == null) return;
    _timer?.cancel();
    // The first time at once: it is how things were before any edit.
    // Another change right behind must not put it off.
    _timer = Timer(_started ? const Duration(seconds: 2) : Duration.zero, () {
      _started = true;
      unawaited(flush());
    });
  }

  Map<String, Object?> _look() => {
    'groups': view.library.groupOrder,
    'numbers': view.library.numbers,
    'sorts': view.toJson(),
  };

  /// Records the order now, if it has changed.
  Future<void> flush() async {
    _timer?.cancel();
    if (_closed || _restoring || view.library.library == null) return;
    try {
      await _backend.recordOrder(_user(), _look());
    } on Object catch (e) {
      log?.call(
        tr(
          'History of the order not saved: ${e.runtimeType}',
          'Cronologia dell\'ordine non salvata: ${e.runtimeType}',
        ),
      );
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
  }

  Future<List<HistoryVersion>> versions(HistoryScope scope, String? id) async {
    if (scope == HistoryScope.order) await flush();
    return _backend.versions(scope, id ?? _user());
  }

  Future<VersionDiff?> compare(
    HistoryScope scope,
    String? id,
    int from, [
    int? to,
  ]) => _backend.compareVersions(scope, id ?? _user(), from, to);

  /// Restores version [version]. Returns what to tell whoever asked, if it did
  /// not go as they expect.
  Future<String?> restore(HistoryScope scope, String? id, int version) async {
    final gone = RemoteRefused(
      tr('This version is no longer there', 'Questa versione non c\'è più'),
    );
    switch (scope) {
      case HistoryScope.editor:
        if (await _backend.restoreEditor(id!, version) == null) throw gone;
        return null;
      case HistoryScope.playlist:
        final done = await _backend.restorePlaylist(id!, version);
        if (done == null) throw gone;
        return done.keptLink
            ? tr(
                'The link stayed the current one: the old one led to another server, '
                    'which would have received the password of this one.',
                'Il link è rimasto quello di adesso: quello di allora portava a '
                    'un altro server, che avrebbe ricevuto la password di questo.',
              )
            : null;
      case HistoryScope.order:
        await flush();
        _restoring = true;
        try {
          final user = _user();
          final done = await _backend.restoreOrder(user, version);
          if (done == null) throw gone;
          final library = view.library;
          library
            ..setGroupOrder({
              for (final MapEntry(:key, :value) in _map(done.view['groups']))
                if (value is List) key: value.whereType<String>().toList(),
            })
            ..setNumbers({
              for (final MapEntry(:key, :value) in _map(done.view['numbers']))
                if (value is int) key: value,
            });
          view.lists.clear();
          view.read(done.view['sorts']);
          await save();
          await _backend.recordOrder(
            user,
            _look(),
            label: done.label,
            alone: true,
          );
        } finally {
          _restoring = false;
        }
        return null;
    }
  }

  static Iterable<MapEntry<String, Object?>> _map(Object? v) =>
      v is Map ? v.cast<String, Object?>().entries : const [];

  // ------------------------------------------------ requests from outside

  (HistoryScope, String?) _target(Map<String, Object?> data) {
    final id = data['id'];
    if (id is! String) return (HistoryScope.order, null);
    if (!view.library.sources.any((s) => s.id == id)) {
      throw RemoteRefused(
        tr('This playlist is no longer there', 'Questa playlist non c\'è più'),
      );
    }
    return (
      data['of'] == 'content' ? HistoryScope.editor : HistoryScope.playlist,
      id,
    );
  }

  static int _version(Map<String, Object?> data) => switch (data['version']) {
    final int v => v,
    _ => throw RemoteRefused(
      tr('This version is no longer there', 'Questa versione non c\'è più'),
    ),
  };

  /// `/api/history`: the versions, most recent first.
  Future<Map<String, Object?>> list(Map<String, Object?> data) async {
    final (scope, id) = _target(data);
    return {
      'items': [
        for (final v in await versions(scope, id))
          {
            'id': v.id,
            'at': v.until.millisecondsSinceEpoch,
            'title': v.title,
            'labels': v.labels,
            'edits': v.edits,
            'author': v.author,
            'name': v.name,
            'auto': v.auto,
            'current': v.current,
            'count': v.entries,
          },
      ],
      // There is also the history of the content.
      'content':
          id != null &&
          view.library.sources.any(
            (s) => s.id == id && s.kind == SourceKind.derived,
          ),
    };
  }

  /// `/api/compare`: what changed from `version` to now.
  Future<Map<String, Object?>> compared(Map<String, Object?> data) async {
    final (scope, id) = _target(data);
    final d = await compare(scope, id, _version(data));
    if (d == null) {
      throw RemoteRefused(
        tr('This version is no longer there', 'Questa versione non c\'è più'),
      );
    }
    return {
      'total': d.total,
      'items': [
        for (final c in d.changes.take(200))
          {'kind': c.kind.name, 'title': c.title, 'detail': c.detail},
      ],
    };
  }

  /// `/api/restore`: restores `version`.
  Future<void> restored(Map<String, Object?> data) async {
    final (scope, id) = _target(data);
    if (await restore(scope, id, _version(data)) case final note?) {
      // The page only shows errors: the rest is fine anyway.
      throw RemoteRefused(
        tr('Done, but not everything. $note', 'Fatto, ma non tutto. $note'),
      );
    }
  }

  /// `/api/keep`: gives `version` a name, so it stays forever.
  Future<void> keep(Map<String, Object?> data) async {
    _target(data);
    final name = data['name'];
    await _backend.nameVersion(_version(data), name is String ? name : '');
  }
}
