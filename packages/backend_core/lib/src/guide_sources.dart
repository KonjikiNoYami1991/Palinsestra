// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:epg_core/epg_core.dart' show EpgSource;
import 'package:library_core/library_core.dart'
    show countriesNamed, countryName;
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;

import 'list_library.dart';
import 'remote_view.dart' show RemoteRefused;

/// A guide offered by the lists of EPGImport.
class GuideChoice {
  GuideChoice(this.name, this.countries, this.addresses);

  final String name;

  /// Lower-case ISO codes; empty = of no country in particular.
  final Set<String> countries;

  /// The same guide on several servers: the first one identifies it.
  final List<String> addresses;

  String get id => addresses.first;
}

/// The guides listed by EPGImport, the Enigma2 plugin (same rules in
/// `tv/webos/service/guide_sources.js`).
///
/// The lists have no licence that allows copying them, so nothing of theirs is
/// here: they are read from their repository when the user opens the choice,
/// and files added there later are found by themselves. Many addresses in them
/// no longer answer: [check] says it before adding one.
class GuideSources {
  GuideSources({
    this.listing = _listing,
    this.files = _files,
    this.local = false,
  });

  static const _listing =
      'https://api.github.com/repos/oe-alliance/EPGimport-Sources/contents';
  static const _files =
      'https://raw.githubusercontent.com/oe-alliance/EPGimport-Sources/HEAD/';

  /// If the listing does not answer (GitHub limits how many can be asked).
  static const _known = [
    'polandAzman.sources.xml',
    'russian.sources.xml',
    'rytec.sources.xml',
    'spainKoala.sources.xml',
    'turkish.sources.xml',
  ];

  final String listing;
  final String files;

  /// Accepts guides on home addresses: only for tests.
  final bool local;

  List<GuideChoice> _choices = const [];
  final _read = Stopwatch();

  /// Address that answered, by [GuideChoice.id].
  final _alive = <String, String>{};

  /// Everything there is to choose, by country. [have] marks the ones already
  /// added.
  Future<Map<String, Object?>> countries(List<EpgSource> have) async {
    if (_choices.isEmpty || _read.elapsed > const Duration(minutes: 10)) {
      try {
        await _load();
      } on RemoteRefused {
        // Better the ones of a while ago.
        if (_choices.isEmpty) rethrow;
      }
    }
    final locations = {
      for (final g in have) ...[?g.feed?.location, ...?g.feed?.mirrors],
    };
    final by = <String, List<GuideChoice>>{};
    for (final c in _choices) {
      for (final country in c.countries.isEmpty ? const {''} : c.countries) {
        (by[country] ??= []).add(c);
      }
    }
    final named = [
      for (final code in by.keys)
        (
          code,
          code.isEmpty
              ? tr('International and others', 'Internazionali e altre')
              : countryName(code),
        ),
    ];
    // Those of no country at the end.
    named.sort(
      (a, b) => a.$1.isEmpty != b.$1.isEmpty
          ? (a.$1.isEmpty ? 1 : -1)
          : a.$2.compareTo(b.$2),
    );
    return {
      'countries': [
        for (final (code, name) in named)
          {
            'code': code,
            'name': name,
            'choices': [
              for (final c in by[code]!)
                {
                  'id': c.id,
                  'name': c.name,
                  'added': c.addresses.any(locations.contains),
                },
            ],
          },
      ],
    };
  }

  /// Whether the guides [ids] really answer, from where and how big they are.
  Future<Map<String, Object?>> check(Object? ids) async {
    final chosen = await _chosen(ids);
    final states = <String, Object?>{};
    // A few at a time.
    final left = chosen.iterator;
    await Future.wait([
      for (var i = 0; i < 6; i++)
        () async {
          while (left.moveNext()) {
            final c = left.current;
            states[c.id] = await _state(c);
          }
        }(),
    ]);
    return {'states': states};
  }

  /// Adds the guides [ids] to [library], first the address that answers. The
  /// ones already there are left as they are.
  Future<void> add(Object? ids, ListLibrary library) async {
    for (final c in await _chosen(ids)) {
      final have = await library.guides();
      if (have.any((g) => c.addresses.contains(g.feed?.location))) continue;
      final first = _alive[c.id] ?? c.id;
      // Slashes are for the addresses of the server's API.
      final plain = c.name.replaceAll('/', '+');
      final problem = await library.addGuide(
        name: have.any((g) => g.name == plain)
            ? '$plain (${Uri.parse(first).host})'
            : plain,
        location: first,
        mirrors: [
          for (final a in c.addresses)
            if (a != first) a,
        ],
      );
      if (problem != null) throw RemoteRefused(problem);
    }
  }

