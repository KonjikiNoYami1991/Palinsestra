// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

/// A reminder for a programme in the guide.
@immutable
class Reminder {
  const Reminder({
    required this.channelKey,
    required this.channelName,
    required this.title,
    required this.start,
    this.stop,
  });

  /// Channel key (`ChannelKey.value`): never its address.
  final String channelKey;
  final String channelName;
  final String title;

  /// Start and end in UTC.
  final DateTime start;
  final DateTime? stop;

  /// Identity: same channel and same start time.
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

/// Recurring reminder: all episodes with the same title (case-insensitive) on a
/// channel, as they appear in the guide.
@immutable
class ReminderSeries {
  const ReminderSeries({
    required this.channelKey,
    required this.channelName,
    required this.title,
  });

  final String channelKey;
  final String channelName;
  final String title;

  String get id => '$channelKey|${normalizeTitle(title)}';

  bool matches(String channel, String programme) =>
      channel == channelKey &&
      normalizeTitle(programme) == normalizeTitle(title);

  /// Comparable title: no upper case or double spaces.
  static String normalizeTitle(String t) =>
      t.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Map<String, Object?> toJson() => {
    'channelKey': channelKey,
    'channelName': channelName,
    'title': title,
  };

  static ReminderSeries? fromJson(Object? data) {
    if (data is! Map<String, Object?>) return null;
    final key = data['channelKey'], title = data['title'];
    if (key is! String || title is! String || title.trim().isEmpty) {
      return null;
    }
    return ReminderSeries(
      channelKey: key,
      channelName: data['channelName'] as String? ?? '',
      title: title,
    );
  }
}

/// Programme reminders: they notify [lead] before the start with a discreet
/// message ("Watch" / "Ignore"); past ones remove themselves. Saved in a small
/// JSON file in the data folder.
class Reminders extends ChangeNotifier {
  Reminders({
    this.file,
    this.lost = false,
    this._lead = const Duration(minutes: 2),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _schedule();
  }

  /// Reads [file]; if it is missing or broken it starts without reminders. See
  /// [readDataFile], also for [log].
  static Future<Reminders> load(
    File file, {
    void Function(String message)? log,
  }) async {
    final read = await readDataFile(
      file,
      (data) {
        // First version: only the list of reminders.
        final items = switch (data) {
          final List<Object?> l => l,
          {'reminders': final List<Object?> l} => l,
          _ => throw const FormatException(),
        };
        return (
          items: [for (final item in items) ?Reminder.fromJson(item)],
          series: [
            if (data case {'series': final List<Object?> l})
              for (final item in l) ?ReminderSeries.fromJson(item),
          ],
          skipped: [
            if (data case {'skipped': final List<Object?> l})
              ...l.whereType<String>(),
          ],
        );
      },
      name: tr('Reminders', 'Promemoria'),
      redo: tr(
        'Add them again, or restore a backup',
        'Aggiungili di nuovo, o ripristina un backup',
      ),
      log: log ?? debugPrint,
    );
    final r = Reminders(file: read.file, lost: read.lost);
    if (read.data case final data?) {
      r._items.addAll({for (final x in data.items) x.id: x});
      r._series.addAll({for (final x in data.series) x.id: x});
      r._skipped.addAll(data.skipped);
    }
    r._prune();
    r._schedule();
    return r;
  }

  /// Where they are saved (`null`: in memory only).
  final File? file;

  /// The file was there but could not be read: what is missing here has not
  /// been removed by the user.
  final bool lost;

  /// Advance of the notice (Settings › Reminders).
  Duration get lead => _lead;
  Duration _lead;
  set lead(Duration v) {
    if (v == _lead || v.isNegative) return;
    _lead = v;
    _schedule();
    notifyListeners();
  }

  final _series = <String, ReminderSeries>{};

  /// Episodes of a series removed or ignored: the guide does not put them back.
  final _skipped = <String>{};
  final DateTime Function() _now;
  final _items = <String, Reminder>{};
  final _due = <Reminder>[];
  final _started = <String>{};
  Timer? _timer;

  /// Called when a programme with a reminder begins (for the automatic switch
  /// to the channel, if the user chose it).
  void Function(Reminder reminder)? onStart;
  Future<void> _saving = Future.value();

  /// Future reminders, nearest first.
  List<Reminder> get upcoming =>
      _items.values.toList()..sort((a, b) => a.start.compareTo(b.start));

  /// Other reminders on different channels that overlap [r]: both cannot be
  /// watched. Without an end time it counts as one hour.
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

  /// Notices to show now (triggered and not handled yet).
  List<Reminder> get due => List.unmodifiable(_due);

  bool has(String channelKey, DateTime start) => _items.containsKey(
    Reminder(
      channelKey: channelKey,
      channelName: '',
      title: '',
      start: start,
    ).id,
  );

  /// Adds a reminder; programmes already started do not get one.
  bool add(Reminder r) {
    if (!r.start.isAfter(_now().toUtc())) return false;
    _items[r.id] = r;
    _changed();
    return true;
  }

  void remove(Reminder r) {
    if (_items.remove(r.id) == null) return;
    if (_series.values.any((x) => x.matches(r.channelKey, r.title))) {
      _skipped.add(r.id);
    }
    _due.removeWhere((d) => d.id == r.id);
    _changed();
  }

  /// Recurring reminders, by channel and title.
  List<ReminderSeries> get series =>
      _series.values.toList()..sort((a, b) => a.title.compareTo(b.title));

  bool hasSeries(String channelKey, String title) => _series.containsKey(
    ReminderSeries(channelKey: channelKey, channelName: '', title: title).id,
  );

  void addSeries(ReminderSeries s) {
    if (_series.containsKey(s.id)) return;
    _series[s.id] = s;
    _changed();
  }

  /// Removes the series and its future episodes already listed.
  void removeSeries(ReminderSeries s) {
    if (_series.remove(s.id) == null) return;
    final ids = {
      for (final r in _items.values)
        if (s.matches(r.channelKey, r.title)) r.id,
    };
    _items.removeWhere((id, _) => ids.contains(id));
    _due.removeWhere((d) => ids.contains(d.id));
    // The skipped ones carry no title: with another series on the channel they
    // stay, and go by themselves when they are past.
    if (!_series.values.any((x) => x.channelKey == s.channelKey)) {
      _skipped.removeWhere((id) => id.startsWith('${s.channelKey}@'));
    }
    _changed();
  }

  /// Adds the episodes of [s] found among its channel's [programmes] (the
  /// future ones, not already present and not removed by the user).
  void fillSeries(
    ReminderSeries s,
    Iterable<({String title, DateTime start, DateTime? stop})> programmes,
  ) {
    if (!_series.containsKey(s.id)) return;
    final now = _now().toUtc();
    var added = false;
    for (final p in programmes) {
      if (!s.matches(s.channelKey, p.title) || !p.start.isAfter(now)) continue;
      final r = Reminder(
        channelKey: s.channelKey,
        channelName: s.channelName,
        title: p.title,
        start: p.start.toUtc(),
        stop: p.stop?.toUtc(),
      );
      if (_items.containsKey(r.id) || _skipped.contains(r.id)) continue;
      _items[r.id] = r;
      added = true;
    }
    if (added) _changed();
  }

  /// The notice has been seen (Watch or Ignore): it disappears.
  void dismiss(Reminder r) => remove(r);

  /// The guide moved the programme: the reminder follows the new time (and a
  /// notice already shown goes back to waiting, if needed).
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

  /// Removes reminders of programmes that started more than 30 minutes ago.
  void _prune() {
    final limit = _now().toUtc().subtract(const Duration(minutes: 30));
    _items.removeWhere((_, r) => r.start.isBefore(limit));
    _skipped.removeWhere((id) {
      final at = DateTime.tryParse(id.substring(id.lastIndexOf('@') + 1));
      return at == null || at.isBefore(limit);
    });
    _due.removeWhere((r) => !_items.containsKey(r.id));
  }

  /// Longest wait before looking at the clock again: timers stop while the
  /// device sleeps, and know nothing of a clock that is moved. Shorter than the
  /// minute in which a programme counts as just started.
  static const _longest = Duration(seconds: 30);

  /// A single timer, set for the next notice.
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
    // Even with no notices coming, an occasional check clears old reminders.
    final wait = next == null
        ? _longest
        : next.difference(now) + const Duration(milliseconds: 1);
    if (_items.isNotEmpty) {
      _timer = Timer(wait > _longest ? _longest : wait, _tick);
    }
    if (changed) notifyListeners();
    // Only programmes that have just started (not those already past at
    // startup).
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
        const JsonEncoder.withIndent('  ').convert({
          'reminders': [for (final r in upcoming) r.toJson()],
          if (_series.isNotEmpty)
            'series': [for (final x in series) x.toJson()],
          if (_skipped.isNotEmpty) 'skipped': _skipped.toList()..sort(),
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException {
      // Not saved: they hold for this session.
    }
  }

  /// Waits for the saves in progress to finish.
  Future<void> flush() => _saving;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
