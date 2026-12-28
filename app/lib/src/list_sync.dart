// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

import 'device_manager.dart';
import 'list_records.dart';

/// Che cosa fare di una playlist tolta da una parte sola.
enum MissingChoice { removeToo, restore, leave }

class _Link {
  _Link(this.memory);

  SyncMemory memory;
  String? stamp;
  Object? version;
  DateTime? last;
  String? error;
  int failures = 0;
  DateTime? retryAt;
  List<SyncMissing> missing = const [];
}

/// Tiene uguali le playlist di quest'app e dei dispositivi per cui l'utente lo
/// ha chiesto, nei due sensi. Le regole sono in [planSync]; niente si cancella
/// mai da solo.
class ListSync extends ChangeNotifier {
  ListSync({
    required this.manager,
    required this.records,
    this.file,
    this.every = const Duration(seconds: 15),
  }) {
    records.library.addListener(_changed);
    manager.addListener(_pruned);
  }

  static Future<ListSync> load(
    File file, {
    required DeviceManager manager,
    required ListRecords records,
  }) async {
    final sync = ListSync(manager: manager, records: records, file: file);
    try {
      if (jsonDecode(await file.readAsString()) case {
        'salt': final String salt,
        'devices': final Map<String, Object?> all,
      }) {
        sync._salt = salt;
        for (final MapEntry(:key, :value) in all.entries) {
          if (manager.devices.any((d) => d.id == key)) {
            sync._links[key] = _Link(SyncMemory.fromJson(value));
          }
        }
      }
    } on FileSystemException {
      // La prima volta non c'è.
    } on FormatException {
      // Rovinato: si riparte come la prima volta, che non cancella niente.
    }
    sync._schedule();
    return sync;
  }

  final DeviceManager manager;
  final ListRecords records;
  final File? file;
  final Duration every;

  final _links = <String, _Link>{};
  String _salt = _hex(16);
  Timer? _timer, _soon;
  Future<void> _work = Future.value();
  String? _busy;
  Object? _seen;
  bool _disposed = false;

