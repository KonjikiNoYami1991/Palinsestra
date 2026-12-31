// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

/// Sharing links of the most common cloud services converted into the direct download
/// link, so a playlist or a guide shared from Google Drive, Dropbox or OneDrive is
/// added by pasting the link as it is.
/// Other addresses stay identical.
///
/// - Google Drive: `…/file/d/<id>/view` and `…/open?id=<id>` become
///   `https://drive.google.com/uc?export=download&id=<id>` (very large files
///   may ask for a confirmation that is not available here).
/// - Dropbox: `dl=0` becomes `dl=1` (old `/s/` and new `/scl/fi/` links).
/// - Nextcloud and ownCloud: `/download` is added to a sharing link
///   (`…/s/<15 letters>`).
/// - WebDAV: `webdav://` and `webdavs://` (or `dav`, `davs`) are http and https.
/// - OneDrive: the link (the short `1drv.ms` one too) goes through the sharing
///   API, `https://api.onedrive.com/v1.0/shares/u!<base64url>/root/content`.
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
    // Already a download link of the API: it is not touched.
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
