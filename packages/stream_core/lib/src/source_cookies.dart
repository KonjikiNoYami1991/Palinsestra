// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

/// Cookies a source gives along the way (with a redirect or a playlist) and
/// wants back with what follows. They last as long as the channel is watched.
final class SourceCookies {
  /// By site, and then by name.
  final _all = <String, Map<String, Cookie>>{};

  void receive(Uri from, HttpClientResponse res) {
    final List<Cookie> given;
    try {
      given = res.cookies;
    } on Object {
      return; // Badly written by the server: do without.
    }
    final host = from.host.toLowerCase();
    for (final c in given) {
      final wide = c.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      // For the whole site, if the server that gave it belongs to it.
      final site = wide != null && wide.contains('.') && host.endsWith('.$wide')
          ? '.$wide'
          : host;
      (_all[site] ??= {})[c.name] = c;
    }
  }

  /// Adds them to [headers], after the ones the channel has of its own.
  void send(Uri to, HttpHeaders headers) {
    final host = to.host.toLowerCase();
    final all = [
      ...?headers[HttpHeaders.cookieHeader],
      for (final MapEntry(key: site, value: jar) in _all.entries)
        if (site == host || site.startsWith('.') && '.$host'.endsWith(site))
          for (final c in jar.values)
            if (!c.secure || to.isScheme('https')) '${c.name}=${c.value}',
    ];
    if (all.isNotEmpty) headers.set(HttpHeaders.cookieHeader, all.join('; '));
  }
}

/// [headers] without what identifies the user: for when a site sends elsewhere.
Map<String, String> withoutLogin(Map<String, String> headers) => {
  for (final MapEntry(:key, :value) in headers.entries)
    if (!const {'authorization', 'cookie'}.contains(key.toLowerCase()))
      key: value,
};
