// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'lcn_data.dart';

typedef _Channels = Map<int, List<String>>;

/// Digital terrestrial numbers of a country (a file in `data/lcn/`).
class LcnCountry {
  LcnCountry._(
    this._name,
    this.updated,
    this._prefixes,
    this._channels,
    this._regions,
    this._regional,
    this._ids,
  );

  /// [FormatException] if the data is not as it should be.
  factory LcnCountry.parse(String text) => switch (jsonDecode(text)) {
    final Map<String, Object?> all &&
            {
              'name': String(),
              'updated': final String updated,
              'prefixes': final List<Object?> prefixes,
              'channels': final Map<String, Object?> channels,
              'regions': final Map<String, Object?> regions,
            }
        when prefixes.isNotEmpty &&
            prefixes.every((p) => p is String && _prefix.hasMatch(p)) =>
      LcnCountry._(
        _text(all, 'name')!,
        updated,
        prefixes.cast(),
        _read(channels),
        {
          for (final MapEntry(:key, :value) in regions.entries)
            key: switch (value) {
              {
                'name': String(),
                'channels': final Map<String, Object?> channels,
              }
                  when _key.hasMatch(key) =>
                (
                  name: _text(value, 'name')!,
                  only: value['only'] == true,
                  channels: _read(channels),
                ),
              _ => throw FormatException(
                tr('invalid region', 'regione non valida'),
              ),
            },
        },
        _text(all, 'regional'),
        [
          if (all['ids'] case final List<Object?> ids)
            ...ids.whereType<String>(),
        ],
      ),
    _ => throw FormatException(tr('invalid table', 'tabella non valida')),
  };

  /// In the data the texts are Italian; the English one is next to them,
  /// `name_en`, if it differs.
  static (String, String)? _text(Map<Object?, Object?> all, String field) =>
      switch ((all['${field}_en'], all[field])) {
        (final String en, final String it) => (en, it),
        (_, final String it) => (it, it),
        _ => null,
      };

  static final _prefix = RegExp(r'^[a-z ]+$');
  static final _key = RegExp(r'^[a-z0-9-]+$');
  static final _number = RegExp(r'^[1-9]\d{0,2}$');

  static _Channels _read(Map<String, Object?> data) => {
    for (final MapEntry(:key, :value) in data.entries)
      int.parse(
        _number.stringMatch(key) ??
            (throw FormatException(tr('invalid number', 'numero non valido'))),
      ): switch (value) {
        final List<Object?> names when names.every((n) => n is String) =>
          names.cast(),
        _ => throw FormatException(tr('invalid names', 'nomi non validi')),
      },
  };

  final (String, String) _name;
  String get name => trPair(_name);
  final String updated;
  final List<String> _prefixes;
  final _Channels _channels;
  final Map<String, ({(String, String) name, bool only, _Channels channels})>
  _regions;

  /// Why there are no regional numbers, when there are none.
  String? get regional => _regional == null ? null : trPair(_regional);
  final (String, String)? _regional;

  /// Countries of the `tvg-id`s that have a number here, besides this one.
  final List<String> _ids;
}

/// Numbers of a country, with those of a region if given.
class LcnTable {
  LcnTable._(String code, LcnCountry country, String? region)
    : _prefix = RegExp('^(${country._prefixes.join('|')}) '),
      _ids = {code, ...country._ids} {
    // Local numbers win over national ones.
    final r = country._regions[region];
    if (r != null) _add(r.channels);
    // Some territories have a numbering all of their own (overseas France).
    if (r == null || !r.only) _add(country._channels);
  }

  static const _normalizer = NameNormalizer();
  static final _idEnd = RegExp(r'\.([a-z]{2})(@.*)?$', caseSensitive: false);

  final RegExp _prefix;
  final Set<String> _ids;
  final _names = <String, int>{};
  final _starts = <(String, int)>[];

  void _add(_Channels channels) {
    for (final MapEntry(key: number, value: names) in channels.entries) {
      for (final name in names) {
        final key = _normalizer.channelKey(name);
        if (name.endsWith('*')) {
          _starts.add((key, number));
        } else if (key.isNotEmpty) {
          _names.putIfAbsent(key, () => number);
        }
      }
    }
  }

  /// Number of a channel, from the name and then from the `tvg-id`; `null` if
  /// there is none.
  ///
  /// A channel that the playlist says is from another country (`Boing.es`) does
  /// not take the number of its namesake here. And the `tvg-id` is not enough
  /// for one with a longer name: "Sportitalia Plus" with `Sportitalia.it` is
  /// another channel, perhaps web-only, and stays without a number.
  int? of(String name, [String? tvgId]) {
    final plain = _normalizer.channelKey(name);
    final id = tvgId ?? '';
    final country = _idEnd.firstMatch(id)?[1]?.toLowerCase();
    if (country != null && !_ids.contains(country)) return null;
    final fromId = _normalizer.channelKey(id.replaceFirst(_idEnd, ''));
    for (final key in [
      plain,
      // `IT: Rai 1`: the country in front is not part of the name.
      plain.replaceFirst(_prefix, ''),
      if (!plain.startsWith('$fromId ')) fromId,
    ]) {
      if (_names[key] case final n?) return n;
      for (final (start, n) in _starts) {
        if (key == start || key.startsWith('$start ')) return n;
      }
    }
    return null;
  }
}

