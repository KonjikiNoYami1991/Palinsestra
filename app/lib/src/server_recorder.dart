// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';

/// Canale dell'app che arriva da un Palinsestra Server.
typedef ServerChannel = ({Uri base, String channelId, String sourceId});

/// Fine di un programma, anche se la guida non la dice.
DateTime programmeEnd(EpgProgramme p) =>
    p.stop ?? p.start.add(EpgStore.fallbackDuration);

/// Registra le trasmissioni sul server da cui arriva il canale.
///
/// Per guardare basta il token dei player; per registrare serve quello di
/// amministrazione, che si chiede la prima volta e resta nel portachiavi,
/// legato all'indirizzo per cui è stato scritto.
final class ServerRecorder {
  const ServerRecorder(this.backend);

  final Backend backend;

  /// Il server del canale (`null` se non arriva da un server). Conta solo lo
  /// **stesso** canale: la variante preferita e quelle del failover sicuro.
  static ServerChannel? channelOf(ChannelNode channel) {
    final first = channel.primary;
    for (final v in [first, ...channel.failoverCandidates(first)]) {
      if (ServerAdmin.parseStream(v.entry.streamUrl) case final s?) {
        return (base: s.base, channelId: s.channelId, sourceId: v.source.id);
      }
    }
    return null;
  }

  /// Accesso già autorizzato (`null`: va chiesto il token).
  Future<ServerAdmin?> accessTo(ServerChannel target) async {
    // Lo stesso server può arrivare da più playlist (anche derivate).
    for (final id in {
      target.sourceId,
      for (final s in backend.latest?.sources ?? const <PlaylistSource>[]) s.id,
    }) {
      final saved = await backend.credentials.read(
        AppServices.serverCredentialKey(id),
      );
      final token = saved?.token;
      if (token != null && saved!.values['base'] == '${target.base}') {
        return ServerAdmin(target.base, token);
      }
    }
    return null;
  }

  /// Prova [token] e, se il server lo accetta, lo salva. Lancia
  /// [ServerLinkException].
  Future<ServerAdmin> authorize(ServerChannel target, String token) async {
    final admin = ServerAdmin(target.base, token.trim());
    await admin.recordings();
    await backend.credentials.write(
      AppServices.serverCredentialKey(target.sourceId),
      SourceCredentials(token: admin.token, values: {'base': '${target.base}'}),
    );
    return admin;
  }

  /// La registrazione, in programma o in corso, proprio di [p].
  static ServerRecording? find(
    Iterable<ServerRecording> all,
    ServerChannel target,
    EpgProgramme p,
  ) {
    const close = Duration(minutes: 1);
    for (final r in all) {
      if (r.channelId != target.channelId || !(r.scheduled || r.recording)) {
        continue;
      }
      // Se la trasmissione era già in onda, l'inizio è quello del comando.
      final sameStart =
          r.start.difference(p.start).abs() <= close ||
          (r.start.isAfter(p.start) && r.start.isBefore(programmeEnd(p)));
      if (sameStart && r.stop.difference(programmeEnd(p)).abs() <= close) {
        return r;
      }
    }
    return null;
  }

  /// Registra [p]: dall'inizio, o da adesso se è già in onda.
  static Future<List<ServerRecording>> record(
    ServerAdmin admin,
    ServerChannel target,
    EpgProgramme p, {
    required DateTime now,
  }) => admin.record(
    channelId: target.channelId,
    title: p.title,
    start: p.start.isAfter(now) ? p.start : null,
    stop: programmeEnd(p),
  );
}
