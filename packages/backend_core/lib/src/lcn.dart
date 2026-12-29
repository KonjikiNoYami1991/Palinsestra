// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:library_core/library_core.dart';

import 'lcn_data.dart';

typedef _Channels = Map<int, List<String>>;

/// Numeri del digitale terrestre di un paese (un file di `data/lcn/`).
class LcnCountry {
  LcnCountry._(
    this.name,
    this.updated,
    this._prefixes,
    this._channels,
    this._regions,
    this.regional,
    this._ids,
  );

  /// [FormatException] se i dati non sono come devono.
  factory LcnCountry.parse(String text) => switch (jsonDecode(text)) {
    final Map<String, Object?> all &&
            {
              'name': final String name,
              'updated': final String updated,
              'prefixes': final List<Object?> prefixes,
              'channels': final Map<String, Object?> channels,
              'regions': final Map<String, Object?> regions,
            }
        when prefixes.isNotEmpty &&
            prefixes.every((p) => p is String && _prefix.hasMatch(p)) =>
      LcnCountry._(
        name,
        updated,
        prefixes.cast(),
        _read(channels),
        {
          for (final MapEntry(:key, :value) in regions.entries)
            key: switch (value) {
              {
                'name': final String name,
                'channels': final Map<String, Object?> channels,
              }
                  when _key.hasMatch(key) =>
                (
                  name: name,
                  only: value['only'] == true,
                  channels: _read(channels),
                ),
              _ => throw const FormatException('regione non valida'),
            },
        },
        all['regional'] is String ? all['regional']! as String : null,
        [
          if (all['ids'] case final List<Object?> ids)
            ...ids.whereType<String>(),
        ],
      ),
    _ => throw const FormatException('tabella non valida'),
  };

  static final _prefix = RegExp(r'^[a-z ]+$');
  static final _key = RegExp(r'^[a-z0-9-]+$');
  static final _number = RegExp(r'^[1-9]\d{0,2}$');

  static _Channels _read(Map<String, Object?> data) => {
    for (final MapEntry(:key, :value) in data.entries)
      int.parse(
        _number.stringMatch(key) ??
            (throw const FormatException('numero non valido')),
      ): switch (value) {
        final List<Object?> names when names.every((n) => n is String) =>
          names.cast(),
        _ => throw const FormatException('nomi non validi'),
      },
  };

  final String name;
  final String updated;
  final List<String> _prefixes;
  final _Channels _channels;
  final Map<String, ({String name, bool only, _Channels channels})> _regions;

  /// Perché non ci sono numeri regionali, quando non ce ne sono.
  final String? regional;

  /// Paesi dei `tvg-id` che qui hanno un numero, oltre a questo.
  final List<String> _ids;
}

/// Numeri di un paese, con quelli di una regione se indicata.
class LcnTable {
  LcnTable._(String code, LcnCountry country, String? region)
    : _prefix = RegExp('^(${country._prefixes.join('|')}) '),
      _ids = {code, ...country._ids} {
    // I numeri locali vincono su quelli nazionali.
    final r = country._regions[region];
    if (r != null) _add(r.channels);
    // Certi territori hanno una numerazione tutta loro (Francia d'oltremare).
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

  /// Numero di un canale, dal nome e poi dal `tvg-id`; `null` se non c'è.
  ///
  /// Un canale che la playlist dice di un altro paese (`Boing.es`) non prende
  /// il numero dell'omonimo di qui. E il `tvg-id` non basta a chi ha un nome
  /// più lungo: «Sportitalia Plus» con `Sportitalia.it` è un altro canale,
  /// magari solo sul web, e resta senza numero.
  int? of(String name, [String? tvgId]) {
    final plain = _normalizer.channelKey(name);
    final id = tvgId ?? '';
    final country = _idEnd.firstMatch(id)?[1]?.toLowerCase();
    if (country != null && !_ids.contains(country)) return null;
    final fromId = _normalizer.channelKey(id.replaceFirst(_idEnd, ''));
    for (final key in [
      plain,
      // `IT: Rai 1`: il paese davanti non fa parte del nome.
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

/// Numeri del digitale terrestre (LCN), per paese e regione.
///
/// Stesse regole dell'app per le TV LG (`tv/webos/service/lcn.js`). La copia
/// inclusa vale sempre; se il repository risponde si usano i dati più recenti.
class Lcn {
  Lcn({String? url, this.log}) : _url = Uri.parse(url ?? _latest);

  final void Function(String message)? log;

  // Repository pubblico: risponde senza accesso. Senza rete vale la copia inclusa.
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

  /// `sort` è un ordine per LCN: `lcn:it` (nazionale) o `lcn:it/lazio`?
  static bool isLcn(Object? sort) => sort is String && _sort.hasMatch(sort);

  /// Numeri dell'ordine [sort]; `null` se non è per LCN o il paese non c'è.
  LcnTable? table(String? sort) {
    final m = _sort.firstMatch(sort ?? '');
    if (m == null) return null;
    return _tables[sort!] ??= switch (_countries[m[1]]) {
      final country? => LcnTable._(m[1]!, country, m[2]),
      null => null,
    };
  }

  /// Paesi senza numerazione, con il perché: `[{name, note}]`.
  late List<Map<String, Object?>> unnumbered = _unnumbered(
    jsonDecode(lcnUnnumbered),
  );

  static List<Map<String, Object?>> _unnumbered(Object? all) => [
    if (all case final List<Object?> all)
      for (final c in all)
        if (c case {'name': final String name, 'note': final String note})
          {'name': name, 'note': note},
  ];

  /// Ordini da proporre, paese per paese: il primo è il nazionale. `note` dice
  /// perché mancano le regioni.
  List<Map<String, Object?>> options() => [
    for (final MapEntry(key: code, value: c) in _countries.entries)
      {
        'name': c.name,
        'note': ?(c._regions.isEmpty ? c.regional : null),
        'items': [
          {'sort': 'lcn:$code', 'name': '${c.name} (nazionale)'},
          for (final MapEntry(:key, :value) in c._regions.entries)
            {'sort': 'lcn:$code/$key', 'name': value.name},
        ],
      },
  ];

  /// Cerca numeri più recenti, al massimo una volta al giorno. In silenzio.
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
            // L'impronta dell'indice, se c'è, deve tornare.
            if (c['sha256'] case final String sum
                when '${sha256.convert(utf8.encode(text))}' != sum) {
              throw const FormatException('impronta diversa');
            }
            _countries[code] = LcnCountry.parse(text);
            _tables.clear();
          }
        }
        if (index['unnumbered'] case final List<Object?> none) {
          unnumbered = _unnumbered(none);
        }
      }
    } on Exception catch (e) {
      log?.call('Numeri LCN non aggiornati: ${e.runtimeType}');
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
      if (bytes.length > _maxBytes) throw const HttpException('troppi dati');
    }
    return utf8.decode(bytes.takeBytes());
  }
}
