// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Channels that live on YouTube or Twitch.
///
/// The two services let them be seen outside their own sites **only** with
/// their own player, with the ads and controls they want. Here the link is
/// recognised and nothing more: Palinsestra never extracts the stream.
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

  /// Minimum width and height the service asks for its player.
  final (int, int) smallest;
}

enum OfficialKind {
  /// A video, live (YouTube) or recorded (Twitch).
  video,

  /// A channel's live stream, whatever today's video is.
  live,

  /// It can only be seen on the service's site or app.
  page,
}

final class OfficialVideo {
  const OfficialVideo._(
    this.service,
    this.kind,
    this.id,
    this.page, {
    this.user,
    this.name,
    this.clip,
  });

  final OfficialService service;
  final OfficialKind kind;

  /// Identifier for the official player (empty with [OfficialKind.page]).
  final String id;

  /// Official page, to be opened in the browser or in the service's app.
  final Uri page;

  /// The official player knows how to open it inside another page.
  bool get embeddable => kind != OfficialKind.page;

  /// For the official player in the local page.
  Map<String, Object?> toJson() => {
    'service': service.name,
    'kind': kind.name,
    'video': id,
  };

  /// For whoever opens the official app or page (TV interfaces).
  Map<String, Object?> toLink() => {
    'service': service.label,
    'url': '$page',
    if (service == OfficialService.youtube && kind == OfficialKind.video)
      'video': id,
    // For a page that can hold the official player.
    if (embeddable) 'embed': {'kind': kind.name, 'id': id},
    if (clip != null) 'embed': {'kind': 'clip', 'id': clip},
    'user': ?user,
    'name': ?name,
  };

  /// Old YouTube user name: the service tells which channel it is.
  final String? user;

  /// YouTube name that may belong to somebody else among the old user names
  /// (`@name`, `/c/<name>`): what is found has to be checked.
  final String? name;

  /// Twitch clip: it has a player of its own, without controls from outside.
  final String? clip;

  /// Recognises [url]: addresses of the two sites and `plugin://` links of
  /// their Kodi add-ons. `null` = it is neither YouTube nor Twitch.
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
      // The official player wants the channel's identifier: whoever opens it
      // looks for it, and without it the page remains.
      case 'c' when second != null:
        return _youtubePage('/c/$second/live', name: second);
      case 'user' when second != null:
        return _youtubePage('/user/$second/live', user: second);
      case final name? when name.length > 1 && name.startsWith('@'):
        return _youtubePage('/$name/live', name: name.substring(1));
      // The short form of `/c/<name>`.
      case final name?
          when second == 'live' &&
              path.length == 2 &&
              !_notNames.contains(name):
        return _youtubePage('/$name/live', name: name);
    }
    return null;
  }

  /// Pages of youtube.com that are not names of channels.
  static const _notNames = {
    'api',
    'feed',
    'feeds',
    'gaming',
    'hashtag',
    'playlist',
    'results',
    't',
  };

  static OfficialVideo _youtubePage(
    String path, {
    String? user,
    String? name,
  }) => OfficialVideo._(
    OfficialService.youtube,
    OfficialKind.page,
    '',
    Uri.https('www.youtube.com', path),
    user: user,
    name: name,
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

  /// Pages of twitch.tv that are not channels.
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
          clip: slug,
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
