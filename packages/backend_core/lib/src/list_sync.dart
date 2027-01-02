// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'backend.dart';
import 'device_service.dart';
import 'list_records.dart';

/// What to do with a playlist removed on one side only.
enum MissingChoice { removeToo, restore, leave }

class _Link {
  _Link(this.memory, {this.listsOnly = false});

  final SyncMemory memory;
  bool listsOnly;
  String? stamp;
  Object? version;
  DateTime? last;
  String? error;
  bool away = false;
  int failures = 0;
  DateTime? sought;
  DateTime? retryAt;
  List<SyncMissing> missing = const [];

  static const _shared = {'id', 'link', 'name', 'guide'};

  List<ListRecord> pick(List<ListRecord> all) => !listsOnly
      ? all
      : [
          for (final r in all)
            {
              for (final MapEntry(:key, :value) in r.entries)
                if (_shared.contains(key)) key: value,
            },
        ];
}

/// Keeps equal the playlists of this app and of the devices the user asked for,
/// in both directions. The rules are in [planSync]; nothing is ever deleted by
/// itself. Whoever wants to know when something changes overrides
/// [notifyListeners].
class ListSyncService {
  ListSyncService({
    required this.manager,
    required this.records,
    this.file,
    this.every = const Duration(seconds: 15),
    this.maxWait = const Duration(minutes: 5),
    this.seekEvery,
    this.log,
  });

  /// Resumes from where it was.
  Future<void> read() async {
    final f = file;
    if (f == null) return;
    try {
      if (jsonDecode(await f.readAsString()) case {
        'salt': final String salt,
        'devices': final Map<String, Object?> all,
      }) {
        _salt = salt;
        for (final MapEntry(:key, :value) in all.entries) {
          if (manager.devices.any((d) => d.id == key)) {
            _links[key] = _Link(
              SyncMemory.fromJson(value),
              listsOnly: value is Map && value['listsOnly'] == true,
            );
          }
        }
      }
    } on FileSystemException {
      // It does not exist the first time.
    } on FormatException {
      // Broken: start again like the first time, which deletes nothing.
    }
    _schedule();
  }

  void notifyListeners() {}

  /// What to say about an unexpected error.
  String problemOf(Object error) => tr(
    'Playlists not synchronised: trying again shortly',
    'Playlist non sincronizzate: riprovo tra poco',
  );

  final DeviceService manager;
  final ListRecords records;
  final File? file;
  final Duration every;

  /// Longest wait before trying again with a device that is switched off.
  final Duration maxWait;

  /// How often to look on the network for a device that does not answer: it may
  /// have changed address. `null` = only when asked with [syncNow].
  final Duration? seekEvery;
  final void Function(String message)? log;

  final _links = <String, _Link>{};
  String _salt = _hex(16);
  Timer? _timer, _soon;
  Future<void> _work = Future.value(), _saving = Future.value();
  String? _busy;
  Object? _seen;
  bool closed = false;

  static final _random = Random.secure();
  static String _hex(int bytes) => [
    for (var i = 0; i < bytes; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  bool isOn(ManagedDevice d) => _links.containsKey(d.id);

  /// It is comparing the playlists right now.
  bool isBusy(ManagedDevice d) => _busy == d.id;
  DateTime? lastOf(ManagedDevice d) => _links[d.id]?.last;
  String? errorOf(ManagedDevice d) => _links[d.id]?.error;

  /// Playlists removed on one side, which the user must decide about.
  List<SyncMissing> missingOf(ManagedDevice d) =>
      _links[d.id]?.missing ?? const [];

  /// The device does not answer: it will receive the changes when it comes
  /// back.
  bool isAway(ManagedDevice d) => _links[d.id]?.away ?? false;

  /// Only the playlists are equal: groups, order and on/off are its own
  /// business.
  bool isListsOnly(ManagedDevice d) => _links[d.id]?.listsOnly ?? false;

  Future<void> setListsOnly(ManagedDevice d, bool on) async {
    final link = _links[d.id];
    if (link == null || link.listsOnly == on) return;
    link
      ..listsOnly = on
      ..stamp = null;
    notifyListeners();
    await _save();
    await syncNow();
  }

  Future<void> setOn(ManagedDevice d, bool on, {bool listsOnly = false}) async {
    if (on == isOn(d)) return;
    if (on) {
      _links[d.id] = _Link(SyncMemory(), listsOnly: listsOnly);
    } else {
      _links.remove(d.id);
    }
    notifyListeners();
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
    } on Object catch (e) {
      // The question stays, to be answered again.
      link.error = e is DeviceException ? e.message : problemOf(e);
      notifyListeners();
      return;
    }
    link.memory.pairs.removeWhere((p) => p.here == pair.here);
    link
      ..missing = [...link.missing.where((m) => m != missing)]
      ..stamp = null;
    await _round(d, link);
  });

