// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:epg_core/epg_core.dart' show GuideIds;
import 'package:storage_core/storage_core.dart'
    show AnswerInTime, NetworkOptions;

/// A channel a logo is wanted for. [country] is a lower-case ISO code, or empty
/// if nobody states it; [list] is the playlist it comes from.
typedef LogoQuery = ({
  String key,
  String id,
  String name,
  String country,
  String list,
});

/// Logos for the channels neither the list nor the guide gives one: addresses
/// from the iptv-org database, which is in the public domain. The logos belong
/// to their channels: none is kept in Palinsestra, each device loads them from
/// where they are.
///
/// Better the initials than another channel's logo: see [match]. Same rules in
/// `tv/webos/service/logo_collection.js`; cases in `test/logos.json`.
class LogoCollection {
  LogoCollection(this.directory, {this.source = _source});

  static const _source = 'https://iptv-org.github.io/api/';
  static const _freshFor = Duration(days: 7);
  static const _retryAfter = Duration(hours: 1);
  static const _most = 3;

  final String directory;
  final String source;
  DateTime? _failed;

  /// Addresses by [LogoQuery.key], the best first. Never fails: without the
  /// collection it is empty.
  Future<Map<String, List<String>>> find(List<LogoQuery> wanted) async {
    if (wanted.isEmpty || !await _ready()) return const {};
    return _find(_file.path, wanted);
  }

  // Apart: the closure must carry only these two to the other isolate.
  static Future<Map<String, List<String>>> _find(
    String path,
    List<LogoQuery> wanted,
  ) => Isolate.run(() => match(File(path).readAsLinesSync(), wanted));

  static Future<void> _digest(List<int> c, List<int> l, String path) =>
      Isolate.run(() {
        Object? read(List<int> b) => jsonDecode(utf8.decode(b));
        final lines = digest(read(c)! as List, read(l)! as List);
        if (lines.isEmpty) throw const FormatException('no logos');
        File('$path.part')
          ..writeAsStringSync(lines.join('\n'))
          ..renameSync(path);
      });

  File get _file => File('$directory/logos-2.jsonl');

  /// Downloads the collection if it is missing or old. An old copy is better
  /// than nothing.
  Future<bool> _ready() async {
    final stat = _file.statSync();
    final have = stat.type == FileSystemEntityType.file;
    final now = DateTime.now();
    if (have && now.difference(stat.modified) < _freshFor) return true;
    if (_failed case final f? when now.difference(f) < _retryAfter) return have;
    try {
      Directory(directory).createSync(recursive: true);
      await _digest(
        await _download('channels.json'),
        await _download('logos.json'),
        _file.path,
      );
      return true;
    } on Object {
      _failed = now;
      return have;
    }
  }

