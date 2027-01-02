// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'stream_hub.dart';

/// A channel of the library with the identifier used in the addresses.
final class ServedChannel {
  const ServedChannel(this.id, this.node, this.group, {this.chosen});

  final String id;
  final ChannelNode node;

  /// Path of the groups.
  final List<String> group;

  /// Variant chosen by the viewer (`null` = the preferred one).
  final ChannelVariant? chosen;

  /// One for each variant, in order: they are used to choose another, and have
  /// an identifier of their own (`<channel>~<variant>`), stable as long as the
  /// address stays.
  List<ServedChannel> get versions => [
    for (final v in node.variants)
      ServedChannel('$id~${_short(v)}', node, group, chosen: v),
  ];

  static String _short(ChannelVariant v) => sha256
      .convert(utf8.encode('${v.source.id}\n${v.entry.streamUrl}'))
      .toString()
      .substring(0, 10);

  /// Variants the server can open, starting from the preferred one: http(s)
  /// and, with [resolver], `plugin://` links. Only those of safe failover, that
  /// is of the **same** channel. Never those protected by DRM: they are neither
  /// relayed nor recorded.
  List<ChannelVariant> relayable(PluginResolver? resolver) => [
    for (final v in openable(resolver))
      if (v.drm == null) v,
  ];

  /// Like [relayable], with the protected ones too: for whoever has the
  /// official DRM module.
  List<ChannelVariant> openable(PluginResolver? resolver) => [
    for (final v in [_first, ...node.failoverCandidates(_first)])
      if (_canOpen(v.entry.streamUrl, resolver)) v,
  ];

  ChannelVariant get _first => chosen ?? node.primary;

  /// What is known about its DRM: see [ChannelNode.protectionFrom].
  Protection get protection => node.protectionFrom(_first);

  /// Why this channel cannot be recorded, in words for the user (`null` = it
  /// can). Known before trying: nothing is scheduled to fail at its hour.
  String? recordingProblem(PluginResolver? resolver) {
    final open = relayable(resolver);
    // WorldLiveTV channels found protected the last time they were opened, with
    // no other variant to fall back on: they would fail at their hour.
    if (open.any((v) => v.protection != Protection.protected)) return null;
    if (open.isNotEmpty) return notRecordedDrm;
    if (official != null) return notRecordedOfficial;
    final all = [_first, ...node.failoverCandidates(_first)];
    return all.every((v) => v.drm != null) ? notRecordedDrm : notRecordedLink;
  }

  static String get notRecordedDrm => tr(
    'Protected channel (DRM): it can only be watched, not recorded',
    'Canale protetto (DRM): si può solo guardare, non registrare',
  );
  static String get notRecordedOfficial => tr(
    'It is on YouTube or Twitch: it plays in the official player and '
        'is not recorded',
    'È su YouTube o Twitch: si guarda col lettore ufficiale, non si registra',
  );
  static String get notRecordedLink => tr(
    'The link of this channel cannot be opened from here',
    'Il collegamento di questo canale non si può aprire da qui',
  );

  /// On YouTube or Twitch: it is neither relayed nor recorded, the viewer opens
  /// it with the official player.
  OfficialVideo? get official => OfficialVideo.of(_first.entry.streamUrl);

  /// First http(s) variant that declares catch-up, with its information (`null`
  /// = the channel cannot be replayed).
  (ChannelVariant, CatchupInfo)? get replay {
    for (final v in relayable(null)) {
      final info = catchupOf(v.entry, header: v.playlistDefaults);
      if (info != null) return (v, info);
    }
    return null;
  }

  static bool _canOpen(String url, PluginResolver? resolver) =>
      OfficialVideo.of(url) == null &&
      (isHttp(url) || (resolver?.handles(url) ?? false));

  static bool isHttp(String url) {
    final u = url.trim().toLowerCase();
    return u.startsWith('http://') || u.startsWith('https://');
  }
}

/// Channels of a library, in tree order, with identifiers that are stable from
/// one update to the next.
final class ChannelIndex {
  ChannelIndex._(this._library, this.channels, this.numbers)
    : _byId = {for (final c in channels) c.id: c};

