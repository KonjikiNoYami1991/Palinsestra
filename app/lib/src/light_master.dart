// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:stream_core/stream_core.dart';

/// What to open in place of an HLS channel with several qualities.
typedef LightMaster = ({String url, int choices, File? file});

/// Data saving before opening: libmpv downloads a piece of **every** quality
/// listed, even if it then plays only one, and on a slow line that is the most
/// expensive part. Here the main playlist is read first, and only the quality
/// due within [max] is handed on: its own address or, if sound and subtitles
/// are listed apart, a copy of the playlist in [folder] with only that one.
///
/// `null` = nothing to choose, or the playlist cannot be read: it is opened as
/// it is, and whatever is wrong the player will say.
Future<LightMaster?> lightMaster(
  String url,
  int max, {
  required Directory folder,
  Map<String, String> headers = const {},
  Duration patience = const Duration(seconds: 6),
}) async {
  final uri = Uri.tryParse(url);
  // Only where the address says so: asking a continuous stream to find out
  // would use up one of the connections the provider allows.
  if (uri == null ||
      !uri.isScheme('http') && !uri.isScheme('https') ||
      !uri.path.toLowerCase().contains('.m3u8')) {
    return null;
  }
  final client = NetworkOptions.client(timeout: patience);
  try {
    final (base, text) = await _read(client, uri, headers).timeout(patience);
    final found = pickHls(text, base, max);
    if (found == null) return (url: url, choices: 1, file: null);
    if (found.only case final only?) {
      return (url: '$only', choices: found.choices, file: null);
    }
    final file = File('${folder.path}${Platform.pathSeparator}main.m3u8');
    await file.writeAsString(found.text, flush: true);
    return (url: file.path, choices: found.choices, file: file);
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<(Uri, String)> _read(
  HttpClient client,
  Uri uri,
  Map<String, String> headers,
) async {
  final req = await client.getUrl(uri);
  req.headers.set('user-agent', NetworkOptions.current.userAgent);
  headers.forEach(req.headers.set);
  final res = await req.close();
  if (res.statusCode != 200) throw const FormatException();
  var base = uri;
  for (final r in res.redirects) {
    base = base.resolveUri(r.location);
  }
  final bytes = <int>[];
  await for (final part in res) {
    bytes.addAll(part);
    if (!looksLikePlaylist(bytes) && bytes.length >= 64 ||
        bytes.length > 1000000) {
      throw const FormatException();
    }
  }
  final text = utf8.decode(bytes, allowMalformed: true);
  if (!looksLikePlaylist(bytes)) throw const FormatException();
  return (base, text);
}