  Future<List<int>> _download(String name) async {
    final client = NetworkOptions.client(timeout: const Duration(seconds: 15));
    try {
      final request = await client.getUrl(Uri.parse('$source$name'));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        NetworkOptions.current.userAgent,
      );
      final response = await request.answer(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final out = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        out.add(chunk);
        if (out.length > 100 * 1000 * 1000) throw const HttpException('big');
      }
      return out.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  static final _quality = RegExp(
    r'(\s+(u?hd|fhd|sd|4k|hevc|h\.?26[45]|\d{3,4}[pi])|\s*[(\[][^)\]]*[)\]])+\s*$',
    caseSensitive: false,
  );

  /// Name of a channel, without quality and notes, as [GuideIds] compares them.
  static String? _nameOf(String text) {
    final p = GuideIds.parse(
      text.toLowerCase().replaceFirst(_quality, '').trim(),
    );
    return p == null ? null : '${p.name}${p.country}';
  }

  /// Among a channel's other names there are those it had before, which may now
  /// be another channel's («RTL 102.5 News» became «RTL 102.5 Traffic»): only a
  /// longer or shorter form of the same name counts.
  static bool _akin(String other, String name) =>
      name.contains(other) || other.contains(name);

  /// One line per channel with a logo: country, id, name of the id, name,
  /// other names, addresses.
  static List<String> digest(List<Object?> channels, List<Object?> logos) {
    final all = <String, (List<Object?>, List<(int, String)>)>{};
    for (final c in channels.cast<Map<String, Object?>>()) {
      if (c['closed'] != null || c['is_nsfw'] == true) continue;
      final id = c['id']! as String;
      final parsed = GuideIds.parse(id.toLowerCase());
      if (parsed == null) continue;
      final name = _nameOf(c['name']! as String);
      all[id] = (
        [
          (c['country']! as String).toLowerCase(),
          id,
          parsed.name,
          name,
          [
            for (final n in c['alt_names'] as List? ?? const [])
              if (_nameOf(n as String) case final o?
                  when o != name &&
                      (_akin(o, parsed.name) ||
                          (name != null && _akin(o, name))))
                o,
          ],
        ],
        [],
      );
    }
    final picture = RegExp(r'\.(png|jpe?g|webp|gif)\b', caseSensitive: false);
    for (final l in logos.cast<Map<String, Object?>>()) {
      final c = all[l['channel']];
      final url = l['url'];
      // Those of a single feed are often of something else.
      if (c == null || l['feed'] != null || l['format'] == 'AVIF') continue;
      if (url is! String || !url.startsWith(RegExp('https?://'))) continue;
      c.$2.add((
        (l['in_use'] == true ? 0 : 2) + (picture.hasMatch(url) ? 0 : 1),
        url,
      ));
    }
    return [
      for (final (c, urls) in all.values)
        if (urls.isNotEmpty)
          jsonEncode([
            ...c,
            [
              // By rank, each in the order of the database.
              for (var rank = 0; rank < 4; rank++)
                for (final u in urls)
                  if (u.$1 == rank) u.$2,
            ].take(_most).toList(),
          ]),
    ];
  }

  /// Ids that do not say the channel's country, or that say an edition.
  static const _known = {
    'aljazeera': 'AlJazeera.qa',
    'aljazeeraenglish': 'AlJazeera.qa',
    'bloomberg': 'BloombergTV.us',
    'bloombergasia': 'BloombergTV.us',
    'bloombergaus': 'BloombergTV.us',
    'bloombergeu': 'BloombergTV.us',
    'bloombergus': 'BloombergTV.us',
    'euronewsit': 'EuronewsItalian.fr',
    'euronewsitalia': 'EuronewsItalian.fr',
    'euronewsitalian': 'EuronewsItalian.fr',
    'france24': 'France24.fr',
    'france24ar': 'France24.fr',
    'france24en': 'France24.fr',
    'france24es': 'France24.fr',
    'france24fr': 'France24.fr',
  };

  /// The logos of [wanted], from the [lines] of [digest].
  ///
  /// A channel is matched only within its country: the one it states or, for
  /// those that state none, the one most names of its list are from. If the id
  /// and the name say two different channels, or a name has two, no logo.
  static Map<String, List<String>> match(
    List<String> lines,
    List<LogoQuery> wanted,
  ) {
    final named = <String, List<_Channel>>{};
    final asked = <String, _Asked>{};
    for (final q in wanted) {
      if (asked.containsKey(q.key)) continue;
      final id = GuideIds.parse(q.id.toLowerCase());
      final a = asked[q.key] = (
        // The regional editions have the logo of their channel.
        id: id != null && id.name.startsWith(RegExp('rai3tgr.'))
            ? 'rai3'
            : id?.name,
        name: _nameOf(q.name),
        country: id != null && id.country.isNotEmpty
            ? id.country
            : q.country.toLowerCase(),
        list: q.list,
      );
      for (final n in [?a.id, ?a.name]) {
        named[n] ??= [];
      }
    }
    final known = <String, _Channel>{};
    for (final line in lines) {
      final j = jsonDecode(line) as List;
      final c = _Channel(
        j[0] as String,
        (j[1] as String).toLowerCase(),
        j[2] as String,
        j[3] as String?,
        (j[5] as List).cast<String>(),
      );
      known[j[1] as String] = c;
      for (final n in {c.idName, ?c.name, ...(j[4] as List).cast<String>()}) {
        named[n]?.add(c);
      }
    }
    final votes = <String, (int, Map<String, int>)>{};
    for (final a in asked.values) {
      final from = a.country.isNotEmpty
          ? {a.country}
          : {
              for (final n in [?a.id, ?a.name])
                for (final c in named[n]!) c.country,
            };
      if (from.isEmpty) continue;
      final (n, by) = votes[a.list] ?? (0, <String, int>{});
      for (final f in from) {
        by[f] = (by[f] ?? 0) + 1;
      }
      votes[a.list] = (n + 1, by);
    }
    final homes = {
      for (final MapEntry(key: list, value: (n, by)) in votes.entries)
        if (n >= 5)
          if (by.entries.reduce((a, b) => b.value > a.value ? b : a)
              case final top when top.value >= n * 0.6)
            list: top.key,
    };
    final out = <String, List<String>>{};
    for (final MapEntry(:key, value: a) in asked.entries) {
      final country = a.country.isNotEmpty ? a.country : homes[a.list];
      // The id first, then the main name, then the others.
      _Channel? find(String? n) {
        if (n == null || country == null) return null;
        final all = named[n]!.where(
          (c) => c.country == country || c.id.endsWith('.$country'),
        );
        for (final same in [
          all.where((c) => c.idName == n),
          all.where((c) => c.name == n),
          all,
        ]) {
          if (same.isNotEmpty) {
            return same.length == 1 ? same.single : null;
          }
        }
        return null;
      }

      final byId = find(a.id);
      final byName = find(a.name);
      final found =
          known[_known[a.id]] ??
          (byId != null && byName != null && byId != byName
              ? null
              : byId ?? byName);
      if (found != null) out[key] = found.logos;
    }
    return out;
  }
}

typedef _Asked = ({String? id, String? name, String country, String list});

class _Channel {
  _Channel(this.country, this.id, this.idName, this.name, this.logos);

  final String country, id, idName;
  final String? name;
  final List<String> logos;
}
