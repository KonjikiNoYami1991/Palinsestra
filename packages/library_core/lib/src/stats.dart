// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'drm.dart';
import 'duplicates.dart' show streamUrlKey;
import 'health.dart';
import 'model.dart';
import 'normalize.dart';

/// Quality declared in the entry's name (not measured: that takes the player).
enum StreamQuality {
  uhd('4K/UHD'),
  fhd('Full HD'),
  hd('HD'),
  sd('SD'),
  unknown(null);

  const StreamQuality(this._label);
  final String? _label;
  String get label => _label ?? tr('Not stated', 'Non indicata');

  /// Quality given in the name (`Rai 1 FHD`, `Film (2160p)`, `ᴴᴰ`…). The
  /// highest marker wins: `HD 4K` is 4K.
  static StreamQuality of(
    String name, {
    NameNormalizer normalizer = const NameNormalizer(),
  }) {
    var best = unknown;
    for (final w in normalizer.words(name)) {
      final q = _words[w];
      if (q != null && q.index < best.index) best = q;
    }
    return best;
  }

  static const _words = {
    '4k': uhd, '8k': uhd, 'uhd': uhd, '2160p': uhd, '2160': uhd, //
    'fhd': fhd, '1080p': fhd, '1080i': fhd, '1080': fhd,
    'hd': hd, '720p': hd, '720': hd, 'qhd': hd, 'hq': hd,
    'sd': sd, '576p': sd, '576i': sd, '480p': sd, 'lq': sd,
  };
}

/// What the entry looks like, from its address and attributes.
enum StreamKind {
  live(('Live', 'Dirette')),
  movie(('Film', 'Film')),
  series(('Series', 'Serie')),
  radio(('Radio', 'Radio'));

  const StreamKind(this._label);
  final (String, String) _label;
  String get label => trPair(_label);

  static final _videoFile = RegExp(
    r'\.(mp4|mkv|avi|mov|m4v|wmv|webm)$',
    caseSensitive: false,
  );

  static StreamKind of(M3uEntry e) {
    final isRadio = e.attribute('radio')?.toLowerCase();
    if (isRadio == 'true' || isRadio == '1') return StreamKind.radio;
    final type = e.attribute('tvg-type')?.toLowerCase();
    if (type == 'movie' || type == 'movies' || type == 'vod') return movie;
    if (type == 'series' || type == 'serie') return series;
    final uri = Uri.tryParse(e.streamUrl);
    final path = uri?.path.toLowerCase() ?? '';
    // Typical paths of the panels (`/movie/user/password/1.mkv`).
    if (path.startsWith('/series/')) return series;
    if (path.startsWith('/movie/') || _videoFile.hasMatch(path)) return movie;
    return live;
  }
}

/// Protocol of the address.
enum StreamProtocol {
  https(('HTTPS', 'HTTPS')),
  http(('HTTP', 'HTTP')),
  plugin(('Kodi (plugin://)', 'Kodi (plugin://)')),
  other(('Other (RTMP, UDP, RTSP…)', 'Altro (RTMP, UDP, RTSP…)'));

  const StreamProtocol(this._label);
  final (String, String) _label;
  String get label => trPair(_label);

  static StreamProtocol of(M3uEntry e) {
    final u = e.streamUrl.toLowerCase();
    if (u.startsWith('https://')) return https;
    if (u.startsWith('http://')) return http;
    if (u.startsWith('plugin://')) return plugin;
    return other;
  }
}

/// Entries of a group of the original playlist.
final class GroupStat {
  const GroupStat(this.name, this.total, this.visible);

  /// Name of the group as it is in the playlist (`null` = no group).
  final String? name;
  final int total;

  /// How many are in the library (the others are excluded by your choices).
  final int visible;

  @override
  String toString() => 'GroupStat($name, $visible/$total)';
}

/// Statistics of a playlist: everything is counted on the original, together
/// with how many entries are visible after your choices.
///
/// It contains neither addresses nor credentials: only numbers and group names.
final class PlaylistStats {
  const PlaylistStats({
    required this.total,
    required this.visible,
    required this.groups,
    required this.quality,
    required this.kinds,
    required this.protocols,
    required this.withTvgId,
    required this.withLogo,
    required this.withChannelNumber,
    required this.withCatchup,
    required this.withHeaders,
    required this.withDrm,
    required this.repeatedUrls,
    required this.servers,
    required this.health,
  });

  final int total;
  final int visible;
  int get hidden => total - visible;

  /// Groups from the largest; on a tie, in playlist order.
  final List<GroupStat> groups;

