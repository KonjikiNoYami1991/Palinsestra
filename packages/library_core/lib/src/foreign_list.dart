// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:m3u_core/m3u_core.dart';
import 'package:xml/xml.dart' show XmlException;
import 'package:xml/xml_events.dart';
import 'package:storage_core/language.dart';

/// Channel lists in JSON and XML, turned into M3U: from there on they are
/// playlists like the others.
///
/// - **JSON:** JSPF, W3U, iptv-org's list of streams, Palinsestra's export and
///   in general a list of objects with name and address.
/// - **XML:** XSPF (with VLC's extensions) and lists of `<channel>`, `<item>`
///   or `<station>` with name and address.
///
/// The content comes from outside: external XML entities are not read, links to
/// other lists are not followed, and a value cannot add M3U lines. The same
/// rules apply to the LG TV (`tv/webos/service/foreign.js`), with the same test
/// cases (`test/foreign_lists.json`).
abstract final class ForeignList {
  /// Extensions of the playlist files that can be opened, M3U included.
  static const extensions = [
    'm3u',
    'm3u8',
    'w3u',
    'jspf',
    'json',
    'xspf',
    'xml',
  ];

  /// Beyond this it is not a list: it is content made to hang whoever reads it.
  static const _maxDepth = 32;

  static const _containers = {
    'playlist',
    'groups',
    'stations',
    'channels',
    'items',
    'list',
    'track',
    'tracks',
    'streams',
    'data',
    'results',
    'entries',
  };
  static const _channelTags = {'track', 'channel', 'item', 'station'};

  static const _name = ['name', 'title', 'channel_name'];
  static const _url = ['url', 'stream_url', 'streamurl', 'stream', 'link'];
  static const _logo = [
    'tvg-logo',
    'tvg_logo',
    'logo',
    'logo_url',
    'image',
    'icon',
    'thumbnail',
    'logo_30x30',
  ];
  static const _id = ['tvg-id', 'tvg_id', 'tvgid', 'epg_id'];
  static const _number = ['tvg-chno', 'tvg_chno', 'chno', 'number', 'num'];
  static const _group = [
    'group-title',
    'group_title',
    'group',
    'category',
    'genre',
  ];
  static const _agent = ['user_agent', 'useragent', 'user-agent'];
  static const _referer = ['referer', 'referrer'];

