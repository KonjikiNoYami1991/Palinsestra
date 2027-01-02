// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';
import 'package:stream_core/stream_core.dart';

import 'access.dart';

/// Protected channels for a page that has the official DRM module (the LG TV
/// app). The server only passes the pieces, still encrypted, and the licence
/// requests the module has made, with the headers of the source: it decrypts
/// nothing and keeps nothing, so these channels are never recorded.
final class ProtectedViewing {
  ProtectedViewing({required this.throughVpn, HttpClient? client})
    : _client =
          client ?? NetworkOptions.client(timeout: const Duration(seconds: 15));

  static const _idle = Duration(minutes: 10), _max = 50;

  /// Whether what has this route goes through a VPN.
  final bool Function(List<String> route) throughVpn;

  final HttpClient _client;
  final _open = <String, ProtectedView>{};

  /// Opens the first version of [channel] the module can play: what the page
  /// needs, never licence addresses or credentials. Not even in the address of
  /// the manifest: see [HiddenAddresses].
  Future<Map<String, Object?>> open(
    ServedChannel channel,
    PluginResolver? resolver, {
    required String viewer,
  }) async {
    StreamUnavailable? last;
    for (final v in channel.openable(resolver)) {
      try {
        final session = await NetworkOptions.via(
          v.route,
          () => _session(channel, v, resolver),
        );
        return await _keep(session, v.route, viewer, channel.id);
      } on WltvException catch (e) {
        last = StreamUnavailable(e.message);
      } on StreamUnavailable catch (e) {
        last = e;
      }
    }
    throw last ??
        StreamUnavailable(
          tr(
            'The server cannot open this channel',
            'Il server non può aprire questo canale',
          ),
        );
  }

  Future<DrmSession> _session(
    ServedChannel channel,
    ChannelVariant v,
    PluginResolver? resolver,
  ) async {
    var url = v.entry.streamUrl.trim();
    var headers = v.streamHeaders;
    var drm = v.drm;
    String? manifest = drm?.manifest;
    if (!ServedChannel.isHttp(url)) {
      final r = await resolver!.resolve(url);
      url = r.url;
      headers = {...headers, ...r.headers};
      drm = r.drm ?? drm;
      manifest = r.manifest ?? manifest;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !ServedChannel.isHttp(url) || uri.host.isEmpty) {
      throw StreamUnavailable(
        tr('Invalid channel address', 'Indirizzo del canale non valido'),
      );
    }
    final path = uri.path.toLowerCase();
    manifest ??= path.endsWith('.m3u8') ? 'hls' : 'dash';
    // Without instructions the address of the licence may be in the manifest.
    drm ??= const DrmInfo([]);
    if (manifest == 'smooth') {
      throw StreamUnavailable(
        tr(
          'Smooth Streaming channel with DRM: it cannot be played here',
          'Canale Smooth Streaming con DRM: da qui non si può vedere',
        ),
        protected: true,
      );
    }
    final usable = drm.configs.where((c) => c.system != DrmSystem.fairplay);
    if (usable.isEmpty && (drm.configs.isNotEmpty || drm.unknown != null)) {
      throw StreamUnavailable(
        tr(
          'Channel protected by a DRM this device does not have (${drm.label})',
          'Canale protetto da un DRM che questo dispositivo non ha '
              '(${drm.label})',
        ),
        protected: true,
      );
    }
    return DrmSession(
      url: url,
      headers: headers,
      title: channel.node.name,
      drm: DrmInfo(
        [...usable],
        manifest: manifest,
        manifestHeaders: drm.manifestHeaders,
        streamHeaders: drm.streamHeaders,
      ),
    );
  }

  Future<Map<String, Object?>> _keep(
    DrmSession session,
    List<String> route,
    String viewer,
    String channel,
  ) async {
    final now = DateTime.now();
    _open.removeWhere((_, v) => now.difference(v.used) > _idle);
    if (_open.length >= _max) _open.remove(_open.keys.first);
    final key = newToken(), source = Uri.parse(session.url);
    final view = ProtectedView._(viewer, channel);
    final names = HiddenAddresses(newToken().substring(0, 16));
    view.relay = DrmRelay(
      _client,
      session,
      route: route,
      // The page says which address it wants: it must not become a way into
      // the devices at home.
      allowed: (uri) async =>
          uri.origin == source.origin ||
          !await _private(uri.host, ask: !throughVpn(route)),
      onRefused: () => view.refused = true,
      names: names,
    );
    final configs = session.drm.configs;
    if (configs.isEmpty) {
      var protected = false;
      try {
        protected = await view.relay.isProtected();
      } on Object {
        // The source does not answer: the reason is that.
      }
      if (!protected) {
        throw StreamUnavailable(
          tr(
            'This channel is not protected, or its source does not answer',
            'Questo canale non è protetto, o la sua sorgente non risponde',
          ),
        );
      }
    }
    _open[key] = view;
    return {
      'kind': session.drm.manifest,
      'url': '${names.hide(source)}',
      'fetch': 'protected/$key/fetch?token=$viewer',
      'license': 'protected/$key/license?token=$viewer',
      'drm': {
        'systems': [for (final c in configs) c.system.id],
        'servers': [
          for (final c in configs)
            if (c.licenseUrl != null) c.system.id,
        ],
        'keys': {for (final c in configs) ...c.keys},
        'certificates': {for (final c in configs) c.system.id: ?c.certificate},
      },
    };
  }

  /// The channel opened with [key] by this [viewer]; `null` if it is no longer
  /// there.
  ProtectedView? operator [](({String key, String viewer}) who) {
    final v = _open[who.key];
    if (v == null || !sameToken(v.viewer, who.viewer)) return null;
    v.used = DateTime.now();
    return v;
  }

  void close() {
    _open.clear();
    _client.close(force: true);
  }

  /// [ask]: the name too is looked up. Not for what goes through a VPN: it
  /// would tell the normal network what is being watched.
  static Future<bool> _private(String host, {required bool ask}) async {
    if (InternetAddress.tryParse(host) case final a?) return isHomeAddress(a);
    if (!ask) return !host.contains('.') || host.endsWith('.local');
    final List<InternetAddress> all;
    try {
      all = await InternetAddress.lookup(host);
    } on SocketException {
      // With a VPN the name may be known only there: nothing of ours is called
      // that.
      return false;
    }
    return all.any(isHomeAddress);
  }

  /// This computer, the home network and the like.
  static bool isHomeAddress(InternetAddress a) {
    if (a.isLoopback || a.isLinkLocal || a.isMulticast) return true;
    var b = a.rawAddress;
    if (b.length == 16) {
      final mapped =
          b.take(10).every((x) => x == 0) && b[10] == 0xff && b[11] == 0xff;
      if (!mapped) return b.every((x) => x == 0) || (b[0] & 0xfe) == 0xfc;
      b = b.sublist(12);
      if (b[0] == 127 || (b[0] == 169 && b[1] == 254)) return true;
    }
    return b[0] == 0 ||
        b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 100 && b[1] >= 64 && b[1] < 128);
  }
}

/// A protected channel being watched.
final class ProtectedView {
  ProtectedView._(this.viewer, this.channel);

  final String viewer;

  /// Identifier of the channel.
  final String channel;
  late final DrmRelay relay;
  DateTime used = DateTime.now();

  /// The playlist has keys the broadcaster did not publish: they are not used.
  bool refused = false;
}