  /// [groupOrder]: parent group (`pathKey`) → keys of the children to bring to
  /// the front. It does not change the identifiers.
  factory ChannelIndex.of(
    ChannelLibrary library, {
    Map<String, List<String>> groupOrder = const {},
    ChannelNumbers numbers = const ChannelNumbers(),
  }) {
    final own = <GroupNode, List<ServedChannel>>{};
    final seen = <ChannelKey, int>{};
    void visit(GroupNode g) {
      final out = own[g] = [];
      for (final node in g.channels) {
        // The same channel can be in several groups: a number tells them apart.
        final n = seen.update(node.key, (n) => n + 1, ifAbsent: () => 0);
        final raw = n == 0 ? node.key.value : '${node.key.value}\n$n';
        final id = sha256.convert(utf8.encode(raw)).toString().substring(0, 20);
        out.add(ServedChannel(id, node, g.path));
      }
      g.groups.forEach(visit);
    }

    visit(library.root);
    Iterable<ServedChannel> inOrder(GroupNode g) sync* {
      yield* own[g]!;
      final first = groupOrder[g.pathKey] ?? const [];
      final left = {for (final c in g.groups) c.key: c};
      for (final c in [for (final k in first) ?left.remove(k)]) {
        yield* inOrder(c);
      }
      for (final c in g.groups) {
        if (left.containsKey(c.key)) yield* inOrder(c);
      }
    }

    return ChannelIndex._(library, inOrder(library.root).toList(), numbers);
  }

  final ChannelLibrary _library;

  /// To find again the groups chosen in rules and permissions.
  late final GroupDirectory groups = GroupDirectory(_library);

  /// Where to record [c] from, best first: itself and the **same** channel in
  /// other playlists and groups (see [sameChannel]), those without protection
  /// before those for which it is only known by opening them. Never the
  /// protected ones. Empty = it cannot be recorded, see [recordingProblem].
  ///
  /// [sees]: channels whoever records is allowed to use, besides [c].
  List<ServedChannel> forRecording(
    ServedChannel c,
    PluginResolver? resolver, {
    bool Function(ServedChannel c)? sees,
  }) {
    final out = <(int, int, int, ServedChannel)>[];
    void consider(ServedChannel x) {
      if (x.recordingProblem(resolver) != null) return;
      final open = x.relayable(resolver);
      final own = identical(x, c);
      if (!own && StreamHub.isFile(open.first)) return;
      final best = open.map((v) => v.protection.index).reduce(min);
      final blocked = open.every((v) => v.geoBlocked);
      out.add((best, own ? 0 : (blocked ? 2 : 1), out.length, x));
    }

    consider(c);
    final wanted = c._first;
    for (final x
        in _named[_names.identityKey(wanted.title)] ??
            const <ServedChannel>[]) {
      if (x.id != c.id.split('~').first && !(sees?.call(x) ?? true)) continue;
      // Within a node the server only changes by itself among versions that are
      // certainly the same: each of these sets is an address of its own.
      final done = <int>{if (identical(x.node, c.node)) wanted.failoverClass};
      for (final v in x.versions) {
        final chosen = v.chosen!;
        if (chosen.excludedFromFailover ||
            done.contains(chosen.failoverClass) ||
            !sameChannel(wanted, chosen, names: _names, homeOf: _homeOf)) {
          continue;
        }
        done.add(chosen.failoverClass);
        consider(chosen.failoverClass == x.node.primary.failoverClass ? x : v);
      }
    }
    out.sort((a, b) {
      for (final d in [a.$1 - b.$1, a.$2 - b.$2]) {
        if (d != 0) return d;
      }
      return a.$3 - b.$3;
    });
    return [for (final (_, _, _, x) in out) x];
  }

  /// Why [c] cannot be recorded, not even from another playlist (`null` = it
  /// can).
  String? recordingProblem(
    ServedChannel c,
    PluginResolver? resolver, {
    bool Function(ServedChannel c)? sees,
  }) {
    final problem = c.recordingProblem(resolver);
    return problem == null || forRecording(c, resolver, sees: sees).isNotEmpty
        ? null
        : problem;
  }

  static const _names = NameNormalizer();

  /// The country most channels of a playlist say they are from: that of those
  /// that do not say it (`TV8` in an Italian playlist is not the one of
  /// Mongolia). A playlist that never says it is taken to be from the country
  /// of the whole library.
  String? _homeOf(ChannelVariant v) => _homes[v.source.id] ?? _homes[''];

  late final Map<String, String> _homes = () {
    final counts = <String, Map<String, int>>{};
    for (final c in channels) {
      for (final v in c.node.variants) {
        for (final country in countriesOf(v)) {
          for (final where in [v.source.id, '']) {
            (counts[where] ??= {}).update(
              country,
              (n) => n + 1,
              ifAbsent: () => 1,
            );
          }
        }
      }
    }
    return {
      for (final MapEntry(:key, :value) in counts.entries)
        key: value.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    };
  }();

