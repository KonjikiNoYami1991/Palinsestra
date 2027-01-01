// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

String? _of(String url) {
  final v = OfficialVideo.of(url);
  return v == null ? null : '${v.service.name} ${v.kind.name} ${v.id}'.trim();
}

void main() {
  test('for a page: what the official player can open, or the user name', () {
    Map<String, Object?> link(String url) => OfficialVideo.of(url)!.toLink();
    expect(link('https://www.twitch.tv/prova')['embed'], {
      'kind': 'live',
      'id': 'prova',
    });
    expect(link('https://clips.twitch.tv/Un-Clip')['embed'], {
      'kind': 'clip',
      'id': 'Un-Clip',
    });
    final user = link('https://www.youtube.com/user/prova/live');
    expect((user['user'], user['embed']), ('prova', null));
    for (final url in [
      'https://youtube.com/@prova',
      'https://youtube.com/c/prova',
      'https://youtube.com/prova/live',
    ]) {
      final named = link(url);
      expect(
        (named['name'], named['user'], named['embed']),
        ('prova', null, null),
      );
    }
    expect(OfficialVideo.of('https://youtube.com/feed/live'), isNull);
  });

  test('recognises YouTube and Twitch, from the sites and from Kodi', () {
    const uc = 'UCabcdefghijklmnopqrstuv';
    for (final (url, expected) in const [
      ('https://www.youtube.com/watch?v=M7lc1UVf-VE&t=3', 'video M7lc1UVf-VE'),
      ('http://m.youtube.com/live/M7lc1UVf-VE', 'video M7lc1UVf-VE'),
      ('https://youtu.be/M7lc1UVf-VE?si=x', 'video M7lc1UVf-VE'),
      ('https://www.youtube.com/embed/M7lc1UVf-VE', 'video M7lc1UVf-VE'),
      ('https://www.youtube.com/embed/live_stream?channel=$uc', 'live $uc'),
      ('https://www.youtube.com/channel/$uc/live', 'live $uc'),
      ('https://www.youtube.com/@Qualcuno/live', 'page'),
      (
        'plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE',
        'video M7lc1UVf-VE',
      ),
      ('plugin://plugin.video.youtube/play/?channel_id=$uc&live=1', 'live $uc'),
    ]) {
      expect(_of(url), 'youtube $expected', reason: url);
    }
    for (final (url, expected) in const [
      ('https://www.twitch.tv/BobRoss', 'live bobross'),
      ('https://www.twitch.tv/videos/123', 'video 123'),
      ('https://player.twitch.tv/?channel=bobross&parent=x', 'live bobross'),
      ('https://player.twitch.tv/?video=v123', 'video 123'),
      ('https://clips.twitch.tv/Un-Clip', 'page'),
      (
        'plugin://plugin.video.twitch/?mode=play&channel_name=bobross',
        'live bobross',
      ),
    ]) {
      expect(_of(url), 'twitch $expected', reason: url);
    }
  });

  test('the rest is not its business', () {
    for (final url in const [
      'https://manifest.googlevideo.com/api/manifest/hls_variant/x.m3u8',
      'https://www.youtube.com/api/manifest/hls/x.m3u8',
      'https://www.youtube.com.esempio.it/watch?v=M7lc1UVf-VE',
      'https://www.youtube.com/watch?v=<script>',
      'https://www.twitch.tv/directory',
      'https://video.esempio.it/twitch.tv/bobross',
      'plugin://plugin.video.wltvhelper/?play/yt/x',
      'plugin://plugin.video.twitch/?mode=play&channel_id=1',
      'https://[',
      'https://youtu.be/%zz',
      '',
    ]) {
      expect(_of(url), isNull, reason: url);
    }
  });

  test('the official page is always on https', () {
    expect(
      '${OfficialVideo.of('http://youtu.be/M7lc1UVf-VE')!.page}',
      'https://www.youtube.com/watch?v=M7lc1UVf-VE',
    );
  });
}
