// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart' show M3uDocument;
import 'package:storage_core/language.dart';

import 'local_recorder.dart' show recordedFrom;

/// App channel that comes from a Palinsestra Server.
typedef ServerChannel = ({Uri base, String channelId, String sourceId});

/// A linked server, with the players' token.
typedef ConnectedServer = ({ServerChannel target, String name, String token});

/// End of a programme, even if the guide does not say it.
DateTime programmeEnd(EpgProgramme p) =>
    p.stop ?? p.start.add(EpgStore.fallbackDuration);

/// Records programmes on the server the channel comes from.
///
/// The players' token is enough for watching; recording takes another one,
/// which the server gives to whoever has the administration token: it is asked
/// for when linking the server, or the first time something is recorded. Only
/// the recording one stays in the keychain, tied to the address it was given
/// for.
final class ServerRecorder {
  const ServerRecorder(this.backend);

  final Backend backend;

  /// The channel's server (`null` if it does not come from a server). Only the
  /// **same** channel counts: the preferred variant and those of safe failover.
  static ServerChannel? channelOf(ChannelNode channel) {
    final first = channel.primary;
    for (final v in [first, ...channel.failoverCandidates(first)]) {
      if (ServerAdmin.parseStream(v.entry.streamUrl) case final s?) {
        return (base: s.base, channelId: s.channelId, sourceId: v.source.id);
      }
    }
    return null;
  }

  /// Servers linked and on. Not all playlists with that shape come from a
  /// Palinsestra server: their channels tell.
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

  static const recordingSource = 'registrazioni-server';

  /// So two recordings with the same title are not the same "channel": going
  /// from one to the other must ask for the PIN again.
  static String keyOf(String id) =>
      'recording-${id.replaceAll(RegExp('[^A-Za-z0-9._-]'), '_')}';

  /// A finished recording, to watch; [from] is its channel, if it is in the
  /// playlists.
  static ChannelNode asChannel(ServerRecording r, {ChannelNode? from}) {
    final title = r.title.replaceAll(RegExp(r'[\x00-\x1f]+'), ' ');
    final seconds = r.stop.difference(r.start).inSeconds;
    final node = const LibraryBuilder(LibraryRules())
        .build([
          LoadedPlaylist(
            PlaylistSource(
              id: recordingSource,
              name: tr('Recordings of the server', 'Registrazioni del server'),
              kind: SourceKind.file,
              location: '',
            ),
            M3uDocument.parseString(
              '#EXTM3U\n#EXTINF:${seconds < 1 ? 1 : seconds} '
              'tvg-id="${keyOf(r.id)}",$title\n'
              '${r.url}\n',
            ),
          ),
        ])
        .root
        .allChannels
        .first;
    recordedFrom[node] = from?.key;
    return node;
  }

  /// Access already authorised (`null`: the token must be asked for).
  Future<ServerAdmin?> accessTo(ServerChannel target) async {
    // The same server can come from several playlists (derived ones too).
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

  /// Tries [token] and, if the server accepts it, saves it. Throws
  /// [ServerLinkException].
  Future<ServerAdmin> authorize(ServerChannel target, String token) async {
    var admin = ServerAdmin(target.base, token.trim());
    await admin.recordings();
    final source = backend.latest?.sources
        .where((s) => s.id == target.sourceId)
        .firstOrNull;
    final login = source == null ? null : await _login(source);
    if (login != null) {
      // An old server does not know it: the typed one is kept.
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

  /// Permission that already came when linking the server.
  Future<void> remember(String sourceId, Uri base, String control) =>
      _remember(sourceId, ServerAdmin(base, control));

  /// The recording, scheduled or in progress, of exactly [p].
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
      // If the programme was already on air, the start is that of the command.
      final sameStart =
          r.start.difference(p.start).abs() <= close ||
          (r.start.isAfter(p.start) && r.start.isBefore(programmeEnd(p)));
      if (sameStart && r.stop.difference(programmeEnd(p)).abs() <= close) {
        return r;
      }
    }
    return null;
  }

  /// Records [p]: from the start, or from now if it is already on air.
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
