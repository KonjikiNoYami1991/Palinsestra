// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'duplicates.dart' show streamUrlKey;
import 'health.dart';
import 'model.dart';
import 'normalize.dart';

/// Qualità dichiarata nel nome della voce (non misurata: per quella serve
/// il lettore).
enum StreamQuality {
  uhd('4K/UHD'),
  fhd('Full HD'),
  hd('HD'),
  sd('SD'),
  unknown('Non indicata');

  const StreamQuality(this.label);
  final String label;

  /// Qualità indicata nel nome (`Rai 1 FHD`, `Film (2160p)`, `ᴴᴰ`…). Vince
  /// il marcatore più alto: `HD 4K` è 4K.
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

/// Che cosa sembra la voce, dall'indirizzo e dagli attributi.
enum StreamKind {
  live('Dirette'),
  movie('Film'),
  series('Serie'),
  radio('Radio');

  const StreamKind(this.label);
  final String label;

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
    // Percorsi tipici dei pannelli (`/movie/utente/password/1.mkv`).
    if (path.startsWith('/series/')) return series;
    if (path.startsWith('/movie/') || _videoFile.hasMatch(path)) return movie;
    return live;
  }
}

/// Protocollo dell'indirizzo.
enum StreamProtocol {
  https('HTTPS'),
  http('HTTP'),
  plugin('Kodi (plugin://)'),
  other('Altro (RTMP, UDP, RTSP…)');

  const StreamProtocol(this.label);
  final String label;

  static StreamProtocol of(M3uEntry e) {
    final u = e.streamUrl.toLowerCase();
    if (u.startsWith('https://')) return https;
    if (u.startsWith('http://')) return http;
    if (u.startsWith('plugin://')) return plugin;
    return other;
  }
}

/// Voci di un gruppo della playlist originale.
final class GroupStat {
  const GroupStat(this.name, this.total, this.visible);

  /// Nome del gruppo com'è nella playlist (`null` = senza gruppo).
  final String? name;
  final int total;

  /// Quante sono in libreria (le altre sono escluse dalle tue scelte).
  final int visible;

  @override
  String toString() => 'GroupStat($name, $visible/$total)';
}

/// Statistiche di una playlist: tutto si conta sull'originale, insieme a
/// quante voci sono visibili dopo le tue scelte.
///
/// Non contiene indirizzi né credenziali: solo numeri e nomi di gruppo.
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

  /// Gruppi dal più grande; a parità, nell'ordine della playlist.
  final List<GroupStat> groups;

  final Map<StreamQuality, int> quality;
  final Map<StreamKind, int> kinds;
  final Map<StreamProtocol, int> protocols;

  final int withTvgId;
  final int withLogo;
  final int withChannelNumber;

  /// Con archivio (catch-up) dichiarato, nella voce o nell'intestazione.
  final int withCatchup;

  /// Con User-Agent, Referer o altre intestazioni proprie.
  final int withHeaders;

  /// Con licenza DRM dichiarata (`inputstream.adaptive.license_*`): servirà
  /// un lettore che la gestisca in modo legittimo.
  final int withDrm;

  /// Voci il cui indirizzo è già comparso prima nella stessa playlist.
  final int repeatedUrls;

  /// Server diversi (solo il numero: i nomi restano privati).
  final int servers;

  /// Ultimi controlli di salute per stato (vuoto se mai fatti).
  final Map<HealthStatus, int> health;

  /// Frazione (0–1) di [n] sul totale.
  double share(int n) => total == 0 ? 0 : n / total;

  /// Calcola le statistiche di [doc] della sorgente [sourceId].
  /// [visible] sono le voci rimaste in libreria (`null` = tutte);
  /// [health] gli ultimi esiti dei controlli.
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
    final groups = <String?, List<int>>{}; // [totale, visibili]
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
      if (e.kodiProps.keys.any(
        (k) => k.toLowerCase().startsWith('inputstream.adaptive.license'),
      )) {
        drm++;
      }
      if (streamUrlKey(e.streamUrl) case final u?) {
        if (!urls.add(u)) repeated++;
        // plugin:// è un componente di Kodi, non un server.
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
    // List.sort non garantisce l'ordine a parità: indice esplicito.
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
