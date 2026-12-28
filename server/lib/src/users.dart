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
    this.films = true,
    this.record = true,
    this.providerLinks = false,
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

  /// Vede film e serie.
  final bool films;

  /// I dispositivi collegati per lui possono registrare i suoi canali.
  final bool record;

  /// Vede il link originale dei canali, che può contenere le credenziali di
  /// un abbonamento. Spento finché chi amministra non lo permette.
  final bool providerLinks;

  /// Chi non vede le registrazioni non ne fa.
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
            // Salvato da una versione che non li aveva: a chi nasconde dei
            // gruppi non si apre niente di nuovo senza che lo decida chi
            // amministra.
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