  static final _random = Random.secure();
  static String _hex(int bytes) => [
    for (var i = 0; i < bytes; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  bool isOn(ManagedDevice d) => _links.containsKey(d.id);

  /// Sta confrontando le playlist proprio adesso.
  bool isBusy(ManagedDevice d) => _busy == d.id;
  DateTime? lastOf(ManagedDevice d) => _links[d.id]?.last;
  String? errorOf(ManagedDevice d) => _links[d.id]?.error;

  /// Playlist tolte da una parte, su cui l'utente deve decidere.
  List<SyncMissing> missingOf(ManagedDevice d) =>
      _links[d.id]?.missing ?? const [];

  Future<void> setOn(ManagedDevice d, bool on) async {
    if (on == isOn(d)) return;
    if (on) {
      _links[d.id] = _Link(SyncMemory());
    } else {
      _links.remove(d.id);
    }
    _notify();
    _schedule();
    await _save();
    if (on) await syncNow();
  }

  Future<void> answer(
    ManagedDevice d,
    SyncMissing missing,
    MissingChoice choice,
  ) => _queue(() async {
    final link = _links[d.id];
    if (link == null) return;
    final pair = missing.pair;
    try {
      switch (choice) {
        case MissingChoice.removeToo when missing.goneHere:
          await manager.call(d, 'api/remove', {'id': pair.there});
        case MissingChoice.removeToo:
          await records.library.removeSource(pair.here);
        case MissingChoice.leave:
          link.memory.apart.add(missing.goneHere ? pair.there : pair.here);
        case MissingChoice.restore:
          break;
      }
    } on DeviceException catch (e) {
      link.error = e.message;
      _notify();
      return;
    }
    link.memory.pairs.removeWhere((p) => p.here == pair.here);
    link
      ..missing = [...link.missing.where((m) => m != missing)]
      ..stamp = null;
    await _round(d, link);
  });

  /// Confronta subito con tutti i dispositivi.
  Future<void> syncNow() {
    for (final l in _links.values) {
      l.retryAt = null;
    }
    return _all(seek: true);
  }

  Future<void> _all({bool seek = false}) => _queue(() async {
    for (final d in manager.devices) {
      final link = _links[d.id];
      if (link == null || _disposed) continue;
      if (link.retryAt?.isAfter(DateTime.now()) ?? false) continue;
      await _round(d, link, seek: seek);
    }
  });

  Future<void> _queue(Future<void> Function() job) =>
      _work = _work.then((_) => _disposed ? null : job());

  String _seal(String s) =>
      '${Hmac(sha256, utf8.encode(_salt)).convert(utf8.encode(s))}';

  Future<({String? stamp, List<ListRecord>? lists})> _pull(
    ManagedDevice d, {
    String? known,
    bool seek = false,
  }) async {
    final answer = await manager.call(d, 'api/pull', {'known': ?known}, seek);
    return switch (answer) {
      {'same': true} => (stamp: known, lists: null),
      {'stamp': final String stamp, 'lists': final List<Object?> lists} => (
        stamp: stamp,
        lists: [
          for (final l in lists)
            if (l is Map<String, Object?> && l['id'] is String) l,
        ],
      ),
      _ => throw const DeviceException(
        'Aggiorna Palinsestra su quel dispositivo per tenere uguali le playlist',
      ),
    };
  }

  Future<void> _round(ManagedDevice d, _Link link, {bool seek = false}) async {
    final library = records.library;
    // Playlist non ancora lette: sembrerebbero sparite.
    if (library.library == null || library.loading) return;
    final before = records.version;
    final quiet = link.version == before;
    if (!quiet) {
      _busy = d.id;
      _notify();
    }
    try {
      final (:stamp, lists: found) = await _pull(
        d,
        known: quiet ? link.stamp : null,
        seek: seek,
      );
      if (found != null) {
        var here = await records.read(), there = found, now = stamp;
        final plan = planSync(link.memory, here, there, _seal);
        if (!plan.isEmpty) {
          await _carryOut(d, link, plan);
          here = await records.read();
          final after = await _pull(d);
          there = after.lists!;
          now = after.stamp;
        }
        link
          ..memory.settle(here, there, _seal)
          ..missing = plan.missing
          ..stamp = now
          ..version = records.version;
        await _save();
      }
      link
        ..last = DateTime.now()
        ..error = null
        ..failures = 0
        ..retryAt = null;
    } on DeviceException catch (e) {
      // TV spenta o app chiusa: si riprova, sempre meno spesso.
      link
        ..error = e.message
        ..retryAt = DateTime.now().add(
          Duration(seconds: min(300, 15 << min(link.failures++, 5))),
        );
      await _save();
    } on Object catch (e) {
      debugPrint('Sincronia delle playlist: ${e.runtimeType}');
      link
        ..error = 'Playlist non sincronizzate: riprovo tra poco'
        ..retryAt = DateTime.now().add(const Duration(minutes: 1));
    } finally {
      _busy = null;
      _notify();
    }
  }

  /// Se qualcosa non riesce si fa il resto e poi si segnala: al prossimo
  /// confronto ciò che manca risulterà ancora diverso.
  Future<void> _carryOut(ManagedDevice d, _Link link, SyncPlan plan) async {
    DeviceException? failed;
    Future<void> attempt(Future<void> Function() step) async {
      try {
        await step();
      } on DeviceException catch (e) {
        if (e.unreachable) rethrow;
        failed ??= e;
      }
    }

    for (final r in plan.createThere) {
      await attempt(() async {
        final id = _hex(8);
        await manager.call(d, 'api/put', {
          'list': {...r, 'id': id},
        });
        link.memory.pairs.add(SyncPair('${r['id']}', id));
      });
    }
    for (final MapEntry(:key, :value) in plan.putThere.entries) {
      await attempt(
        () => manager.call(d, 'api/put', {
          'list': {...value, 'id': key},
        }),
      );
    }
    for (final r in plan.createHere) {
      link.memory.pairs.add(SyncPair(await records.create(r), '${r['id']}'));
    }
    for (final MapEntry(:key, :value) in plan.putHere.entries) {
      await records.patch(key, value);
    }
    if (plan.orderThere case final ids?) {
      await attempt(() => manager.call(d, 'api/order', {'ids': ids}));
    }
    if (plan.orderHere case final ids?) await records.order(ids);
    if (failed case final e?) throw e;
  }

  void _schedule() {
    _timer?.cancel();
    _timer = _links.isEmpty || _disposed
        ? null
        : Timer.periodic(every, (_) {
            if (_busy == null) unawaited(_all());
          });
  }

  /// Una modifica fatta qui parte dopo un attimo, senza aspettare il giro.
  void _changed() {
    if (_links.isEmpty || _disposed) return;
    final now = records.version;
    if (now == _seen) return;
    _seen = now;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), () => unawaited(_all()));
  }

  /// Dispositivi scollegati: si dimentica anche la loro sincronia.
  void _pruned() {
    final gone = {..._links.keys}..removeAll(manager.devices.map((d) => d.id));
    if (gone.isEmpty) return;
    gone.forEach(_links.remove);
    _schedule();
    unawaited(_save());
  }

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'salt': _salt,
          'devices': {
            for (final MapEntry(:key, :value) in _links.entries)
              key: value.memory.toJson(),
          },
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException catch (e) {
      debugPrint('Sincronia delle playlist non salvata: $e');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _soon?.cancel();
    records.library.removeListener(_changed);
    manager.removeListener(_pruned);
    super.dispose();
  }
}