  static final _json = RegExp(r'^\s*[\[{]');
  static final _xml = RegExp(r'^\s*<');
  static final _html = RegExp(
    r'<(!doctype\s+)?html[\s>]',
    caseSensitive: false,
  );
  static final _scheme = RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false);
  static final _breaks = RegExp(r'[\x00-\x1f\x7f]+');
  static final _spaces = RegExp(r' +');
  static final _key = RegExp(r'^[\w-]+$');
  static final _option = RegExp(r'^[\w.-]+$');
  static final _quality = RegExp(r'^\d{3,4}[pi]$');
  static final _comma = RegExp(r'"(?:\\.|[^"\\])*"|,(?=\s*[\]}])');

  /// The M3U derived from [data], or `null` if it is neither JSON nor XML.
  /// [base] is the list's address, for the relative addresses of XSPF and JSPF.
  /// Throws [FormatException], with the reason to show, if it is not a list.
  static String? toM3u(List<int> data, {Uri? base}) {
    final head = latin1
        .decode(data.take(512).toList(), allowInvalid: true)
        .replaceAll('\x00', '')
        .replaceFirst(
          RegExp('^(\u00ef\u00bb\u00bf|\u00ff\u00fe|\u00fe\u00ff)'),
          '',
        );
    final json = _json.hasMatch(head);
    if (!json && !_xml.hasMatch(head)) return null;
    if (!json && _html.hasMatch(head)) throw _page;
    final text = decodeBytes(data).text;
    final out = _Writer(base);
    if (json) {
      _readJson(text, out);
    } else {
      _readXml(text, out);
    }
    if (out.count == 0) {
      throw FormatException(
        out.skipped > 0
            ? tr(
                'it contains only web pages or links to other lists',
                'contiene solo pagine web o link ad altre liste',
              )
            : tr(
                'no channel recognised in the ${json ? 'JSON' : 'XML'} file',
                'nessun canale riconosciuto nel file ${json ? 'JSON' : 'XML'}',
              ),
      );
    }
    return out.toString();
  }

  static FormatException get _page => FormatException(
    tr('an HTML page was received', 'ricevuta una pagina HTML'),
  );

  // ---------------------------------------------------------------- JSON

  static void _readJson(String text, _Writer out) {
    Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      try {
        // Lists written by hand often have one comma too many.
        root = jsonDecode(
          text.replaceAllMapped(_comma, (m) => m[0] == ',' ? '' : m[0]!),
        );
      } on FormatException {
        throw FormatException(
          tr(
            'the JSON file is damaged or incomplete',
            'il file JSON è rovinato o incompleto',
          ),
        );
      }
    }
    if (root is Map && root['format'] == 'palinsestra-playlist') {
      out.header = _texts(root['header']);
    }
    _walk(root, null, false, 0, out);
  }

  static void _walk(
    Object? node,
    String? group,
    bool isGroup,
    int depth,
    _Writer out,
  ) {
    if (depth > _maxDepth) {
      throw FormatException(
        tr(
          'too many levels one inside another',
          'troppi livelli uno dentro l\'altro',
        ),
      );
    }
    if (node is List) {
      for (final e in node) {
        _walk(e, group, isGroup, depth + 1, out);
      }
      return;
    }
    if (node is! Map) return;
    final item = {
      for (final e in node.entries) '${e.key}'.toLowerCase(): e.value,
    };
    final inside = [
      for (final MapEntry(:key, :value) in item.entries)
        if (_containers.contains(key) && (value is List || value is Map)) key,
    ];
    if (inside.isNotEmpty) {
      final own = isGroup ? _first(item, _name) : null;
      final path = [?group, ?own].join(' › ');
      for (final k in inside) {
        _walk(
          item[k],
          path.isEmpty ? null : path,
          k == 'groups',
          depth + 1,
          out,
        );
      }
      return;
    }
    // JSPF: `location` is a list of addresses of the same track.
    final location = item['location'];
    final track = location is List;
    final url = track
        ? location.map(_text).nonNulls.firstOrNull
        : _first(item, _url);
    final name = _first(item, _name);
    if (url == null || (name == null && !track)) return;
    // A group with an address is another list; `embed` and `isHost` are web
    // pages (W3U).
    if (isGroup ||
        [
          'embed',
          'import',
          'ishost',
        ].any((k) => '${item[k]}'.toLowerCase() == 'true')) {
      out.skipped++;
      return;
    }
    final categories = item['categories'];
    final feed = _text(item['feed']);
    final channel = _text(item['channel']);
    final labels = item['labels'];
    final quality = _text(item['quality']);
    out.add(
      name: [
        ?name,
        if (quality != null && _quality.hasMatch(quality)) '($quality)',
        if (labels is List)
          for (final l in labels.map(_text).nonNulls) '[$l]',
      ].join(' '),
      url: url,
      relative: track,
      // M3U's seconds are milliseconds in JSPF.
      duration: switch (item['duration']) {
        final num n when n.isFinite => track ? n ~/ 1000 : n.toInt(),
        final String s => int.tryParse(s),
        _ => null,
      },
      group:
          _first(item, _group) ??
          (categories is List
              ? categories.map(_text).nonNulls.firstOrNull
              : null) ??
          group ??
          (track ? _text(item['album']) : null),
      logo: _first(item, _logo),
      id:
          _first(item, _id) ??
          (channel != null && feed != null ? '$channel@$feed' : channel),
      number: _first(item, _number),
      attributes: _texts(item['attributes']),
      headers: {
        'User-Agent': ?_first(item, _agent),
        'Referer': ?_first(item, _referer),
        ..._texts(item['headers']),
      },
      kodi: _texts(item['kodiprops']),
      vlc: _texts(item['vlcoptions']),
    );
  }

  static Map<String, String> _texts(Object? map) => {
    if (map is Map)
      for (final e in map.entries) '${e.key}': ?_text(e.value),
  };

  static String? _first(Map<String, Object?> map, List<String> keys) =>
      keys.map((k) => _text(map[k])).nonNulls.firstOrNull;

  /// Texts and integers; anything else is not a usable value.
  static String? _text(Object? v) {
    final s = switch (v) {
      final String s => clean(s),
      final num n when n.isFinite && n == n.truncate() => '${n.toInt()}',
      _ => '',
    };
    return s.isEmpty ? null : s;
  }

  /// A single line, without control characters.
  static String clean(String s) =>
      s.replaceAll(_breaks, ' ').replaceAll(_spaces, ' ').trim();

  // ----------------------------------------------------------------- XML

  static void _readXml(String text, _Writer out) {
    final stack = <_Element>[];
    final found = <_Element>[];
    final categories = <String, String>{};
    // VLC folders: `tid` of each entry → folder.
    final folders = <String, String>{};
    var xspf = false;
    var ended = false;

    void close() {
      final e = stack.removeLast();
      final value = clean(e.text.toString());
      final parent = stack.lastOrNull;
      if (parent == null) {
        ended = true;
        return;
      }
      if (e.name == 'category' || e.name == 'group') {
        final id = e.values['category_id'];
        final title = e.values['category_title'] ?? e.values['title'];
        if (id != null && title != null) categories[id] = title;
      }
      if (e.name == 'item' && e.values['tid'] != null) {
        final path = [
          for (final p in stack)
            if (p.name == 'node') ?p.values['title'],
        ].join(' › ');
        if (path.isNotEmpty) folders[e.values['tid']!] = path;
        return;
      }
      if (_channelTags.contains(e.name) &&
          (e.values['location'] ?? _first(e.values, _url)) != null) {
        e.values['group'] ??= [
          for (final p in stack)
            if (p.name == 'group' || p.name == 'category')
              ?(p.values['name'] ?? p.values['title']),
        ].join(' › ');
        found.add(e);
        return;
      }
      // VLC's extensions are in `<extension>`, inside the entry.
      final target = parent.name == 'extension' && stack.length > 1
          ? stack[stack.length - 2]
          : parent;
      if (e.name == 'option') {
        target.options.add(value);
      } else if (value.isNotEmpty) {
        target.values.putIfAbsent(
          parent.name == 'extension' ? 'vlc:${e.name}' : e.name,
          () => value,
        );
      }
    }

    try {
      for (final event in parseEvents(text, validateNesting: true)) {
        switch (event) {
          case XmlStartElementEvent():
            final name = event.localName.toLowerCase();
            if (stack.isEmpty) {
              if (ended) throw _broken;
              switch (name) {
                case 'html':
                  throw _page;
                case 'tv':
                  throw FormatException(
                    tr(
                      'this is a TV guide (XMLTV), not a list of channels: add it as a guide',
                      'è una guida TV (XMLTV), non una lista di canali: '
                          'aggiungila come guida',
                    ),
                  );
                case 'rss' || 'feed' || 'opml':
                  throw FormatException(
                    tr(
                      'this is a news feed (RSS), not a list of channels',
                      'è un notiziario (RSS), non una lista di canali',
                    ),
                  );
              }
              xspf = name == 'playlist';
            }
            if (stack.length >= _maxDepth) {
              throw FormatException(
                tr(
                  'too many levels one inside another',
                  'troppi livelli uno dentro l\'altro',
                ),
              );
            }
            stack.add(
              _Element(name, {
                for (final a in event.attributes)
                  if (clean(a.value) case final v when v.isNotEmpty)
                    a.localName.toLowerCase(): v,
              }),
            );
            if (event.isSelfClosing) close();
          case XmlEndElementEvent():
            close();
          case XmlTextEvent(:final value) || XmlCDATAEvent(:final value):
            stack.lastOrNull?.text.write(value);
          default:
            break;
        }
      }
    } on XmlException {
      throw _broken;
    }
    if (!ended || stack.isNotEmpty) throw _broken;

    for (final e in found) {
      final v = e.values;
      final track = xspf && e.name == 'track';
      final vlc = <String, String>{};
      for (final o in e.options) {
        final eq = o.indexOf('=');
        if (eq > 0) vlc[o.substring(0, eq)] = o.substring(eq + 1);
      }
      final duration = int.tryParse(v['duration'] ?? '');
      out.add(
        name: _first(v, _name) ?? '',
        url:
            (track ? v['location'] : null) ?? _first(v, _url) ?? v['location']!,
        relative: track,
        duration: track && duration != null ? duration ~/ 1000 : duration,
        group:
            folders[v['vlc:id']] ??
            categories[v['category_id']] ??
            _first(v, _group) ??
            (track ? v['album'] : null),
        logo: _first(v, _logo),
        id: _first(v, _id),
        number: _first(v, _number),
        headers: {
          'User-Agent': ?_first(v, _agent),
          'Referer': ?_first(v, _referer),
        },
        vlc: vlc,
      );
    }
  }

  static FormatException get _broken => FormatException(
    tr(
      'the XML file is damaged or incomplete',
      'il file XML è rovinato o incompleto',
    ),
  );
}

