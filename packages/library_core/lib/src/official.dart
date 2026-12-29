// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Canali che stanno su YouTube o Twitch.
///
/// I due servizi li fanno vedere fuori dai loro siti **solo** col loro
/// lettore, con la pubblicità e i comandi che vogliono loro. Qui si riconosce
/// il link e basta: Palinsestra non estrae mai il flusso.
library;

enum OfficialService {
  youtube(
    'YouTube',
    'https://www.youtube.com/t/terms',
    'https://policies.google.com/privacy',
    (200, 200),
  ),
  twitch(
    'Twitch',
    'https://www.twitch.tv/p/legal/terms-of-service/',
    'https://www.twitch.tv/p/legal/privacy-notice/',
    (400, 300),
  );

  const OfficialService(this.label, this.terms, this.privacy, this.smallest);

  final String label;
  final String terms;
  final String privacy;

  /// Larghezza e altezza minime che il servizio chiede per il suo lettore.
  final (int, int) smallest;
}

enum OfficialKind {
  /// Un video, anche in diretta (YouTube) o registrato (Twitch).
  video,

  /// La diretta di un canale, qualunque sia il video di oggi.
  live,

  /// Si vede solo sul sito o nell'app del servizio.
  page,
}

final class OfficialVideo {
  const OfficialVideo._(this.service, this.kind, this.id, this.page);

  final OfficialService service;
  final OfficialKind kind;

  /// Identificativo per il lettore ufficiale (vuoto con [OfficialKind.page]).
  final String id;

  /// Pagina ufficiale, da aprire nel browser o nell'app del servizio.
  final Uri page;

  /// Il lettore ufficiale lo sa aprire dentro un'altra pagina.
  bool get embeddable => kind != OfficialKind.page;

  /// Per il lettore ufficiale nella pagina locale.
  Map<String, Object?> toJson() => {
    'service': service.name,
    'kind': kind.name,
    'video': id,
  };

  /// Per chi apre l'app o la pagina ufficiale (interfaccia delle TV).
  Map<String, Object?> toLink() => {
    'service': service.label,
    'url': '$page',
    if (service == OfficialService.youtube && kind == OfficialKind.video)
      'video': id,
  };

