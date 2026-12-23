// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:stream_core/stream_core.dart';

import 'access.dart';
import 'json_file.dart';

/// Una persona di casa, con i suoi indirizzi e le sue preferenze.
final class ServerUser {
  const ServerUser({
    required this.id,
    required this.name,
    required this.token,
    this.hiddenGroups = const {},
    this.recordings = true,
  });

  final String id;
  final String name;

  /// Token dei suoi indirizzi: permette solo di guardare, e si può cambiare
  /// senza toccare gli altri.
  final String token;

  /// Gruppi che non vuole vedere, sottogruppi compresi ([groupName]).
  final Set<String> hiddenGroups;

  /// Vede le registrazioni finite.
  final bool recordings;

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
  }) => ServerUser(
    id: id,
    name: name ?? this.name,
    token: token ?? this.token,
    hiddenGroups: hiddenGroups ?? this.hiddenGroups,
    recordings: recordings ?? this.recordings,
  );
}

/// Gli utenti del server, in un file leggibile solo da chi lo avvia.
///
/// Niente password: chi amministra dà a ognuno il suo indirizzo. Il token
/// comune dei player resta valido e vede tutto.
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
        },
    ], private: true);
    _all
      ..clear()
      ..addAll(next);
  }
}
