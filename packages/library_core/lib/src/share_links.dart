// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

/// Link di condivisione dei servizi cloud più comuni convertiti nel link di
/// scaricamento diretto, così una playlist o una guida condivisa da Google
/// Drive, Dropbox o OneDrive si aggiunge incollando il link così com'è.
/// Gli altri indirizzi restano identici.
///
/// - Google Drive: `…/file/d/<id>/view` e `…/open?id=<id>` diventano
///   `https://drive.google.com/uc?export=download&id=<id>` (i file molto
///   grandi possono chiedere una conferma che qui non c'è).
/// - Dropbox: `dl=0` diventa `dl=1` (link vecchi `/s/` e nuovi `/scl/fi/`).
/// - Nextcloud e ownCloud: a un link di condivisione (`…/s/<15 lettere>`)
///   si aggiunge `/download`.
/// - WebDAV: `webdav://` e `webdavs://` (o `dav`, `davs`) sono http e https.
/// - OneDrive: il link (anche corto `1drv.ms`) passa dall'API di
///   condivisione, `https://api.onedrive.com/v1.0/shares/u!<base64url>/root/content`.
String directDownloadUrl(String url) {
  final text = url.trim();
  final uri = Uri.tryParse(text);
  if (uri == null || !uri.hasScheme) return url;
  final web = _webDav[uri.scheme];
  if (web != null) {
    return directDownloadUrl(web + text.substring(uri.scheme.length));
  }
  if (!uri.scheme.startsWith('http')) return url;
  if (_nextcloud.hasMatch(uri.path) && !uri.hasQuery) {
    return '${text.replaceFirst(RegExp(r'[/#]*$'), '')}/download';
  }
  final host = uri.host.toLowerCase();

  if (host == 'drive.google.com') {
    final segments = uri.pathSegments;
    final i = segments.indexOf('d');
    final id = i >= 0 && i + 1 < segments.length && segments[0] == 'file'
        ? segments[i + 1]
        : (segments.firstOrNull == 'open' ? uri.queryParameters['id'] : null);
    if (id == null || id.isEmpty) return url;
    return Uri.https('drive.google.com', '/uc', {
      'export': 'download',
      'id': id,
    }).toString();
  }

  if (host == 'dropbox.com' || host == 'www.dropbox.com') {
    final query = Map<String, String>.of(uri.queryParameters)
      ..remove('raw')
      ..['dl'] = '1';
    return uri.replace(queryParameters: query).toString();
  }

  if (host == '1drv.ms' ||
      host == 'onedrive.live.com' ||
      host.endsWith('.onedrive.live.com')) {
    // Già un link di scaricamento dell'API: non si tocca.
    if (uri.path.contains('/download')) return url;
    final encoded = base64Url.encode(utf8.encode(text)).replaceAll('=', '');
    return 'https://api.onedrive.com/v1.0/shares/u!$encoded/root/content';
  }

  return url;
}

const _webDav = {
  'webdav': 'http',
  'dav': 'http',
  'webdavs': 'https',
  'davs': 'https',
};

final _nextcloud = RegExp(r'/s/[A-Za-z0-9]{15}/?$');