  /// Compares with all devices at once.
  Future<void> syncNow() => _all(seek: true);

  Future<void> _all({bool seek = false}) => _queue(() async {
    for (final d in manager.devices) {
      final link = _links[d.id];
      if (link == null || closed) continue;
      if (!seek && (link.retryAt?.isAfter(DateTime.now()) ?? false)) continue;
      final due = switch ((seekEvery, link.sought)) {
        (final every?, final last?) =>
          link.away && DateTime.now().difference(last) > every,
        (_?, null) => link.away,
        _ => false,
      };
      if (seek || due) link.sought = DateTime.now();
      await _round(d, link, seek: seek || due);
    }
  });

  /// One thing at a time. One that fails does not stop those after it.
  Future<void> _queue(Future<void> Function() job) {
    final next = _work.then((_) => closed ? null : job());
    _work = next.then((_) {}, onError: (Object _) {});
    return next;
  }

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
      _ => throw DeviceException(
        tr(
          'Update Palinsestra on that device to keep the playlists the same',
          'Aggiorna Palinsestra su quel dispositivo per tenere uguali le playlist',
        ),
      ),
    };
  }

  Future<void> _round(ManagedDevice d, _Link link, {bool seek = false}) async {
    final library = records.library;
    // Playlists not read yet: they would seem to have disappeared.
    if (library.library == null || library.loading) return;
    final before = records.version;
    final quiet = link.version == before;
    if (!quiet) {
      _busy = d.id;
      notifyListeners();
    }
    try {
      final (:stamp, lists: found) = await _pull(
        d,
        known: quiet ? link.stamp : null,
        seek: seek,
      );
      if (found != null) {
        final full = await records.read();
        final hereSeen = link.pick(full), thereSeen = link.pick(found);
        var here = hereSeen, there = thereSeen, now = stamp, again = false;
        (Object, StackTrace)? failed;
        final plan = planSync(link.memory, here, there, _seal);
        if (!plan.isEmpty) {
          (:again, :failed) = await _carryOut(d, link, plan, full, stamp);
          here = link.pick(await records.read());
          final after = await _pull(d);
          there = link.pick(after.lists!);
          now = after.stamp;
        }
        if (link.memory.settle(
          here,
          there,
          _seal,
          plan: plan,
          hereSeen: hereSeen,
          thereSeen: thereSeen,
        )) {
          again = true;
        }
        link
          ..missing = plan.missing
          ..stamp = again || failed != null ? null : now
          ..version = records.version;
        await _save();
        if (failed case (final e, final trace)) {
          Error.throwWithStackTrace(e, trace);
        }
      }
      link
        ..last = DateTime.now()
        ..error = null
        ..away = false
        ..sought = null
        ..failures = 0
        ..retryAt = null;
    } on DeviceException catch (e) {
      // TV off or app closed: it is retried, less and less often.
      link
        ..error = e.message
        ..away = e.unreachable
        ..retryAt = DateTime.now().add(
          Duration(
            seconds: min(maxWait.inSeconds, 15 << min(link.failures++, 5)),
          ),
        );
      await _save();
    } on Object catch (e) {
      log?.call(
        tr(
          'Playlist synchronisation: ${e.runtimeType}',
          'Sincronia delle playlist: ${e.runtimeType}',
        ),
      );
      link
        ..error = problemOf(e)
        ..away = false
        ..retryAt = DateTime.now().add(const Duration(minutes: 1));
    } finally {
      _busy = null;
      notifyListeners();
    }
  }

  /// If something fails the rest is done and then it is reported: at the next
  /// comparison whatever is missing will still be different.
  ///
  /// [full] are the playlists here with all their fields: a new playlist starts
  /// from the choices here even if afterwards each goes its own way. [stamp]
  /// says how the other device was when it was decided. `again`: a comparison
  /// must be redone; `failed`: the first thing refused.
  Future<({bool again, (Object, StackTrace)? failed})> _carryOut(
    ManagedDevice d,
    _Link link,
    SyncPlan plan,
    List<ListRecord> full,
    String? stamp,
  ) async {
    var again = false;
    (Object, StackTrace)? failed;
    Future<bool> attempt(Future<void> Function() step) async {
      try {
        await step();
        return true;
      } on Object catch (e, trace) {
        if (e is DeviceException && e.unreachable) rethrow;
        failed ??= (e, trace);
        return false;
      }
    }

    for (final (i, r) in plan.createThere.indexed) {
      // Another manager may have just added it: twice would be a duplicate.
      // From the second one on, looking at the links is enough.
      final now = await _pull(d, known: i == 0 ? stamp : null);
      final key = listLinkKey(r['link']);
      if (now.lists?.any((l) => listLinkKey(l['link']) == key) ?? false) {
        again = true;
        continue;
      }
      await attempt(() async {
        final id = _hex(8);
        await manager.call(d, 'api/put', {
          'list': {
            ...full.firstWhere((f) => f['id'] == r['id'], orElse: () => r),
            'id': id,
          },
        });
        link.memory.pairs.add(SyncPair('${r['id']}', id));
      });
    }
    void undone(String here, ListRecord fields) =>
        (plan.undone[here] ??= {}).addAll(fields.keys);
    for (final MapEntry(:key, :value) in plan.putThere.entries) {
      final done = await attempt(
        () => manager.call(d, 'api/put', {
          'list': {...value, 'id': key},
        }),
      );
      if (!done) {
        undone(link.memory.pairs.firstWhere((p) => p.there == key).here, value);
      }
    }
    // What arrives from the other device: in the history it carries its name.
    await Backend.as(d.name, () async {
      for (final r in plan.createHere) {
        await attempt(() async {
          final id = await records.create(r);
          link.memory.pairs.add(SyncPair(id, '${r['id']}'));
        });
      }
      for (final MapEntry(:key, :value) in plan.putHere.entries) {
        if (!await attempt(() => records.patch(key, value))) undone(key, value);
      }
      if (plan.orderHere case final ids?) {
        plan.orderUndone = !await attempt(() => records.order(ids));
      }
      await attempt(() async => records.view.history?.flush());
    });
    if (plan.orderThere case final ids?) {
      plan.orderUndone = !await attempt(
        () => manager.call(d, 'api/order', {'ids': ids}),
      );
    }
    return (again: again, failed: failed);
  }

  void _schedule() {
    _timer?.cancel();
    _timer = _links.isEmpty || closed
        ? null
        : Timer.periodic(every, (_) {
            if (_busy == null) unawaited(_all());
          });
  }

  /// To be called when the playlists here change: an edit leaves after a
  /// moment, without waiting for the round.
  void libraryChanged() {
    if (_links.isEmpty || closed) return;
    final now = records.version;
    if (now == _seen) return;
    _seen = now;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), () => unawaited(_all()));
  }

  /// Unlinked devices: their sync is forgotten too.
  void pruned() {
    final gone = {..._links.keys}..removeAll(manager.devices.map((d) => d.id));
    if (gone.isEmpty) return;
    gone.forEach(_links.remove);
    _schedule();
    unawaited(_save());
  }

  /// One at a time: they go through the same temporary file.
  Future<void> _save() => _saving = _saving.then((_) => _write());

  Future<void> _write() async {
    final f = file;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'salt': _salt,
          'devices': {
            for (final MapEntry(:key, :value) in _links.entries)
              key: {
                ...value.memory.toJson(),
                if (value.listsOnly) 'listsOnly': true,
              },
          },
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException catch (e) {
      log?.call(
        tr(
          'Playlist synchronisation not saved: $e',
          'Sincronia delle playlist non salvata: $e',
        ),
      );
    }
  }

  /// Finishes the comparison in progress, without starting others.
  Future<void> close() {
    closed = true;
    _timer?.cancel();
    _soon?.cancel();
    return _work.then((_) {}, onError: (Object _) {});
  }
}
