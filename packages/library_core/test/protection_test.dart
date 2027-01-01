// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const _p = 'plugin://plugin.video.wltvhelper/';

ChannelNode _node(List<String> entries) {
  final doc = M3uDocument.parse(utf8.encode('#EXTM3U\n${entries.join('\n')}'));
  final library = const LibraryBuilder().build([
    LoadedPlaylist(
      const PlaylistSource(
        id: 'a',
        name: 'A',
        kind: SourceKind.url,
        location: 'http://a',
      ),
      doc,
    ),
  ]);
  return library.allChannels.single;
}

String _entry(String url, {String extra = '', String props = ''}) =>
    '#EXTINF:-1 tvg-id="x"$extra,Uno\n$props$url';

const _licence =
    '#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha\n'
    '#KODIPROP:inputstream.adaptive.license_key=https://lic.example/w||R{SSM}|\n';

void main() {
  setUp(() => ProtectionMemory.current = ProtectionMemory());

  test('broadcaster from the link, in the forms used by playlists', () {
    for (final (url, name) in [
      ('$_p?play/rai/Rai 1', 'rai'),
      ('${_p}play/la7/La7|User-Agent=x', 'la7'),
      ('${_p}play/none/a/b/c/d', 'none'),
      ('https://cdn.example/play/rai/x', null),
    ]) {
      expect(ProtectionMemory.broadcasterOf(url), name, reason: url);
    }
  });

  test('unknown until opened; the last outcome wins and stays on disk', () {
    final dir = Directory.systemTemp.createTempSync('drm');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/protection.json');
    final m = ProtectionMemory(file);
    var changes = 0;
    m.changes.listen((_) => changes++);
    const la7 = '${_p}play/la7/La7', tv8 = '${_p}play/sky/TV8';
    expect(m.of(la7), Protection.maybe);
    m
      ..learnBroadcasters({'sky'})
      ..learn(la7, protected: true)
      ..learn('$la7|User-Agent=x', protected: true); // nothing new
    expect(changes, 2);
    final again = ProtectionMemory(file);
    expect(again.of(la7), Protection.protected);
    expect(again.of(tv8), Protection.free);
    expect(again.of('${_p}play/la7/La7c'), Protection.maybe);
    again.learn(la7, protected: false);
    expect(ProtectionMemory(file).of(la7), Protection.free);
    file.writeAsStringSync('{rotto');
    expect(ProtectionMemory(file).knowsBroadcasters, isFalse);
  });

  test('with a free version of the same channel it is not protected', () {
    const plugin = '${_p}play/la7/La7';
    expect(
      _node([_entry('https://a.example/1.mpd', props: _licence)]).protection,
      Protection.protected,
    );
    expect(_node([_entry(plugin)]).protection, Protection.maybe);
    ProtectionMemory.current.learn(plugin, protected: true);
    expect(_node([_entry(plugin)]).protection, Protection.protected);
    final both = _node([_entry(plugin), _entry('https://a.example/1.m3u8')]);
    expect(both.variants, hasLength(2));
    expect(both.protection, Protection.free);
    expect(both.primary.protection, Protection.protected);
  });

  test('mark of the Palinsestra server in its playlist', () {
    const url = 'https://casa.example/stream/1';
    expect(
      _node([_entry(url, extra: ' ${Protection.attribute}="maybe"')])
          .protection,
      Protection.maybe,
    );
    expect(_node([_entry(url)]).protection, Protection.free);
  });

  test('a channel the server marks as perhaps protected, once it plays', () {
    final dir = Directory.systemTemp.createTempSync('protection');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/protection.json');
    final before = ProtectionMemory.current;
    addTearDown(() => ProtectionMemory.current = before);
    ProtectionMemory.current = ProtectionMemory(file);
    Protection marked(String code) {
      final v = _node([
        _entry(
          'https://casa.example/stream/1?token=segreto',
          extra: ' ${Protection.attribute}="$code"',
        ),
      ]).primary..playsFreely();
      return v.protection;
    }

    expect(marked('yes'), Protection.protected);
    expect(marked('maybe'), Protection.free);
    expect(file.readAsStringSync(), isNot(contains('segreto')));
    ProtectionMemory.current = ProtectionMemory(file);
    expect(marked('maybe'), Protection.free);
  });
}
