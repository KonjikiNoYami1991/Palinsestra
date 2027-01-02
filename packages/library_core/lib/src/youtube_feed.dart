// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

import 'official.dart';

/// A YouTube channel chosen by the user, as a playlist: its live stream and its
/// latest videos, which open with the official player.
///
/// Everything comes from the feed YouTube publishes for every channel, the one
/// of its push notifications
/// (https://developers.google.com/youtube/v3/guides/push_notifications): no
/// page of YouTube is read, no account and no key. `tv/webos/service/youtube.js`
/// is the same for the LG TV: the two versions must be kept equal.
final class YoutubeChannel {
  const YoutubeChannel(this.id, this.title, this.videos);

  /// `UC…`.
  final String id;
  final String title;
  final List<({String id, String title, String? picture})> videos;

  /// Only the tests change it.
  static Uri feed = Uri.https('www.youtube.com', '/feeds/videos.xml');

  /// How often it is worth asking again: videos arrive during the day.
  static const refresh = Duration(hours: 1);

  static const _hosts = {
    'youtu.be',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
  };

  /// An address of YouTube is never a file to download: it is a channel.
  static bool isLink(String link) {
    final uri = Uri.tryParse(link.trim());
    return uri != null &&
        (uri.isScheme('https') || uri.isScheme('http')) &&
        _hosts.contains(uri.host.toLowerCase());
  }

  /// The link to keep: it always leads to the same channel, whatever its name.
  String get link => 'https://www.youtube.com/channel/$id';

  /// Reads the channel [link] leads to. Throws [YoutubeException] with the
  /// reason. [name] is what the user calls it: a link with only a name is
  /// accepted if the channel found is called like the link or like that.
  static Future<YoutubeChannel> read(
    String link, {
    String name = '',
    HttpClient? client,
  }) async {
    final uri = Uri.parse(link.trim());
    final official = OfficialVideo.of(link);
    final given =
        uri.queryParameters['channel_id'] ??
        (official?.kind == OfficialKind.live ? official!.id : null);
    final user = official?.user ?? official?.name;
    final id = given != null && _id.hasMatch(given) ? given : null;
    if (id == null && (user == null || !_user.hasMatch(user))) {
      throw YoutubeException(_wanted());
    }
    final http = client ?? NetworkOptions.client();
    try {
      final req = await http.getUrl(
        feed.replace(
          queryParameters: id != null ? {'channel_id': id} : {'user': user},
        ),
      );
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw YoutubeException(
          res.statusCode != HttpStatus.notFound
              ? tr(
                  'YouTube does not answer (HTTP ${res.statusCode}): try again shortly',
                  'YouTube non risponde (HTTP ${res.statusCode}): riprova tra poco',
                )
              : id == null
              ? _wanted()
              : tr(
                  'YouTube does not know this channel',
                  'YouTube non conosce questo canale',
                ),
        );
      }
      final channel = parse(
        await res
            .transform(const Utf8Decoder(allowMalformed: true))
            .timeout(const Duration(seconds: 20))
            .join(),
      );
      if (channel == null) {
        throw YoutubeException(
          tr(
            'YouTube does not say what is on this channel',
            'YouTube non dice che cosa c\'è su questo canale',
          ),
        );
      }
      if (official?.name case final n?
          when id == null && !sameChannel(channel.title, [n, name])) {
        throw YoutubeException(_wanted());
      }
      return channel;
    } finally {
      if (client == null) http.close(force: true);
    }
  }

  static String _wanted() => tr(
    'The link with the channel\'s code is needed: youtube.com/channel/UC…. '
        'On the channel\'s page open its description, then “Share channel” and '
        '“Copy channel ID”',
    'Serve il link col codice del canale: youtube.com/channel/UC…. Nella '
        'pagina del canale apri la descrizione, poi «Condividi canale» e '
        '«Copia ID canale»',
  );

  static final _id = RegExp(r'^UC[\w-]{22}$');
  static final _user = RegExp(r'^[\w.-]{1,60}$');
  static final _channelId = RegExp(
    r'<yt:channelId>(?:UC)?([\w-]{22})</yt:channelId>',
  );
  static final _title = RegExp('<title>([^<]*)</title>');
  static final _video = RegExp(r'<yt:videoId>([\w-]{6,20})</yt:videoId>');
  static final _picture = RegExp('<media:thumbnail [^>]*?url="([^"]+)"');

  /// `null` if [xml] is not the feed of a channel.
  static YoutubeChannel? parse(String xml) {
    final [head, ...entries] = xml.split('<entry>');
    final id = _channelId.firstMatch(head), title = _title.firstMatch(head);
    if (id == null || title == null) return null;
    return YoutubeChannel('UC${id[1]}', text(title[1]!), [
      for (final e in entries)
        if (_video.firstMatch(e) case final v?)
          (
            id: v[1]!,
            title: text(_title.firstMatch(e)?[1] ?? ''),
            picture: switch (_picture.firstMatch(e)?[1]) {
              final p? when p.startsWith('https://') => text(p),
              _ => null,
            },
          ),
    ]);
  }

  /// Text of the feed, on one line.
  static String text(String xml) => xml
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp('&(#39|apos);'), "'")
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ')
      .trim();

  static String _plain(String text) => text.toLowerCase().replaceAll(
    RegExp(r'[^\p{L}\p{N}]+', unicode: true),
    '',
  );

  /// [title] of the channel, or one of its parts ("9 канал | Channel 9"), is
  /// one of [names].
  static bool sameChannel(String title, List<String> names) {
    final wanted = names.map(_plain).where((n) => n.isNotEmpty).toSet();
    return [
      title,
      ...title.split(RegExp(r'[/|]|\s[-–]\s')),
    ].any((t) => wanted.contains(_plain(t)));
  }

  /// The live stream first, which has the same address whatever is on today,
  /// then the videos, the latest first.
  String toM3u() {
    final group = title.replaceAll('"', "'");
    final out = StringBuffer('#EXTM3U\n')
      ..write('#EXTINF:-1 group-title="$group",$title · LIVE\n$link/live\n');
    for (final v in videos) {
      final logo = v.picture == null ? '' : ' tvg-logo="${v.picture}"';
      out.write(
        '#EXTINF:-1$logo group-title="$group",${v.title.isEmpty ? v.id : v.title}\n'
        'https://www.youtube.com/watch?v=${v.id}\n',
      );
    }
    return out.toString();
  }
}

/// Reason already in words, to be shown as it is.
final class YoutubeException implements Exception {
  const YoutubeException(this.message);

  final String message;

  @override
  String toString() => message;
}