final class _Element {
  _Element(this.name, this.values);

  final String name;

  /// Attributes and text-only children; between two equal ones the first wins.
  final Map<String, String> values;
  final options = <String>[];
  final text = StringBuffer();
}

/// Writes the M3U: every value goes through here, already on a single line.
final class _Writer {
  _Writer(this.base);

  final Uri? base;
  final _out = StringBuffer();
  Map<String, String> header = const {};
  int count = 0;

  /// Entries that are not streams: web pages, links to other lists.
  int skipped = 0;

  void add({
    required String name,
    required String url,
    bool relative = false,
    int? duration,
    String? group,
    String? logo,
    String? id,
    String? number,
    Map<String, String> attributes = const {},
    Map<String, String> headers = const {},
    Map<String, String> kodi = const {},
    Map<String, String> vlc = const {},
  }) {
    var link = url.replaceAll(' ', '%20');
    if (!ForeignList._scheme.hasMatch(link)) {
      final from = base;
      if (!relative || from == null) return;
      try {
        link = from.resolve(link).toString();
      } on FormatException {
        return;
      }
    }
    final all = {
      'tvg-id': ?id,
      'tvg-chno': ?number,
      'tvg-logo': ?logo,
      if (group != null && group.isNotEmpty) 'group-title': group,
    };
    attributes.forEach((k, v) => all[k] = v);
    // User-Agent and Referer in their most common form, the rest in the `|`
    // suffix.
    final options = {...vlc};
    final suffix = <String>[];
    headers.forEach((k, v) {
      switch (k.toLowerCase()) {
        case 'user-agent':
          options['http-user-agent'] = v;
        case 'referer' || 'referrer':
          options.remove('http-referer');
          options['http-referrer'] = v;
        default:
          suffix.add('${Uri.encodeComponent(k)}=${Uri.encodeComponent(v)}');
      }
    });
    if (suffix.isNotEmpty) {
      link += '${link.contains('|') ? '&' : '|'}${suffix.join('&')}';
    }
    _out.write('#EXTINF:${duration == null || duration <= 0 ? -1 : duration}');
    _attributes(all, _out);
    _out.write(',$name\n');
    _lines('KODIPROP', kodi);
    _lines('EXTVLCOPT', options);
    _out.write('$link\n');
    count++;
  }

  static void _attributes(Map<String, String> map, StringSink out) {
    map.forEach((k, v) {
      if (ForeignList._key.hasMatch(k)) {
        out.write(' $k="${v.replaceAll('"', "'")}"');
      }
    });
  }

  void _lines(String directive, Map<String, String> map) {
    map.forEach((k, v) {
      if (ForeignList._option.hasMatch(k)) _out.write('#$directive:$k=$v\n');
    });
  }

  @override
  String toString() {
    final out = StringBuffer('#EXTM3U');
    _attributes(header, out);
    out
      ..write('\n')
      ..write(_out);
    return out.toString();
  }
}
