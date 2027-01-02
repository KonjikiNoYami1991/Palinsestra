// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:stream_core/stream_core.dart';

import 'access.dart';
import 'films.dart';
import 'json_file.dart';

/// A person at home, with their own addresses and preferences.
final class ServerUser {
  const ServerUser({
    required this.id,
    required this.name,
    required this.token,
    this.hiddenGroups = const {},
    this.hiddenKeys = const {},
    this.recordings = true,
    this.films = true,
    this.record = true,
    this.providerLinks = false,
  });

  final String id;
  final String name;

  /// Token of their addresses: it only allows watching, and can be changed
  /// without touching the others.
  final String token;

  /// Groups they do not want to see, subgroups included ([groupName]).
  final Set<String> hiddenGroups;

  /// For each of [hiddenGroups], how to find it again if the playlists change:
  /// without this, renaming one or adding a second one would show everything.
  final Map<String, Set<String>> hiddenKeys;

  /// Sees the finished recordings.
  final bool recordings;

  /// Sees films and series.
  final bool films;

  /// The devices linked for them can record their channels.
  final bool record;

  /// Sees the original link of the channels, which may contain the credentials
  /// of a subscription. Off until the administrator allows it.
  final bool providerLinks;

  /// Whoever does not see recordings does not make any.
  bool get canRecord => record && recordings;

  static String groupName(Iterable<String> path) => GroupDirectory.nameOf(path);

  /// The same user, with the hidden groups called as they are today.
  ServerUser followed(GroupDirectory groups) {
    // Films and series are not in the library: their groups keep their name,
    // which a group of channels may have too.
    final films = hiddenGroups.where(Films.isGroup).toSet();
    final now = groups.follow({
      for (final name in hiddenGroups)
        if (!films.contains(name) ||
            hiddenKeys.containsKey(name) ||
            groups.pathOf(name) != null)
          name: hiddenKeys[name] ?? const {},
    });
    return copyWith(
      hiddenGroups: {...now.keys, ...films},
      hiddenKeys: {
        for (final MapEntry(:key, :value) in now.entries)
          if (value.isNotEmpty) key: value,
      },
    );
  }

  bool sees(ServedChannel c) =>
      hiddenGroups.isEmpty ||
      !Iterable.generate(
        c.group.length,
        (i) => i + 1,
      ).any((n) => hiddenGroups.contains(groupName(c.group.take(n))));

  ServerUser copyWith({
    String? name,
    String? token,
    Set<String>? hiddenGroups,
    Map<String, Set<String>>? hiddenKeys,
    bool? recordings,
    bool? films,
    bool? record,
    bool? providerLinks,
  }) => ServerUser(
    id: id,
    name: name ?? this.name,
    token: token ?? this.token,
    hiddenGroups: hiddenGroups ?? this.hiddenGroups,
    hiddenKeys: hiddenKeys ?? this.hiddenKeys,
    recordings: recordings ?? this.recordings,
    films: films ?? this.films,
    record: record ?? this.record,
    providerLinks: providerLinks ?? this.providerLinks,
  );
}

/// The server's users, in a file readable only by whoever starts it.
///
/// No passwords: the administrator gives each person their address. The
/// players' common token stays valid and sees everything.
final class ServerUsers {
  ServerUsers._(this._file, this._all);

  factory ServerUsers.load(File file, void Function(String message) log) {
    final all = <String, ServerUser>{};
    if (readJsonFile(file, log) case final List<Object?> data) {
      for (final u in data) {
        if (u case {
          'id': final String id,
          'name': final String name,
          'token': final String token,
          'hiddenGroups': final List<Object?> hidden,
          'recordings': final bool recordings,
        }) {
          all[id] = ServerUser(
            id: id,
            name: name,
            token: token,
            hiddenGroups: hidden.whereType<String>().toSet(),
            hiddenKeys: {
              if (u['hiddenKeys'] case final Map<String, Object?> keys)
                for (final MapEntry(:key, :value) in keys.entries)
                  if (value is List<Object?>)
                    key: value.whereType<String>().toSet(),
            },
            recordings: recordings,
            // Saved by a version that did not have them: for whoever hides
            // groups nothing new opens up unless the administrator decides so.
            films: u['films'] as bool? ?? hidden.isEmpty,
            record: u['record'] as bool? ?? hidden.isEmpty,
            providerLinks: u['providerLinks'] == true,
          );
        }
      }
    }
    return ServerUsers._(file, all);
  }

  final File _file;
  final Map<String, ServerUser> _all;

  Iterable<ServerUser> get all => _all.values;
  ServerUser? operator [](String id) => _all[id];

  ServerUser? byToken(String token) {
    ServerUser? found;
    for (final u in _all.values) {
      if (sameToken(token, u.token)) found = u;
    }
    return found;
  }

  bool nameTaken(String name, {String? except}) => _all.values.any(
    (u) => u.id != except && u.name.toLowerCase() == name.toLowerCase(),
  );

  ServerUser add(String name) {
    final user = ServerUser(
      id: 'u${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      token: newToken(),
    );
    save(user);
    return user;
  }

  GroupDirectory? _groups;

  /// The channels have changed: the hidden groups stay hidden under their new
  /// names.
  void follow(GroupDirectory groups) {
    _groups = groups;
    final next = {
      for (final MapEntry(:key, :value) in _all.entries)
        key: value.hiddenGroups.isEmpty ? value : value.followed(groups),
    };
    if (jsonEncode(_json(next)) != jsonEncode(_json(_all))) _store(next);
  }

  void save(ServerUser user) => _store({
    ..._all,
    user.id: switch (_groups) {
      final groups? => user.followed(groups),
      _ => user,
    },
  });

  void remove(String id) => _store({..._all}..remove(id));

  static List<Object?> _json(Map<String, ServerUser> all) => [
    for (final u in all.values)
      {
        'id': u.id,
        'name': u.name,
        'token': u.token,
        'hiddenGroups': u.hiddenGroups.toList(),
        if (u.hiddenKeys.isNotEmpty)
          'hiddenKeys': {
            for (final MapEntry(:key, :value) in u.hiddenKeys.entries)
              key: value.toList(),
          },
        'recordings': u.recordings,
        'films': u.films,
        'record': u.record,
        'providerLinks': u.providerLinks,
      },
  ];

  void _store(Map<String, ServerUser> next) {
    writeJsonFile(_file, _json(next), private: true);
    _all
      ..clear()
      ..addAll(next);
  }
}
