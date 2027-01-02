// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2027 Palinsestra contributors

import 'model.dart';

/// Brings what is saved by group ([GroupNode.pathKey] → anything) to the keys
/// of [library]. The playlist's segment is in them only when the playlists are
/// several: without this, adding a second one or switching one off would lose
/// what was chosen.
///
/// [before]: the playlist that was alone until now (see [ChannelLibrary.only]).
/// If it is not known, a key without a playlist goes to all those that have
/// that group. The keys of playlists switched off stay as they are.
Map<String, V> rekeyGroups<V>(
  Map<String, V> saved,
  ChannelLibrary library, {
  String? before,
}) {
  final out = <String, V>{};
  final only = library.only;
  if (only != null) {
    final own = GroupNode.inUnit(only, ''),
        inside = '$own${GroupNode.pathKeySeparator}';
    for (final MapEntry(:key, :value) in saved.entries) {
      if (key != own && !key.startsWith(inside)) {
        out[key] = value;
      } else if (!saved.containsKey(GroupNode.ownPath(key))) {
        out[GroupNode.ownPath(key)] = value;
      }
    }
    return out;
  }
  final units = [
    for (final g in library.root.groups)
      if (g.unit != null) g,
  ];
  if (units.isEmpty) return saved;
  Map<String, Set<String>>? inUnits;
  for (final MapEntry(:key, :value) in saved.entries) {
    if (key.startsWith(GroupNode.unitKeyPrefix)) {
      out[key] = value;
      continue;
    }
    final targets = before != null
        ? [before]
        : [
            for (final MapEntry(key: unit, value: has) in (inUnits ??= {
              for (final u in units)
                u.unit!: {
                  '',
                  for (final g in u.allGroups) GroupNode.ownPath(g.pathKey),
                },
            }).entries)
              if (has.contains(key)) unit,
          ];
    // Nobody has it now: it waits for the playlist to come back.
    if (targets.isEmpty) out[key] = value;
    for (final unit in targets) {
      final now = GroupNode.inUnit(unit, key);
      if (!saved.containsKey(now)) out[now] = value;
    }
  }
  return out;
}

/// The groups of a library, to find again those chosen by name: each is
/// remembered with its key too, which tells the playlist by its id. So a choice
/// survives a playlist renamed, added beside the only one or switched off.
final class GroupDirectory {
  GroupDirectory(ChannelLibrary library) : _only = library.only {
    for (final g in library.root.allGroups) {
      final key = _only == null
          ? g.pathKey
          : GroupNode.inUnit(_only, g.pathKey);
      final name = nameOf(g.path);
      _byKey[key] = (name: name, key: key, path: g.path);
      (_byName[name] ??= []).add(key);
      if (_only == null && g.path.length > 1) {
        (_byOwnName[nameOf(g.path.skip(1))] ??= []).add(key);
      }
    }
  }

  static const _between = ' | ';
  static String nameOf(Iterable<String> path) => path.join(_between);

  final String? _only;
  final _byKey = <String, ({String name, String key, List<String> path})>{};
  final _byName = <String, List<String>>{};

  /// Without the playlist's name in front.
  final _byOwnName = <String, List<String>>{};

  /// Path of the group called [name] now.
  List<String>? pathOf(String name) => _byKey[_byName[name]?.first]?.path;

  /// What [chosen] (name → keys known for it) is called today. What is not
  /// there now is kept; when it is not clear which group a name means, as for
  /// those saved without a key, all the possible ones are taken.
  Map<String, Set<String>> follow(Map<String, Set<String>> chosen) {
    final out = <String, Set<String>>{};
    for (final MapEntry(key: name, value: keys) in chosen.entries) {
      var now = [for (final k in keys) ?_byKey[k]];
      if (now.isEmpty) {
        now = [
          for (final k
              in _byName[name] ??
                  (keys.isEmpty ? _alike(name) : const <String>[]))
            _byKey[k]!,
        ];
      }
      for (final g in now) {
        (out[g.name] ??= {}).add(g.key);
      }
      final gone = keys.where((k) => !_byKey.containsKey(k));
      if (now.isEmpty || gone.isNotEmpty) {
        (out[now.firstOrNull?.name ?? name] ??= {}).addAll(gone);
      }
    }
    return out;
  }

  /// The name was saved when the playlists were one, or several.
  List<String> _alike(String name) {
    if (_only == null) return _byOwnName[name] ?? const [];
    final cut = name.indexOf(_between);
    return cut < 0
        ? const []
        : _byName[name.substring(cut + _between.length)] ?? const [];
  }
}