/// Digital terrestrial numbers (LCN), by country and region.
///
/// Same rules as in the app for LG TVs (`tv/webos/service/lcn.js`). The
/// included copy always works; if the repository answers the more recent data
/// is used.
class Lcn {
  Lcn({String? url, this.log}) : _url = Uri.parse(url ?? _latest);

  final void Function(String message)? log;

  // Public repository: it answers without a login. Without network the included
  // copy is used.
  static const _latest =
      'https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/'
      'data/lcn/';
  static const _maxBytes = 1000000;

  static final _sort = RegExp(r'^lcn:([a-z]{2})(?:/([a-z0-9-]+))?$');

  final Uri _url;
  final _tables = <String, LcnTable?>{};
  DateTime? _asked;

  late final Map<String, LcnCountry> _countries = {
    for (final MapEntry(:key, :value) in lcnData.entries)
      key: LcnCountry.parse(value),
  };

  /// Is `sort` an order by LCN: `lcn:it` (national) or `lcn:it/lazio`?
  static bool isLcn(Object? sort) => sort is String && _sort.hasMatch(sort);

  /// Numbers of the order [sort]; `null` if it is not by LCN or the country
  /// does not exist.
  LcnTable? table(String? sort) {
    final m = _sort.firstMatch(sort ?? '');
    if (m == null) return null;
    return _tables[sort!] ??= switch (_countries[m[1]]) {
      final country? => LcnTable._(m[1]!, country, m[2]),
      null => null,
    };
  }

  /// Countries without numbering, with the reason: `[{name, note}]`.
  List<Map<String, Object?>> get unnumbered => _unnumbered(_none);
  Object? _none = jsonDecode(lcnUnnumbered);

  static List<Map<String, Object?>> _unnumbered(Object? all) => [
    if (all case final List<Object?> all)
      for (final c in all)
        if (c case {'name': final String name, 'note': final String note})
          {
            'name': tr(c['name_en'] as String? ?? name, name),
            'note': tr(c['note_en'] as String? ?? note, note),
          },
  ];

  /// Orders to offer, country by country: the first is the national one. `note`
  /// says why the regions are missing.
  List<Map<String, Object?>> options() => [
    for (final MapEntry(key: code, value: c) in _countries.entries)
      {
        'name': c.name,
        'note': ?(c._regions.isEmpty ? c.regional : null),
        'items': [
          {
            'sort': 'lcn:$code',
            'name': tr('${c.name} (national)', '${c.name} (nazionale)'),
          },
          for (final MapEntry(:key, :value) in c._regions.entries)
            {'sort': 'lcn:$code/$key', 'name': trPair(value.name)},
        ],
      },
  ];

  /// Looks for more recent numbers, at most once a day. Silently.
  Future<void> update() async {
    final now = DateTime.now();
    if (_asked case final last?
        when now.difference(last) < const Duration(days: 1)) {
      return;
    }
    _asked = now;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final index = jsonDecode(await _read(client, 'index'));
      if (index case {'countries': final List<Object?> all}) {
        for (final c in all) {
          if (c case {'code': final String code, 'updated': final String date}
              when RegExp(r'^[a-z]{2}$').hasMatch(code) &&
                  date.compareTo(_countries[code]?.updated ?? '') > 0) {
            final text = await _read(client, code);
            // The index's hash, if there is one, must match.
            if (c['sha256'] case final String sum
                when '${sha256.convert(utf8.encode(text))}' != sum) {
              throw FormatException(tr('checksum differs', 'impronta diversa'));
            }
            _countries[code] = LcnCountry.parse(text);
            _tables.clear();
          }
        }
        if (index['unnumbered'] case final List<Object?> none) {
          _none = none;
        }
      }
    } on Exception catch (e) {
      log?.call(
        tr(
          'LCN numbers not updated: ${e.runtimeType}',
          'Numeri LCN non aggiornati: ${e.runtimeType}',
        ),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _read(HttpClient client, String name) async {
    final res = await (await client.getUrl(_url.resolve('$name.json')))
        .close()
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 5))) {
      bytes.add(chunk);
      if (bytes.length > _maxBytes) {
        throw HttpException(tr('too much data', 'troppi dati'));
      }
    }
    return utf8.decode(bytes.takeBytes());
  }
}
