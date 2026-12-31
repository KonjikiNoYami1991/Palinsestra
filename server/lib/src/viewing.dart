// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'json_file.dart';

/// Films and episodes begun or watched and "My list", shared among a viewer's
/// devices: begin in the living room and finish in the bedroom.
///
/// Each entry has its own time (`at`) and the most recent wins; a removed entry
/// stays as `removed`, otherwise another device would put it back.
final class ViewingStates {
  ViewingStates(this._dir, this._log);

  final Directory _dir;
  final void Function(String message) _log;
  final _all = <String?, Map<String, Map<String, Map<String, Object?>>>>{};

  static const maxItems = 3000;
  static const _parts = ['entries', 'list'];

  /// Only what is needed, in the right type: the rest is discarded.
  static const _fields = <String, bool Function(Object?)>{
    'kind': _isKind,
    'id': _isInt,
    'title': _isText,
    'seriesId': _isInt,
    'seriesName': _isText,
    'season': _isInt,
    'number': _isInt,
    'poster': _isText,
    'category': _isText,
    'format': _isText,
    'position': _isInt,
    'duration': _isInt,
    'year': _isInt,
    'rating': _isNum,
    'watched': _isBool,
    'removed': _isBool,
    'at': _isText,
  };
  static bool _isKind(Object? v) => v == 'movie' || v == 'series';
  static bool _isInt(Object? v) => v is int && v >= 0;
  static bool _isNum(Object? v) => v is num;
  static bool _isBool(Object? v) => v is bool;
  static bool _isText(Object? v) => v is String && v.length <= 2000;

  File _file(String? owner) => renamedFile(
    '${_dir.path}/watched-${owner ?? 'all'}.json',
    '${_dir.path}/visti-${owner ?? tr('all', 'tutti')}.json',
  );

  Map<String, Map<String, Map<String, Object?>>> _of(String? owner) =>
      _all.putIfAbsent(owner, () {
        final state = {
          for (final p in _parts) p: <String, Map<String, Object?>>{},
        };
        _merge(state, readJsonFile(_file(owner), _log));
        return state;
      });

  Map<String, Object?> read(String? owner) => {
    for (final MapEntry(:key, :value) in _of(owner).entries)
      key: value.values.toList(),
  };

  void add(String? owner, Map<String, Object?> changes) {
    final state = _of(owner);
    if (!_merge(state, changes)) return;
    for (final part in state.values) {
      if (part.length <= maxItems) continue;
      final old = part.entries.toList()
        ..sort((a, b) => _at(a.value).compareTo(_at(b.value)));
      for (final e in old.take(part.length - maxItems)) {
        part.remove(e.key);
      }
    }
    writeJsonFile(_file(owner), read(owner), private: true);
  }

  void forget(String owner) {
    _all.remove(owner);
    final file = _file(owner);
    if (file.existsSync()) file.deleteSync();
  }

  static DateTime _at(Map<String, Object?> v) =>
      DateTime.parse(v['at']! as String);

  static bool _merge(
    Map<String, Map<String, Map<String, Object?>>> state,
    Object? data,
  ) {
    if (data is! Map<String, Object?>) return false;
    var changed = false;
    // A clock running ahead must not win for ever.
    final limit = DateTime.now().toUtc();
    for (final p in _parts) {
      final items = data[p];
      if (items is! List<Object?>) continue;
      for (final raw in items.whereType<Map<String, Object?>>()) {
        final v = {
          for (final MapEntry(:key, value: ok) in _fields.entries)
            if (raw[key] case final x? when ok(x)) key: x,
        };
        final at = DateTime.tryParse('${v['at']}')?.toUtc();
        if (at == null || !v.containsKey('kind') || !v.containsKey('id')) {
          continue;
        }
        final when = at.isAfter(limit) ? limit : at;
        v['at'] = when.toIso8601String();
        final id = '${v['kind']}/${v['id']}';
        final old = state[p]![id];
        if (old != null && !when.isAfter(_at(old))) continue;
        state[p]![id] = v;
        changed = true;
      }
    }
    return changed;
  }
}
