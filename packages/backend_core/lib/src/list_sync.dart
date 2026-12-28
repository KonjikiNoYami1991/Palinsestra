// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';

import 'backend.dart';
import 'device_service.dart';
import 'list_records.dart';

/// Che cosa fare di una playlist tolta da una parte sola.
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

/// Tiene uguali le playlist di quest'app e dei dispositivi per cui l'utente lo
/// ha chiesto, nei due sensi. Le regole sono in [planSync]; niente si cancella
/// mai da solo. Chi vuole sapere quando cambia qualcosa ridefinisce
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

  /// Riprende da dove si era.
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
      // La prima volta non c'è.
    } on FormatException {
      // Rovinato: si riparte come la prima volta, che non cancella niente.
    }
    _schedule();
  }

  void notifyListeners() {}

  /// Che cosa dire di un errore imprevisto.
  String problemOf(Object error) =>
      'Playlist non sincronizzate: riprovo tra poco';

  final DeviceService manager;
  final ListRecords records;
  final File? file;
  final Duration every;

  /// Attesa più lunga prima di riprovare con un dispositivo spento.
  final Duration maxWait;

  /// Ogni quanto cercare in rete un dispositivo che non risponde: può aver
  /// cambiato indirizzo. `null` = solo se lo si chiede con [syncNow].
  final Duration? seekEvery;
  final void Function(String message)? log;

  final _links = <String, _Link>{};
  String _salt = _hex(16);
  Timer? _timer, _soon;
  Future<void> _work = Future.value();
  String? _busy;
  Object? _seen;
  bool closed = false;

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

  /// Il dispositivo non risponde: riceverà le modifiche quando torna.
  bool isAway(ManagedDevice d) => _links[d.id]?.away ?? false;

  /// Uguali solo le playlist: gruppi, ordine e accensione sono affare suo.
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
    } on DeviceException catch (e) {
      link.error = e.message;
      notifyListeners();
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
      if (link == null || closed) continue;
      if (link.retryAt?.isAfter(DateTime.now()) ?? false) continue;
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

  Future<void> _queue(Future<void> Function() job) =>
      _work = _work.then((_) => closed ? null : job());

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
        final plan = planSync(link.memory, here, there, _seal);
        if (!plan.isEmpty) {
          again = await _carryOut(d, link, plan, full, stamp);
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
          ..stamp = again ? null : now
          ..version = records.version;
        await _save();
      }
      link
        ..last = DateTime.now()
        ..error = null
        ..away = false
        ..sought = null
        ..failures = 0
        ..retryAt = null;
    } on DeviceException catch (e) {
      // TV spenta o app chiusa: si riprova, sempre meno spesso.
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
      log?.call('Sincronia delle playlist: ${e.runtimeType}');
      link
        ..error = problemOf(e)
        ..away = false
        ..retryAt = DateTime.now().add(const Duration(minutes: 1));
    } finally {
      _busy = null;
      notifyListeners();
    }
  }

  /// Se qualcosa non riesce si fa il resto e poi si segnala: al prossimo
  /// confronto ciò che manca risulterà ancora diverso.
  ///
  /// [full] sono le playlist di qui con tutti i campi: una playlist nuova parte
  /// dalle scelte di qui anche se poi ognuno fa le sue. [stamp] dice com'era
  /// l'altro dispositivo quando si è deciso. Vero se va rifatto un confronto.
  Future<bool> _carryOut(
    ManagedDevice d,
    _Link link,
    SyncPlan plan,
    List<ListRecord> full,
    String? stamp,
  ) async {
    var again = false;
    DeviceException? failed;
    Future<void> attempt(Future<void> Function() step) async {
      try {
        await step();
      } on DeviceException catch (e) {
        if (e.unreachable) rethrow;
        failed ??= e;
      }
    }

    for (final (i, r) in plan.createThere.indexed) {
      // Un altro gestore può averla appena aggiunta: due volte sarebbe un
      // doppione. Dalla seconda in poi basta guardare i link.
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
    for (final MapEntry(:key, :value) in plan.putThere.entries) {
      await attempt(
        () => manager.call(d, 'api/put', {
          'list': {...value, 'id': key},
        }),
      );
    }
    await Backend.as(d.name, () => _here(link, plan));
    if (plan.orderThere case final ids?) {
      await attempt(() => manager.call(d, 'api/order', {'ids': ids}));
    }
    if (failed case final e?) throw e;
    return again;
  }

  /// Ciò che arriva dall'altro dispositivo: in cronologia porta il suo nome.
  Future<void> _here(_Link link, SyncPlan plan) async {
    for (final r in plan.createHere) {
      link.memory.pairs.add(SyncPair(await records.create(r), '${r['id']}'));
    }
    for (final MapEntry(:key, :value) in plan.putHere.entries) {
      await records.patch(key, value);
    }
    if (plan.orderHere case final ids?) await records.order(ids);
    await records.view.history?.flush();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = _links.isEmpty || closed
        ? null
        : Timer.periodic(every, (_) {
            if (_busy == null) unawaited(_all());
          });
  }

  /// Da chiamare quando cambiano le playlist di qui: una modifica parte dopo
  /// un attimo, senza aspettare il giro.
  void libraryChanged() {
    if (_links.isEmpty || closed) return;
    final now = records.version;
    if (now == _seen) return;
    _seen = now;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), () => unawaited(_all()));
  }

  /// Dispositivi scollegati: si dimentica anche la loro sincronia.
  void pruned() {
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
      log?.call('Sincronia delle playlist non salvata: $e');
    }
  }

  /// Finisce il confronto in corso, senza cominciarne altri.
  Future<void> close() {
    closed = true;
    _timer?.cancel();
    _soon?.cancel();
    return _work.then((_) {}, onError: (Object _) {});
  }
}
