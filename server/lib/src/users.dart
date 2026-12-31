// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:stream_core/stream_core.dart';

import 'access.dart';
import 'json_file.dart';

/// A person at home, with their own addresses and preferences.
final class ServerUser {
  const ServerUser({
    required this.id,
    required this.name,
    required this.token,
    this.hiddenGroups = const {},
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

  static String groupName(Iterable<String> path) => path.join(' | ');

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
    bool? recordings,
    bool? films,
    bool? record,
    bool? providerLinks,
  }) => ServerUser(
    id: id,
    name: name ?? this.name,
    token: token ?? this.token,
    hiddenGroups: hiddenGroups ?? this.hiddenGroups,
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

  void save(ServerUser user) => _store({..._all, user.id: user});

  void remove(String id) => _store({..._all}..remove(id));

  void _store(Map<String, ServerUser> next) {
    writeJsonFile(_file, [
      for (final u in next.values)
        {
          'id': u.id,
          'name': u.name,
          'token': u.token,
          'hiddenGroups': u.hiddenGroups.toList(),
          'recordings': u.recordings,
          'films': u.films,
          'record': u.record,
          'providerLinks': u.providerLinks,
        },
    ], private: true);
    _all
      ..clear()
      ..addAll(next);
  }
}
