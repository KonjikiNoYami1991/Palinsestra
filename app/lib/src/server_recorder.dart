// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;

/// Canale dell'app che arriva da un Palinsestra Server.
typedef ServerChannel = ({Uri base, String channelId, String sourceId});

/// Un server collegato, con il token dei player.
typedef ConnectedServer = ({ServerChannel target, String name, String token});

/// Fine di un programma, anche se la guida non la dice.
DateTime programmeEnd(EpgProgramme p) =>
    p.stop ?? p.start.add(EpgStore.fallbackDuration);

/// Registra le trasmissioni sul server da cui arriva il canale.
///
/// Per guardare basta il token dei player; per registrare ne serve un altro,
/// che il server dà a chi ha quello di amministrazione: lo si chiede quando si
/// collega il server, o la prima volta che si registra. Nel portachiavi resta
/// solo quello per registrare, legato all'indirizzo per cui è stato dato.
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

  /// Server collegati e accesi. Non tutte le playlist che hanno quella forma
  /// arrivano da un server Palinsestra: lo dicono i loro canali.
  Future<List<ConnectedServer>> servers() async {
    final latest = backend.latest;
    final out = <ConnectedServer>[];
    for (final s in latest?.sources ?? const <PlaylistSource>[]) {
      if (!s.enabled || !XtreamLogin.maybeServer(s.location)) continue;
      final from = latest?.library?.allChannels
          .expand((c) => c.variants)
          .where((v) => v.source.id == s.id)
          .firstOrNull;
      if (from == null ||
          ServerAdmin.parseStream(from.entry.streamUrl) == null &&
              !_isRecording(from.entry.streamUrl)) {
        continue;
      }
      final login = await _login(s);
      if (login == null || out.any((o) => o.target.base == login.base)) {
        continue;
      }
      out.add((
        target: (base: login.base, channelId: '', sourceId: s.id),
        name: s.name,
        token: login.password,
      ));
    }
    return out;
  }

  static bool _isRecording(String url) =>
      Uri.tryParse(url)?.path.contains('/recordings/') ?? false;

  Future<XtreamLogin?> _login(PlaylistSource s) async {
    final c = await backend.credentials.read(s.id) ?? const SourceCredentials();
    return c.missingFor(s.location).isEmpty
        ? XtreamLogin.fromServer(c.expand(s.location))
        : null;
  }

  /// Una registrazione finita, da guardare.
  static ChannelNode asChannel(ServerRecording r) {
    final title = r.title.replaceAll(RegExp(r'[\x00-\x1f]+'), ' ');
    final seconds = r.stop.difference(r.start).inSeconds;
    return LibraryBuilder(const LibraryRules())
        .build([
          LoadedPlaylist(
            const PlaylistSource(
              id: 'registrazioni-server',
              name: 'Registrazioni del server',
              kind: SourceKind.file,
              location: '',
            ),
            M3uDocument.parseString(
              '#EXTM3U\n#EXTINF:${seconds < 1 ? 1 : seconds},$title\n'
              '${r.url}\n',
            ),
          ),
        ])
        .root
        .allChannels
        .first;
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
    var admin = ServerAdmin(target.base, token.trim());
    await admin.recordings();
    final source = backend.latest?.sources
        .where((s) => s.id == target.sourceId)
        .firstOrNull;
    final login = source == null ? null : await _login(source);
    if (login != null) {
      // Un server vecchio non lo conosce: si tiene quello scritto.
      final control = await ServerLink.askControl(
        target.base,
        admin.token,
        login.password,
      );
      if (control != null) admin = ServerAdmin(target.base, control);
    }
    await _remember(target.sourceId, admin);
    return admin;
  }

  Future<void> _remember(String sourceId, ServerAdmin admin) =>
      backend.credentials.write(
        AppServices.serverCredentialKey(sourceId),
        SourceCredentials(
          token: admin.token,
          values: {'base': '${admin.base}'},
        ),
      );

  /// Permesso arrivato già collegando il server.
  Future<void> remember(String sourceId, Uri base, String control) =>
      _remember(sourceId, ServerAdmin(base, control));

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