  Future<List<GuideChoice>> _chosen(Object? ids) async {
    // After a restart the page may still be open.
    if (_choices.isEmpty) await _load();
    return [
      if (ids case final List<Object?> all)
        for (final id in all.toSet().take(100))
          _choices.where((c) => c.id == id).firstOrNull ??
              (throw RemoteRefused(
                tr(
                  'This guide is no longer in the list: open the choice again',
                  'Questa guida non è più nell\'elenco: riapri la scelta',
                ),
              )),
    ];
  }

  Future<void> _load() async {
    var names = _known;
    try {
      final all = jsonDecode(await _text(listing)) as List;
      final found = [
        for (final f in all)
          if (f case {'name': final String name})
            if (name.endsWith('.sources.xml')) name,
      ];
      if (found.isNotEmpty) names = found;
    } on Object {
      // The names already known are enough.
    }
    final read = await Future.wait([
      for (final name in names.take(50))
        _text('$files${Uri.encodeComponent(name)}')
            .then<String?>((text) => text, onError: (_) => null),
    ]);
    final choices = merged([
      for (final (i, text) in read.indexed)
        if (text != null) ...parse(text, names.elementAt(i), local: local),
    ]);
    if (choices.isEmpty) {
      throw RemoteRefused(
        tr(
          'The list of guides cannot be read now: check the connection and try '
              'again',
          'L\'elenco delle guide ora non si legge: controlla la connessione e '
              'riprova',
        ),
      );
    }
    _choices = choices;
    _read
      ..reset()
      ..start();
  }

