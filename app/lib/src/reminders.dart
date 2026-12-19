// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Un promemoria per un programma della guida.
@immutable
class Reminder {
  const Reminder({
    required this.channelKey,
    required this.channelName,
    required this.title,
    required this.start,
    this.stop,
  });

  /// Chiave del canale (`ChannelKey.value`): mai il suo indirizzo.
  final String channelKey;
  final String channelName;
  final String title;

  /// Inizio e fine in UTC.
  final DateTime start;
  final DateTime? stop;

  /// Identità: stesso canale e stesso orario d'inizio.
  String get id => '$channelKey@${start.toUtc().toIso8601String()}';

  Map<String, Object?> toJson() => {
    'channelKey': channelKey,
    'channelName': channelName,
    'title': title,
    'start': start.toUtc().toIso8601String(),
    'stop': ?stop?.toUtc().toIso8601String(),
  };

  static Reminder? fromJson(Object? data) {
    if (data is! Map<String, Object?>) return null;
    final key = data['channelKey'], start = data['start'];
    if (key is! String || start is! String) return null;
    final s = DateTime.tryParse(start);
    if (s == null) return null;
    return Reminder(
      channelKey: key,
      channelName: data['channelName'] as String? ?? '',
      title: data['title'] as String? ?? '',
      start: s.toUtc(),
      stop: switch (data['stop']) {
        final String v => DateTime.tryParse(v)?.toUtc(),
        _ => null,
      },
    );
  }
}

/// Promemoria dei programmi: avvisano [lead] prima dell'inizio con un
/// messaggio discreto ("Guarda" / "Ignora"); quelli passati si tolgono da
/// soli. Salvati in un piccolo file JSON nella cartella dei dati.
class Reminders extends ChangeNotifier {
  Reminders({
    this.file,
    this.lead = const Duration(minutes: 2),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _schedule();
  }

  /// Legge [file]; se manca o è rovinato si parte senza promemoria.
  static Future<Reminders> load(File file) async {
    final r = Reminders(file: file);
    try {
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());
        if (data is List) {
          for (final item in data) {
            if (Reminder.fromJson(item) case final x?) r._items[x.id] = x;
          }
        }
      }
    } on Object {
      // Nessun promemoria.
    }
    r._prune();
    r._schedule();
    return r;
  }

  final File? file;

  /// Anticipo dell'avviso.
  final Duration lead;
  final DateTime Function() _now;
  final _items = <String, Reminder>{};
  final _due = <Reminder>[];
  final _started = <String>{};
  Timer? _timer;

  /// Chiamata quando un programma con promemoria comincia (per il passaggio
  /// automatico al canale, se l'utente l'ha scelto).
  void Function(Reminder reminder)? onStart;
  Future<void> _saving = Future.value();

  /// Promemoria futuri, dal più vicino.
  List<Reminder> get upcoming =>
      _items.values.toList()..sort((a, b) => a.start.compareTo(b.start));

  /// Altri promemoria su canali diversi che si sovrappongono a [r]: non si
  /// possono guardare entrambi. Senza ora di fine vale un'ora.
  List<Reminder> conflictsWith(Reminder r) {
    DateTime end(Reminder x) => x.stop ?? x.start.add(const Duration(hours: 1));
    return [
      for (final x in upcoming)
        if (x.channelKey != r.channelKey &&
            x.start.isBefore(end(r)) &&
            r.start.isBefore(end(x)))
          x,
    ];
  }

  /// Avvisi da mostrare adesso (scattati e non ancora gestiti).
  List<Reminder> get due => List.unmodifiable(_due);

  bool has(String channelKey, DateTime start) => _items.containsKey(
    Reminder(
      channelKey: channelKey,
      channelName: '',
      title: '',
      start: start,
    ).id,
  );

  /// Aggiunge un promemoria; i programmi già iniziati non ne hanno.
  bool add(Reminder r) {
    if (!r.start.isAfter(_now().toUtc())) return false;
    _items[r.id] = r;
    _changed();
    return true;
  }

  void remove(Reminder r) {
    if (_items.remove(r.id) == null) return;
    _due.removeWhere((d) => d.id == r.id);
    _changed();
  }

  /// L'avviso è stato visto (Guarda o Ignora): sparisce.
  void dismiss(Reminder r) => remove(r);

  /// La guida ha spostato il programma: il promemoria segue il nuovo
  /// orario (e l'avviso già mostrato torna ad aspettare, se serve).
  void move(Reminder r, DateTime start, DateTime? stop) {
    if (!_items.containsKey(r.id) || start.isAtSameMomentAs(r.start)) return;
    _items.remove(r.id);
    _due.removeWhere((d) => d.id == r.id);
    final moved = Reminder(
      channelKey: r.channelKey,
      channelName: r.channelName,
      title: r.title,
      start: start.toUtc(),
      stop: stop?.toUtc(),
    );
    _items[moved.id] = moved;
    _changed();
  }

  void _changed() {
    _schedule();
    notifyListeners();
    _saving = _saving.then((_) => _save());
  }

  /// Toglie i promemoria di programmi iniziati da più di 30 minuti.
  void _prune() {
    final limit = _now().toUtc().subtract(const Duration(minutes: 30));
    _items.removeWhere((_, r) => r.start.isBefore(limit));
    _due.removeWhere((r) => !_items.containsKey(r.id));
  }

  /// Un solo timer, puntato al prossimo avviso.
  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final now = _now().toUtc();
    var changed = false;
    final starting = <Reminder>[];
    for (final r in upcoming) {
      if (!r.start.subtract(lead).isAfter(now) &&
          !_due.any((d) => d.id == r.id)) {
        _due.add(r);
        changed = true;
      }
      if (!r.start.isAfter(now) && _started.add(r.id)) starting.add(r);
    }
    final before = _items.length;
    _prune();
    if (_items.length != before) changed = true;
    final next = ([
      for (final r in upcoming) ...[r.start.subtract(lead), r.start],
    ]..sort()).where((t) => t.isAfter(now)).firstOrNull;
    // Anche senza avvisi in arrivo, un controllo ogni tanto pulisce i
    // vecchi promemoria.
    final wait = next == null
        ? const Duration(minutes: 10)
        : next.difference(now) + const Duration(milliseconds: 1);
    if (_items.isNotEmpty) _timer = Timer(wait, _tick);
    if (changed) notifyListeners();
    // Solo i programmi appena iniziati (non quelli già passati all'avvio).
    for (final r in starting) {
      if (now.difference(r.start) < const Duration(minutes: 1)) {
        onStart?.call(r);
      }
    }
  }

  void _tick() => _schedule();

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ')
            .convert([for (final r in upcoming) r.toJson()]),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException {
      // Non salvati: valgono per questa sessione.
    }
  }

  /// Attende la fine dei salvataggi in corso.
  Future<void> flush() => _saving;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