  /// Channels by name, to find the same one elsewhere.
  late final Map<String, List<ServedChannel>> _named = () {
    final out = <String, List<ServedChannel>>{};
    for (final c in channels) {
      for (final k in {
        for (final v in c.node.variants) _names.identityKey(v.title),
      }) {
        (out[k] ??= []).add(c);
      }
    }
    return out;
  }();

  /// Only the channels [test] accepts, with the same identifiers.
  ChannelIndex where(bool Function(ServedChannel c) test) =>
      ChannelIndex._(_library, channels.where(test).toList(), numbers);

  static final empty = ChannelIndex._(
    ChannelLibrary(GroupNode('', '', const [], '')),
    const [],
    const ChannelNumbers(),
  );

  final List<ServedChannel> channels;

  /// Channel numbers, with those given by the user.
  final ChannelNumbers numbers;
  final Map<String, ServedChannel> _byId;

  /// The channel, or one of its variants ([ServedChannel.versions]).
  ServedChannel? operator [](String id) {
    final cut = id.indexOf('~');
    if (cut < 0) return _byId[id];
    return _byId[id.substring(0, cut)]?.versions
        .where((v) => v.id == id)
        .firstOrNull;
  }
}

/// The channels come from more than one playlist: only then is it worth saying
/// which.
bool severalOrigins(Iterable<ServedChannel> channels) {
  final first = channels.firstOrNull?.node.primary.origin;
  return channels.any((c) => c.node.primary.origin != first);
}

/// Single M3U playlist with all the channels: one channel per entry (the server
/// handles the variants) and addresses that go through the server.
///
/// Channels the server cannot relay (udp, rtsp, `plugin://` without [resolver])
/// stay with their original address. [logos] (`tvg-id` → address) are for the
/// channels without their own. What [lock] blocks never shows its address; nor do,
/// without [providerLinks], the protected channels whose address holds a login.
String buildPlaylist(
  ChannelIndex index, {
  required String base,
  required String token,
  PluginResolver? resolver,
  Map<String, List<String>> logos = const {},
  ParentalView? lock,
  bool providerLinks = true,
}) => playlistPieces(
  index,
  base: base,
  token: token,
  resolver: resolver,
  logos: logos,
  lock: lock,
  providerLinks: providerLinks,
).join();

/// [buildPlaylist] one entry at a time, for whoever has others to serve
/// meanwhile.
Iterable<String> playlistPieces(
  ChannelIndex index, {
  required String base,
  required String token,
  PluginResolver? resolver,
  Map<String, List<String>> logos = const {},
  ParentalView? lock,
  bool providerLinks = true,
}) sync* {
  yield '#EXTM3U url-tvg="$base/epg.xml.gz?token=$token"\n';
  final several = severalOrigins(index.channels);
  for (final c in index.channels) {
    final sb = StringBuffer();
    final v = c.node.primary;
    final e = v.entry;
    sb.write('#EXTINF:${e.duration ?? '-1'}');
    void attribute(String key, String? value) {
      if (value == null || value.isEmpty) return;
      sb.write(' $key="${_line(value).replaceAll('"', "'")}"');
    }

    attribute('tvg-id', v.epgId);
    attribute('tvg-name', e.tvgName);
    attribute('tvg-logo', e.tvgLogo ?? logos[v.logoKey]?.first);
    attribute(
      'tvg-chno',
      index.numbers.own[c.node.key.value]?.toString() ?? e.tvgChno,
    );
    attribute('tvg-shift', e.attribute('tvg-shift'));
    attribute('radio', e.attribute('radio'));
    attribute('group-title', c.group.join(' | '));
    attribute(Protection.attribute, c.protection.code);
    if (several) attribute(ChannelVariant.originAttribute, v.origin);
    attribute(
      ParentalView.attribute,
      (lock?.locks(c.node.key) ?? false) ? '1' : null,
    );
    if (c.replay case (_, final info)) {
      attribute('catchup', 'default');
      attribute('catchup-days', '${info.days ?? CatchupInfo.defaultDays}');
      attribute(
        'catchup-source',
        '$base/replay/${c.id}?token=$token&start={utc}&end={utcend}',
      );
    }
    sb.write(',${_line(c.node.name)}\n');
    // Blocked, or with a login whoever asks must not read: the server's address,
    // which says why it does not open.
    final covered =
        (lock?.locks(c.node.key) ?? false) ||
        (!providerLinks && v.drm != null && coverLink(e.url) != e.url);
    if (covered || c.relayable(resolver).isNotEmpty) {
      sb.write('$base/stream/${c.id}?token=$token\n');
    } else {
      sb.write('${_line(e.url)}\n');
    }
    yield sb.toString();
  }
}

