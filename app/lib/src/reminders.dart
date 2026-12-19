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
  Timer? _timer;
  Future<void> _saving = Future.value();

  /// Promemoria futuri, dal più vicino.
  List<Reminder> get upcoming =>
      _items.values.toList()..sort((a, b) => a.start.compareTo(b.start));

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
    for (final r in upcoming) {
      if (!r.start.subtract(lead).isAfter(now) &&
          !_due.any((d) => d.id == r.id)) {
        _due.add(r);
        changed = true;
      }
    }
    final before = _items.length;
    _prune();
    if (_items.length != before) changed = true;
    final next = upcoming
        .map((r) => r.start.subtract(lead))
        .where((t) => t.isAfter(now))
        .firstOrNull;
    // Anche senza avvisi in arrivo, un controllo ogni tanto pulisce i
    // vecchi promemoria.
    final wait = next == null
        ? const Duration(minutes: 10)
        : next.difference(now) + const Duration(milliseconds: 1);
    if (_items.isNotEmpty) _timer = Timer(wait, _tick);
    if (changed) notifyListeners();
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
