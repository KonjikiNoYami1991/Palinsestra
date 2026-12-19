// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'document.dart';
import 'entry.dart';

/// Formati in cui si può esportare una playlist.
///
/// Solo [original] è identico byte per byte al documento: gli altri sono
/// conversioni pensate per altri programmi e lavorano sempre su una copia.
enum M3uExportFormat {
  /// Il testo del documento così com'è.
  original('m3u'),

  /// M3U per la maggior parte dei lettori (VLC e simili): `group-title`
  /// sempre presente, User-Agent e Referer come `#EXTVLCOPT`, indirizzo
  /// senza il suffisso `|` se non servono altri header.
  standard('m3u'),

  /// M3U per Kodi (IPTV Simple Client): tutti gli header nel suffisso `|`
  /// dell'indirizzo, niente `#EXTVLCOPT:http-*` doppi, `#KODIPROP` intatti.
  kodi('m3u'),

  /// JSON leggibile da script e fogli di calcolo moderni.
  json('json'),

  /// CSV (RFC 4180, separatore virgola) con le colonne principali.
  csv('csv');

  const M3uExportFormat(this.extension);

  /// Estensione consigliata per il file, senza punto.
  final String extension;
}

/// Converte [doc] nel formato richiesto. Il documento non viene modificato.
String exportDocument(M3uDocument doc, M3uExportFormat format) =>
    switch (format) {
      M3uExportFormat.original => doc.toText(),
      M3uExportFormat.standard => _m3u(doc, kodi: false),
      M3uExportFormat.kodi => _m3u(doc, kodi: true),
      M3uExportFormat.json => _json(doc),
      M3uExportFormat.csv => _csv(doc),
    };

// Opzioni VLC che corrispondono a un header HTTP.
const _vlcHeaders = {
  'http-user-agent': 'User-Agent',
  'http-referrer': 'Referer',
  'http-referer': 'Referer',
};

M3uDocument _copy(M3uDocument doc) => M3uDocument.parseString(doc.toText());

String _m3u(M3uDocument source, {required bool kodi}) {
  final doc = _copy(source);
  if (doc.header == null) {
    doc.nodes.insert(0, M3uDocument.parseString('#EXTM3U${doc.eol}').nodes[0]);
  }
  for (final e in doc.entries) {
    final group = e.group;
    if (group != null && e.attribute('group-title') == null) {
      e.setAttribute('group-title', group);
    }
    final headers = e.httpHeaders;
    if (kodi) {
      for (final key in _vlcHeaders.keys) {
        e.removeVlcOption(key);
      }
      e.url = _withHeaders(e.streamUrl, headers);
    } else {
      final rest = Map.of(headers);
      final ua = _take(rest, 'User-Agent');
      final ref = _take(rest, 'Referer');
      for (final key in _vlcHeaders.keys) {
        e.removeVlcOption(key);
      }
      if (ua != null) e.setVlcOption('http-user-agent', ua);
      if (ref != null) e.setVlcOption('http-referrer', ref);
      // Gli header senza equivalente VLC restano nel suffisso: meglio un
      // indirizzo meno comune che un canale che smette di funzionare.
      e.url = _withHeaders(e.streamUrl, rest);
    }
  }
  return doc.toText();
}

String? _take(Map<String, String> headers, String name) {
  final key = headers.keys
      .where((k) => k.toLowerCase() == name.toLowerCase())
      .firstOrNull;
  return key == null ? null : headers.remove(key);
}

String _withHeaders(String url, Map<String, String> headers) {
  if (headers.isEmpty) return url;
  final suffix = [
    for (final MapEntry(:key, :value) in headers.entries)
      '${Uri.encodeComponent(key)}=${Uri.encodeComponent(value)}',
  ].join('&');
  return '$url|$suffix';
}

Map<String, Object?> _entryJson(M3uEntry e) => {
      'name': e.title,
      'group': e.group,
      'url': e.streamUrl,
      if (e.duration != null) 'duration': e.duration,
      'attributes': e.attributes,
      if (e.httpHeaders.isNotEmpty) 'headers': e.httpHeaders,
      if (e.kodiProps.isNotEmpty) 'kodiProps': e.kodiProps,
      if (e.vlcOptions.isNotEmpty) 'vlcOptions': e.vlcOptions,
    };

String _json(M3uDocument doc) => const JsonEncoder.withIndent('  ').convert({
      'format': 'palinsestra-playlist',
      'version': 1,
      'header': doc.headerAttributes,
      'channels': [for (final e in doc.entries) _entryJson(e)],
    });

const _csvColumns = [
  'name',
  'group',
  'tvg-id',
  'tvg-name',
  'tvg-logo',
  'tvg-chno',
  'duration',
  'url',
];

String _csv(M3uDocument doc) {
  final sb = StringBuffer()..write('${_csvColumns.join(',')}\r\n');
  for (final e in doc.entries) {
    final cells = [
      e.title,
      e.group ?? '',
      e.tvgId ?? '',
      e.tvgName ?? '',
      e.tvgLogo ?? '',
      e.tvgChno ?? '',
      e.duration ?? '',
      e.url,
    ];
    sb.write('${cells.map(_csvCell).join(',')}\r\n');
  }
  return sb.toString();
}

final _number = RegExp(r'^-?\d+(\.\d+)?$');

/// Cella CSV: tra virgolette se serve; i valori che un foglio di calcolo
/// prenderebbe per formule (`=`, `+`, `-`, `@`…) ricevono un apostrofo
/// davanti, tranne i numeri come `-1`.
String _csvCell(String value) {
  var v = value;
  if (v.isNotEmpty && '=+-@\t\r'.contains(v[0]) && !_number.hasMatch(v)) {
    v = "'$v";
  }
  if (v.contains(RegExp(r'[",\r\n]'))) {
    v = '"${v.replaceAll('"', '""')}"';
  }
  return v;
}