  final Map<StreamQuality, int> quality;
  final Map<StreamKind, int> kinds;
  final Map<StreamProtocol, int> protocols;

  final int withTvgId;
  final int withLogo;
  final int withChannelNumber;

  /// With a declared archive (catch-up), in the entry or in the header.
  final int withCatchup;

  /// With their own User-Agent, Referer or other headers.
  final int withHeaders;

  /// With a declared DRM licence (`inputstream.adaptive.license_*`): it will
  /// take a player that handles it legitimately.
  final int withDrm;

  /// Entries whose address already appeared earlier in the same playlist.
  final int repeatedUrls;

  /// Different servers (only the number: the names stay private).
  final int servers;

  /// Last health checks by state (empty if never done).
  final Map<HealthStatus, int> health;

  /// Fraction (0–1) of [n] over the total.
  double share(int n) => total == 0 ? 0 : n / total;

  /// Computes the statistics of [doc] of source [sourceId]. [visible] are the
  /// entries left in the library (`null` = all); [health] the last check
  /// results.
  static PlaylistStats of(
    String sourceId,
    M3uDocument doc, {
    Set<VariantKey>? visible,
    Map<VariantKey, HealthRecord> health = const {},
    NameNormalizer normalizer = const NameNormalizer(),
  }) {
    final headerCatchup = doc.headerAttributes.keys.any(
      (k) => k.toLowerCase() == 'catchup',
    );
    final ordinals = <String, int>{};
    final groups = <String?, List<int>>{}; // [total, visible]
    final quality = <StreamQuality, int>{};
    final kinds = <StreamKind, int>{};
    final protocols = <StreamProtocol, int>{};
    final urls = <String>{};
    final hosts = <String>{};
    var total = 0, shown = 0, tvg = 0, logo = 0, chno = 0, catchup = 0;
    var headers = 0, drm = 0, repeated = 0;
    final healthOut = <HealthStatus, int>{};

    for (final e in doc.entries) {
      total++;
      final title = e.title;
      final key = VariantKey(
        sourceId,
        title,
        ordinals[title] = (ordinals[title] ?? -1) + 1,
      );
      final isVisible = visible == null || visible.contains(key);
      if (isVisible) shown++;
      final g = groups.putIfAbsent(e.group, () => [0, 0]);
      g[0]++;
      if (isVisible) g[1]++;

      final q = StreamQuality.of(
        '$title ${e.tvgName ?? ''}',
        normalizer: normalizer,
      );
      quality[q] = (quality[q] ?? 0) + 1;
      final k = StreamKind.of(e);
      kinds[k] = (kinds[k] ?? 0) + 1;
      final p = StreamProtocol.of(e);
      protocols[p] = (protocols[p] ?? 0) + 1;

      if (e.tvgId != null) tvg++;
      if (e.tvgLogo != null) logo++;
      if (e.tvgChno != null) chno++;
      if (e.attribute('catchup') != null ||
          e.attribute('catchup-source') != null ||
          e.attribute('tvg-rec') != null ||
          headerCatchup) {
        catchup++;
      }
      if (e.httpHeaders.isNotEmpty) headers++;
      if (drmOf(e) != null) {
        drm++;
      }
      if (streamUrlKey(e.streamUrl) case final u?) {
        if (!urls.add(u)) repeated++;
        // plugin:// is a Kodi add-on, not a server.
        if (p == StreamProtocol.http || p == StreamProtocol.https) {
          final host = Uri.tryParse(u)?.host;
          if (host != null && host.isNotEmpty) hosts.add(host);
        }
      }
      if (health[key] case final h?) {
        healthOut[h.result.status] = (healthOut[h.result.status] ?? 0) + 1;
      }
    }

    final groupList = [
      for (final MapEntry(:key, :value) in groups.entries)
        GroupStat(key, value[0], value[1]),
    ];
    // List.sort does not guarantee the order on ties: explicit index.
    final index = {for (var i = 0; i < groupList.length; i++) groupList[i]: i};
    groupList.sort((a, b) {
      final c = b.total.compareTo(a.total);
      return c != 0 ? c : index[a]!.compareTo(index[b]!);
    });

    return PlaylistStats(
      total: total,
      visible: shown,
      groups: groupList,
      quality: quality,
      kinds: kinds,
      protocols: protocols,
      withTvgId: tvg,
      withLogo: logo,
      withChannelNumber: chno,
      withCatchup: catchup,
      withHeaders: headers,
      withDrm: drm,
      repeatedUrls: repeated,
      servers: hosts.length,
      health: healthOut,
    );
  }
}