String _line(String s) => s.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

/// Playlist entry of a finished recording. Titles come from the guide, which may
/// write them on several lines.
String playlistEntry({
  required String title,
  required String group,
  required String url,
  required int seconds,
}) =>
    '#EXTINF:${seconds < 1 ? 1 : seconds} group-title="$group",'
    '${_line(title)}\n$url\n';

/// Guide channels to put in the XMLTV: id used by the playlists → name.
Map<String, ServedChannel> guideChannelsOf(ChannelIndex index) {
  final out = <String, ServedChannel>{};
  for (final c in index.channels) {
    if (c.node.primary.epgId case final id? when id.isNotEmpty) {
      out.putIfAbsent(id, () => c);
    }
  }
  return out;
}

/// Single XMLTV guide of the channels in the library, in pieces: even with
/// thousands of channels there is no need to hold it all in memory.
Stream<String> buildXmltv(
  ChannelIndex index,
  Future<Map<String, List<EpgProgramme>>> Function(List<String> ids) load, {
  int batch = 10,
  Map<String, List<String>> logos = const {},
}) async* {
  final channels = guideChannelsOf(index);
  final head = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8"?>\n')
    ..write('<tv generator-info-name="Palinsestra">\n');
  for (final MapEntry(key: id, value: c) in channels.entries) {
    head
      ..write('<channel id="${xmlEscape(id)}">')
      ..write('<display-name>${xmlEscape(c.node.name)}</display-name>');
    if (c.node.primary.entry.tvgLogo ?? logos[c.node.primary.logoKey]?.first
        case final logo?) {
      head.write('<icon src="${xmlEscape(logo)}"/>');
    }
    head.write('</channel>\n');
  }
  yield head.toString();
  final ids = channels.keys.toList();
  for (var i = 0; i < ids.length; i += batch) {
    final part = ids.skip(i).take(batch).toList();
    final programmes = await load(part);
    final sb = StringBuffer();
    for (final id in part) {
      for (final p in programmes[id] ?? const <EpgProgramme>[]) {
        _programme(sb, id, p);
      }
    }
    if (sb.isNotEmpty) yield sb.toString();
  }
  yield '</tv>\n';
}

void _programme(StringBuffer sb, String id, EpgProgramme p) {
  sb.write('<programme start="${xmltvTime(p.start)}"');
  if (p.stop case final stop?) sb.write(' stop="${xmltvTime(stop)}"');
  sb.write(' channel="${xmlEscape(id)}">');
  void texts(String tag, List<EpgText> list) {
    for (final t in list) {
      final lang = t.lang == null ? '' : ' lang="${xmlEscape(t.lang!)}"';
      sb.write('<$tag$lang>${xmlEscape(t.value)}</$tag>');
    }
  }

  texts('title', p.titles);
  texts('sub-title', p.subTitles);
  texts('desc', p.descriptions);
  texts('category', p.categories);
  for (final icon in p.icons) {
    sb.write('<icon src="${xmlEscape(icon)}"/>');
  }
  for (final n in p.episodeNums) {
    final system = n.lang == null ? '' : ' system="${xmlEscape(n.lang!)}"';
    sb.write('<episode-num$system>${xmlEscape(n.value)}</episode-num>');
  }
  for (final r in p.ratings) {
    final system = r.lang == null ? '' : ' system="${xmlEscape(r.lang!)}"';
    sb.write('<rating$system><value>${xmlEscape(r.value)}</value></rating>');
  }
  p.extra.forEach(sb.write);
  sb.write('</programme>\n');
}

/// XMLTV time in UTC (`20261222180000 +0000`).
String xmltvTime(DateTime t) {
  final s = t.toUtc().toIso8601String();
  return '${s.substring(0, 19).replaceAll(RegExp('[-:T]'), '')} +0000';
}

final _notXml = RegExp('[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]');

/// Text for XML: special characters protected, forbidden ones removed.
String xmlEscape(String s) => s
    .replaceAll(_notXml, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
