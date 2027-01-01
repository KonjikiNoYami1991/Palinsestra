// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

LoadedPlaylist _list(String id) => LoadedPlaylist(
  PlaylistSource(
    id: id,
    name: id,
    kind: SourceKind.url,
    location: 'http://$id',
  ),
  M3uDocument.parseString(
    '#EXTINF:-1 group-title="News",TG $id\nhttp://$id/1\n'
    '#EXTINF:-1 group-title="Film | Adulti",Notte $id\nhttp://$id/2\n'
    '#EXTINF:-1 group-title="Cartoni",Bimbi $id\nhttp://$id/3\n',
  ),
);

ChannelLibrary _library(List<String> ids) =>
    const LibraryBuilder().build([for (final id in ids) _list(id)]);

void main() {
  String blocked(ParentalRules rules, List<String> lists) {
    final library = _library(lists);
    final view = rules.on(library);
    return [
      for (final c in library.root.allChannels)
        if (view.locks(c.key)) c.name,
    ].join(',');
  }

  test('a block survives a playlist added or removed', () {
    String key(List<String> lists, String name) {
      GroupNode? find(GroupNode g) =>
          g.name == name ? g : g.groups.map(find).nonNulls.firstOrNull;
      return find(_library(lists).root)!.pathKey;
    }

    final one = ParentalRules()..blockGroup(key(['a'], 'Cartoni'), true);
    expect(blocked(one, ['a']), 'Notte a,Bimbi a');
    expect(blocked(one, ['a', 'b']), contains('Bimbi a'));

    final many = ParentalRules()..blockGroup(key(['a', 'b'], 'Cartoni'), true);
    expect(blocked(many, ['a', 'b']), isNot(contains('Bimbi b')));
    expect(blocked(many, ['a']), 'Notte a,Bimbi a');
    many.blockGroup(key(['a'], 'Cartoni'), false);
    expect(many.groups, isEmpty);

    // The whole playlist, blocked as a top-level group.
    final whole = ParentalRules(groups: {'${GroupNode.unitKeyPrefix}a'});
    expect(blocked(whole, ['a', 'b']), 'TG a,Notte a,Bimbi a,Notte b');
    expect(blocked(whole, ['a']), 'TG a,Notte a,Bimbi a');
  });

  test('the rules go to JSON and back; hidden only if so chosen', () {
    final rules = ParentalRules(
      hideAdult: false,
      sources: {'b'},
      extraKeywords: [' TG ', 'xxx'],
    );
    final back = ParentalRules.fromJson(
      (jsonDecode(jsonEncode(rules.toJson())) as Map).cast(),
    );
    expect(back.toJson(), rules.toJson());
    expect(back.extraKeywords, ['tg']);
    final library = _library(['a', 'b']);
    final adult = library.root.allChannels.firstWhere(
      (c) => c.name == 'Notte a',
    );
    expect(back.on(library).hides(adult.key), isFalse);
    expect(ParentalRules().on(library).hides(adult.key), isTrue);
  });

  test('PIN: only its fingerprint is kept', () async {
    final pin = await ParentalPin.create('2468');
    final saved = pin.toJson();
    expect(jsonEncode(saved), isNot(contains('2468')));
    final back = ParentalPin.fromJson(saved)!;
    expect(await back.matches('2468'), isTrue);
    expect(await back.matches('2469'), isFalse);
    expect(await back.matches('24'), isFalse);
    expect(ParentalPin.fromJson(const {}), isNull);
  });

  test('attempts: the waits grow, also after a restart', () {
    var now = DateTime.utc(2027);
    var a = PinAttempts();
    for (var i = 1; i < PinAttempts.free; i++) {
      a.begin(now);
      expect(a.wait(now), isNull);
    }
    a.begin(now);
    expect(a.wait(now), const Duration(minutes: 1));
    a = PinAttempts.fromJson(jsonDecode(jsonEncode(a.toJson())));
    now = now.add(const Duration(minutes: 1));
    expect(a.wait(now), isNull);
    a.begin(now);
    expect(a.wait(now), const Duration(minutes: 2));
    // A clock set back does not lock anyone out for years.
    expect(a.wait(DateTime.utc(2000)), PinAttempts.waits.last);
    a.succeeded();
    expect(a.wait(now), isNull);
  });
}