  /// The guides of a `*.sources.xml` file, even if it is not perfect XML.
  static List<GuideChoice> parse(
    String text,
    String file, {
    bool local = false,
  }) {
    final out = <GuideChoice>[];
    final origin = file
        .replaceFirst('.sources.xml', '')
        // `polandAzman`: the country is a word of its own.
        .replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}');
    var category = '';
    for (final m in RegExp(
      '<sourcecat\\b[^>]*?sourcecatname="([^"]*)"|'
      '<source\\b([^>]*)>(.*?)</source>',
      dotAll: true,
    ).allMatches(text.replaceAll(RegExp('<!--.*?-->', dotAll: true), ''))) {
      if (m[1] case final name?) {
        category = _plain(name);
        continue;
      }
      final type = RegExp('type="([^"]*)"').firstMatch(m[2]!)?[1];
      if (type != null && type != 'gen_xmltv') continue;
      final body = m[3]!;
      final description =
          _plain(
            RegExp(
                  '<description>(.*?)</description>',
                  dotAll: true,
                ).firstMatch(body)?[1] ??
                '',
          ).replaceAll(
            // Who made it and how it is packed.
            RegExp(
              r'^\(epg by [^)]*\)\W*|\s*\((xz|gz|xml)\)',
              caseSensitive: false,
            ),
            '',
          );
      // Several files in one guide are guides of their own; the same file on
      // several servers is one.
      final files = <String, List<String>>{};
      for (final u in RegExp(
        '<url>(.*?)</url>',
        dotAll: true,
      ).allMatches(body)) {
        final address = _address(_plain(u[1]!), local: local);
        if (address == null) continue;
        final same = files[_file(address)] ??= [];
        if (!same.contains(address)) same.add(address);
      }
      var countries = const <String>{};
      for (final t in [description, category, origin]) {
        if (countries.isEmpty) countries = _countriesOf(t);
      }
      for (final MapEntry(:key, :value) in files.entries) {
        out.add(
          GuideChoice(
            files.length > 1 || description.isEmpty ? key : description,
            countries,
            value,
          ),
        );
      }
    }
    return out;
  }

  /// One entry per file: some lists repeat the same one for each satellite. With
  /// two names it keeps both, with more it is called like the file.
  static List<GuideChoice> merged(List<GuideChoice> all) {
    final by = <String, List<GuideChoice>>{};
    for (final c in all) {
      (by[c.id] ??= []).add(c);
    }
    return [
      for (final MapEntry(:key, value: same) in by.entries)
        GuideChoice(
          switch ({for (final c in same) c.name}) {
            final names when names.length < 3 => names.join(', '),
            _ => _file(key),
          },
          {for (final c in same) ...c.countries},
          {for (final c in same) ...c.addresses}.toList(),
        ),
    ];
  }

  static String _plain(String xml) => xml
      .replaceAllMapped(
        RegExp(r'<!\[CDATA\[(.*?)\]\]>', dotAll: true),
        (m) => m[1]!,
      )
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The web address in [text] (some have stray characters in front), without
  /// credentials nor leading into the home network.
  static String? _address(String text, {required bool local}) {
    final found = RegExp(r'https?://[^\s"<>|]+').firstMatch(text)?[0];
    final uri = found == null ? null : Uri.tryParse(found);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return local || !NetworkOptions.isLocal(uri.host) ? found : null;
  }

  static String _file(String address) =>
      Uri.parse(address).pathSegments.where((s) => s.isNotEmpty).lastOrNull ??
      Uri.parse(address).host;

  /// How these lists call some countries, besides their names.
  static const _names = {
    'ceska': 'cz',
    'ellada': 'gr',
    'russian': 'ru',
    'slovenija': 'si',
    'slovensko': 'sk',
    'srbija': 'rs',
    'turkish': 'tr',
    'uk': 'gb',
    'vlaanderen': 'be',
    'wallonie': 'be',
  };

  static Set<String> _countriesOf(String text) {
    // `Turkey1`.
    final words = text.replaceAll(RegExp('[0-9]+'), ' ');
    return {
      ...countriesNamed(words),
      for (final w in words.toLowerCase().split(RegExp('[^a-z]+'))) ?_names[w],
    };
  }

  /// The first address of [c] that gives a guide.
  Future<Map<String, Object?>> _state(GuideChoice c) async {
    String? why;
    for (final address in c.addresses) {
      try {
        final bytes = await _probe(Uri.parse(address));
        _alive[c.id] = address;
        return {'ok': true, 'host': Uri.parse(address).host, 'bytes': bytes};
      } on _NoGuide catch (e) {
        why ??= e.why;
      } on Object {
        why ??= tr('it does not answer', 'non risponde');
      }
    }
    _alive.remove(c.id);
    return {'ok': false, 'why': why};
  }

  /// Size of the guide at [url], if known. Only its beginning is downloaded.
  static Future<int?> _probe(Uri url) => _open(
    url,
    headers: {HttpHeaders.rangeHeader: 'bytes=0-511'},
    (response) async {
      final first = <int>[];
      await for (final chunk in response.timeout(_patience)) {
        first.addAll(chunk);
        if (first.length >= 64) break;
      }
      // xz, gzip or XML: an error page is not a guide.
      final packed =
          first.length > 5 &&
          (first[0] == 0xfd && first[1] == 0x37 ||
              first[0] == 0x1f && first[1] == 0x8b);
      final text = latin1.decode(first).toLowerCase();
      if (!packed &&
          (!RegExp(r'<\?xml|<!doctype tv|<tv\b').hasMatch(text) ||
              text.contains('<html'))) {
        throw _NoGuide(
          tr('it gives a page, not a guide', 'dà una pagina, non una guida'),
        );
      }
      final total = response.headers
          .value(HttpHeaders.contentRangeHeader)
          ?.split('/')
          .last;
      if (response.statusCode == HttpStatus.partialContent) {
        return int.tryParse(total ?? '');
      }
      return response.contentLength < 0 ? null : response.contentLength;
    },
  );

  static const _patience = Duration(seconds: 8);

  static Future<String> _text(String url) => _open(Uri.parse(url), (r) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in r.timeout(_patience)) {
      bytes.add(chunk);
      if (bytes.length > 4 << 20) throw const FormatException('too large');
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  });

  static Future<T> _open<T>(
    Uri url,
    Future<T> Function(HttpClientResponse response) read, {
    Map<String, String> headers = const {},
  }) async {
    final client = NetworkOptions.client(timeout: _patience);
    try {
      final request = await client.getUrl(url).timeout(_patience);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        NetworkOptions.current.userAgent,
      );
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(_patience);
      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw _NoGuide(
          tr(
            'it answers with an error (HTTP ${response.statusCode})',
            'risponde con un errore (HTTP ${response.statusCode})',
          ),
        );
      }
      return await read(response);
    } finally {
      client.close(force: true);
    }
  }
}

class _NoGuide implements Exception {
  const _NoGuide(this.why);
  final String why;
}