  /// Riconosce [url]: indirizzi dei due siti e link `plugin://` dei loro
  /// componenti di Kodi. `null` = non è di YouTube né di Twitch.
  static OfficialVideo? of(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final Map<String, String> query;
    final List<String> path;
    try {
      query = uri.queryParameters;
      path = [
        for (final s in uri.pathSegments)
          if (s.isNotEmpty) s,
      ];
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    final host = uri.host.toLowerCase();
    if (uri.isScheme('plugin')) {
      return switch (host) {
        'plugin.video.youtube' => _youtubePlugin(path, query),
        'plugin.video.twitch' => _twitchPlugin(path, query),
        _ => null,
      };
    }
    if (!uri.isScheme('https') && !uri.isScheme('http')) return null;
    return switch (host) {
      'youtu.be' => _video(path.firstOrNull),
      'youtube.com' ||
      'www.youtube.com' ||
      'm.youtube.com' ||
      'youtube-nocookie.com' ||
      'www.youtube-nocookie.com' => _youtube(path, query),
      'twitch.tv' ||
      'www.twitch.tv' ||
      'm.twitch.tv' ||
      'go.twitch.tv' => _twitch(path),
      'player.twitch.tv' => _twitchPlayer(query),
      'clips.twitch.tv' => _clip(
        path.firstOrNull == 'embed' ? query['clip'] : path.firstOrNull,
      ),
      _ => null,
    };
  }

  static final _videoId = RegExp(r'^[\w-]{6,20}$');
  static final _channelId = RegExp(r'^UC[\w-]{10,30}$');
  static final _login = RegExp(r'^\w{2,25}$');
  static final _digits = RegExp(r'^\d+$');
  static final _slug = RegExp(r'^[\w-]{3,120}$');

  static OfficialVideo? _video(String? id) =>
      id == null || !_videoId.hasMatch(id)
      ? null
      : OfficialVideo._(
          OfficialService.youtube,
          OfficialKind.video,
          id,
          Uri.https('www.youtube.com', '/watch', {'v': id}),
        );

  static OfficialVideo? _youtubeLive(String? id) =>
      id == null || !_channelId.hasMatch(id)
      ? null
      : OfficialVideo._(
          OfficialService.youtube,
          OfficialKind.live,
          id,
          Uri.https('www.youtube.com', '/channel/$id/live'),
        );

  static OfficialVideo? _youtube(List<String> path, Map<String, String> query) {
    final second = path.length > 1 ? path[1] : null;
    switch (path.firstOrNull) {
      case 'watch':
        return _video(query['v']);
      case 'embed' when second == 'live_stream':
        return _youtubeLive(query['channel']);
      case 'embed' || 'live' || 'shorts' || 'v':
        return _video(second);
      case 'channel':
        return _youtubeLive(second);
      // Il lettore ufficiale vuole l'identificativo del canale, che dal nome
      // non si ricava: resta la pagina.
      case 'c' || 'user' when second != null:
        return _youtubePage('/${path.first}/$second/live');
      case final name? when name.length > 1 && name.startsWith('@'):
        return _youtubePage('/$name/live');
    }
    return null;
  }

  static OfficialVideo _youtubePage(String path) => OfficialVideo._(
    OfficialService.youtube,
    OfficialKind.page,
    '',
    Uri.https('www.youtube.com', path),
  );

  static OfficialVideo? _youtubePlugin(
    List<String> path,
    Map<String, String> query,
  ) =>
      _video(query['video_id'] ?? query['videoid']) ??
      _youtubeLive(
        query['channel_id'] ??
            (path.firstOrNull == 'channel' && path.length > 1 ? path[1] : null),
      );

  /// Pagine di twitch.tv che non sono canali.
  static const _notChannels = {
    'directory',
    'downloads',
    'jobs',
    'login',
    'p',
    'search',
    'settings',
    'signup',
    'store',
    'subscriptions',
    'turbo',
    'videos',
    'wallet',
  };

  static OfficialVideo? _twitchLive(String? name) {
    final n = name?.toLowerCase();
    return n == null || !_login.hasMatch(n) || _notChannels.contains(n)
        ? null
        : OfficialVideo._(
            OfficialService.twitch,
            OfficialKind.live,
            n,
            Uri.https('www.twitch.tv', '/$n'),
          );
  }

  static OfficialVideo? _twitchVideo(String? id) {
    final n = id == null || !id.startsWith('v') ? id : id.substring(1);
    return n == null || !_digits.hasMatch(n)
        ? null
        : OfficialVideo._(
            OfficialService.twitch,
            OfficialKind.video,
            n,
            Uri.https('www.twitch.tv', '/videos/$n'),
          );
  }

  static OfficialVideo? _clip(String? slug) =>
      slug == null || !_slug.hasMatch(slug)
      ? null
      : OfficialVideo._(
          OfficialService.twitch,
          OfficialKind.page,
          '',
          Uri.https('clips.twitch.tv', '/$slug'),
        );

  static OfficialVideo? _twitch(List<String> path) => switch (path) {
    ['videos', final id, ...] => _twitchVideo(id),
    [_, 'clip', final slug, ...] => _clip(slug),
    [final name, ...] => _twitchLive(name),
    _ => null,
  };

  static OfficialVideo? _twitchPlayer(Map<String, String> query) =>
      _twitchLive(query['channel']) ?? _twitchVideo(query['video']);

  static OfficialVideo? _twitchPlugin(
    List<String> path,
    Map<String, String> query,
  ) =>
      _twitchLive(
        query['channel_name'] ??
            (path.firstOrNull == 'playLive' && path.length > 1
                ? path[1]
                : null),
      ) ??
      _twitchVideo(query['video_id']);

  @override
  String toString() => '$page';
}
