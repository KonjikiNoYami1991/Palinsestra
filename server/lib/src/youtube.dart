// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

/// From a name in a YouTube link to the channel's identifier, the only one the
/// official player accepts. Same rules as `tv/webos/service/youtube.js`.
///
/// It reads the feed YouTube publishes for news readers, once per name and only
/// when someone opens the channel. The feed knows only the old user names: in
/// `/user/<name>` that is what the link says, but `@name` and `/c/<name>` may
/// belong to somebody else, so [channelNamed] also wants the channel found to
/// be called like the link or like the entry of the list.
final class YoutubeUsers {
  YoutubeUsers({Uri? feed})
    : _feed = feed ?? Uri.https('www.youtube.com', '/feeds/videos.xml');

  final Uri _feed;
  final _known = <String, ({String id, String title})>{};

  static final name = RegExp(r'^[\w.-]{1,60}$');
  static final _id = RegExp(r'<yt:channelId>(?:UC)?([\w-]{22})</');
  static final _title = RegExp('<title>([^<]*)<');

  /// `null` if YouTube does not know [user] or does not answer.
  Future<String?> channelOf(String user) async => (await _look(user))?.id;

  /// `null` also if it is not certain that the channel is the right one.
  Future<String?> channelNamed(String link, String entry) async {
    final found = await _look(link);
    return found != null && sameChannel(found.title, [link, entry])
        ? found.id
        : null;
  }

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

  static String _text(String xml) => xml
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp('&(#39|apos);'), "'")
      .replaceAll('&amp;', '&');

  Future<({String id, String title})?> _look(String user) async {
    if (!name.hasMatch(user)) return null;
    final key = user.toLowerCase();
    if (_known[key] case final found?) return found;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(
        _feed.replace(queryParameters: {'user': user}),
      );
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != HttpStatus.ok) return null;
      // Both are in the first lines: the videos are not needed.
      var text = '';
      await for (final part
          in res
              .transform(const Utf8Decoder(allowMalformed: true))
              .timeout(const Duration(seconds: 10))) {
        text += part;
        if ((_id.firstMatch(text), _title.firstMatch(text)) case (
          final id?,
          final title?,
        )) {
          if (_known.length >= 500) _known.remove(_known.keys.first);
          return _known[key] = (id: 'UC${id[1]}', title: _text(title[1]!));
        }
        if (text.length > 100000) break;
      }
    } on Exception {
      // No network: the page offers to open YouTube.
    } finally {
      client.close(force: true);
    }
    return null;
  }
}
