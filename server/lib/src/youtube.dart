// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

/// From an old user name (`youtube.com/user/<name>`) to the channel's
/// identifier, the only one the official player accepts.
///
/// It reads the feed YouTube publishes for news readers, once per name and only
/// when someone opens the channel. `@name` and `/c/<name>` have no feed of their
/// own: guessing could open another channel, so they stay on their page.
final class YoutubeUsers {
  YoutubeUsers({Uri? feed})
    : _feed = feed ?? Uri.https('www.youtube.com', '/feeds/videos.xml');

  final Uri _feed;
  final _known = <String, String>{};

  static final name = RegExp(r'^[\w.-]{1,60}$');
  static final _id = RegExp(r'<yt:channelId>(?:UC)?([\w-]{22})</');

  /// `null` if YouTube does not know [user] or does not answer.
  Future<String?> channelOf(String user) async {
    final key = user.toLowerCase();
    if (_known[key] case final id?) return id;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(
        _feed.replace(queryParameters: {'user': user}),
      );
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != HttpStatus.ok) return null;
      // The identifier is in the first lines: the videos are not needed.
      var text = '';
      await for (final part
          in res
              .transform(const Utf8Decoder(allowMalformed: true))
              .timeout(const Duration(seconds: 10))) {
        text += part;
        if (_id.firstMatch(text) case final m?) {
          if (_known.length >= 500) _known.remove(_known.keys.first);
          return _known[key] = 'UC${m[1]}';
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
