// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';

import 'backend.dart';
import 'remote_view.dart';

/// La cronologia delle versioni di chi mostra delle playlist ([view]): segna
/// i cambi dell'ordine, che non stanno tutti nell'archivio, e risponde alle
/// richieste della pagina `tv/remote/`, uguali a quelle dell'app per le TV LG
/// (`tv/webos/service/history.js`).
///
/// Di che cosa si parla lo dicono `id` (la playlist) e `of`: `content` è il
/// suo contenuto nell'editor. Senza `id` è l'ordine di tutto.
class ListHistory {
  ListHistory(
    this.view, {
    required this.save,
    String Function()? user,
    this.log,
  }) : _user = user ?? (() => '');

  final RemoteView view;

  /// Scrive su disco ciò che [view] ricorda.
  final Future<void> Function() save;

  /// Di chi è l'ordine: nell'app ogni utente ha il suo.
  final String Function() _user;
  final void Function(String message)? log;

  Backend get _backend => view.library.backend;

  Timer? _timer;
  bool _started = false, _restoring = false, _closed = false;

  /// Da chiamare quando la libreria cambia: se è cambiato l'ordine si segna,
  /// dopo un attimo per prendere insieme le modifiche di fila.
  void changed() {
    if (_closed || _restoring || view.library.library == null) return;
    _timer?.cancel();
    // La prima volta subito: è com'era prima di ogni modifica.
    _timer = Timer(
      _started ? const Duration(seconds: 2) : Duration.zero,
      () => unawaited(flush()),
    );
    _started = true;
  }

  Map<String, Object?> _look() => {
    'groups': view.library.groupOrder,
    'numbers': view.library.numbers,
    'sorts': view.toJson(),
  };

  /// Segna adesso l'ordine, se è cambiato.
  Future<void> flush() async {
    _timer?.cancel();
    if (_closed || _restoring || view.library.library == null) return;
    try {
      await _backend.recordOrder(_user(), _look());
    } on Object catch (e) {
      log?.call('Cronologia dell\'ordine non salvata: ${e.runtimeType}');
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

  /// Rimette la versione [version]. Restituisce che cosa dire a chi l'ha
  /// chiesto, se non è andata come si aspetta.
  Future<String?> restore(HistoryScope scope, String? id, int version) async {
    const gone = RemoteRefused('Questa versione non c\'è più');
    switch (scope) {
      case HistoryScope.editor:
        if (await _backend.restoreEditor(id!, version) == null) throw gone;
        return null;
      case HistoryScope.playlist:
        final done = await _backend.restorePlaylist(id!, version);
        if (done == null) throw gone;
        return done.keptLink
            ? 'Il link è rimasto quello di adesso: quello di allora portava a '
                  'un altro server, che avrebbe ricevuto la password di questo.'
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

  // --------------------------------------------------- richieste da fuori

  (HistoryScope, String?) _target(Map<String, Object?> data) {
    final id = data['id'];
    if (id is! String) return (HistoryScope.order, null);
    if (!view.library.sources.any((s) => s.id == id)) {
      throw const RemoteRefused('Questa playlist non c\'è più');
    }
    return (
      data['of'] == 'content' ? HistoryScope.editor : HistoryScope.playlist,
      id,
    );
  }

  static int _version(Map<String, Object?> data) => switch (data['version']) {
    final int v => v,
    _ => throw const RemoteRefused('Questa versione non c\'è più'),
  };

  /// `/api/history`: le versioni, dalla più recente.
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
      // C'è anche la cronologia del contenuto.
      'content':
          id != null &&
          view.library.sources.any(
            (s) => s.id == id && s.kind == SourceKind.derived,
          ),
    };
  }

  /// `/api/compare`: che cosa è cambiato da `version` ad adesso.
  Future<Map<String, Object?>> compared(Map<String, Object?> data) async {
    final (scope, id) = _target(data);
    final d = await compare(scope, id, _version(data));
    if (d == null) throw const RemoteRefused('Questa versione non c\'è più');
    return {
      'total': d.total,
      'items': [
        for (final c in d.changes.take(200))
          {'kind': c.kind.name, 'title': c.title, 'detail': c.detail},
      ],
    };
  }

  /// `/api/restore`: rimette `version`.
  Future<void> restored(Map<String, Object?> data) async {
    final (scope, id) = _target(data);
    if (await restore(scope, id, _version(data)) case final note?) {
      // La pagina mostra solo gli errori: il resto è comunque a posto.
      throw RemoteRefused('Fatto, ma non tutto. $note');
    }
  }

  /// `/api/keep`: dà un nome a `version`, che così resta per sempre.
  Future<void> keep(Map<String, Object?> data) async {
    _target(data);
    final name = data['name'];
    await _backend.nameVersion(_version(data), name is String ? name : '');
  }
}
