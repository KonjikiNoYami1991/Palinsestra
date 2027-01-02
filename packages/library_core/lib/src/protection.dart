// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'model.dart';
import 'wltv.dart';

import 'package:storage_core/language.dart';

/// What is known about a channel's DRM **before** opening it, from the best
/// case to the worst.
enum Protection {
  /// Nothing says it is protected.
  free,

  /// It is only known after opening it: never to be passed off as free.
  maybe,

  /// Protected: it plays only where the official module is, never recorded.
  protected;

  /// Attribute the Palinsestra server adds to its playlist, for the apps that
  /// use it.
  static const attribute = 'x-palinsestra-drm';

  /// Value in the APIs and in [attribute]; `null` = free, not written.
  String? get code => switch (this) {
    free => null,
    maybe => 'maybe',
    protected => 'yes',
  };

  static Protection fromCode(String? code) => switch (code) {
    'yes' => protected,
    'maybe' => maybe,
    _ => free,
  };

  /// Short mark (`null` = no mark): different also in the text, not only in
  /// the colour.
  String? get mark => switch (this) {
    free => null,
    maybe => 'DRM?',
    protected => 'DRM',
  };

  /// Text for the user (`null` = nothing to say).
  String? get explanation => switch (this) {
    free => null,
    maybe => tr(
      'Perhaps protected (DRM): it is found out the first time you open it',
      'Forse protetto (DRM): si scopre la prima volta che lo apri',
    ),
    protected => tr(
      'Protected (DRM): it plays only where the official module is present, '
          'it is recorded only from an unprotected version, if there is one',
      'Protetto (DRM): si guarda solo dove c\'è il modulo ufficiale, '
          'non si registra, se non da una versione libera',
    ),
  };
}

/// The WorldLiveTV links of [library], by channel name: what a Palinsestra server
/// cannot relay (protected channels) may be in a playlist of this app too.
Map<String, String> wltvLinks(ChannelLibrary library) {
  final links = <String, String>{};
  for (final c in library.allChannels) {
    for (final v in c.variants) {
      final url = v.entry.streamUrl;
      if (isWltvUrl(url)) links.putIfAbsent(v.nameKey, () => url);
    }
  }
  return links;
}

/// Remembers which `plugin://` links turned out to be protected.
///
/// The playlist does not say it and resolving every channel would mean knocking
/// on every broadcaster's door: so the outcome of each opening is remembered
/// (a later opening corrects it), and for the rest it is enough to know which
/// broadcasters of the WorldLiveTV component never use a licence.
class ProtectionMemory {
  ProtectionMemory([this.file]) {
    _load();
  }

  /// The one in use in this process.
  static ProtectionMemory current = ProtectionMemory();

  /// Where it is kept (`null` = only in memory).
  final File? file;

  static const _max = 5000;
  final _links = <String, bool>{};
  Set<String>? _free;
  final _changes = StreamController<void>.broadcast(sync: true);

  /// Something new is known: the marks must be redrawn.
  Stream<void> get changes => _changes.stream;

  /// The component has already said which broadcasters never use a licence.
  bool get knowsBroadcasters => _free != null;

  Protection of(String url) => switch (_links[_key(url)]) {
    true => Protection.protected,
    false => Protection.free,
    null =>
      _free?.contains(broadcasterOf(url)) ?? false
          ? Protection.free
          : Protection.maybe,
  };

  /// [url], marked as “perhaps protected” by whoever gave the playlist, has
  /// already played without protection.
  bool provenFree(String url) => _links[_key(url)] == false;

  /// Outcome of an opening.
  void learn(String url, {required bool protected}) {
    final key = _key(url);
    if (_links[key] == protected) return;
    _links
      ..remove(key)
      ..[key] = protected;
    while (_links.length > _max) {
      _links.remove(_links.keys.first);
    }
    _changed();
  }

  /// Broadcasters that never use a licence.
  void learnBroadcasters(Set<String> free) {
    final old = _free;
    if (old != null && old.length == free.length && old.containsAll(free)) {
      return;
    }
    _free = free;
    _changed();
  }

  /// Asks [component], only if it is needed for [library] and not known yet,
  /// which broadcasters never use a licence. It opens no channel.
  Future<void> prepare(ChannelLibrary library, WltvCatalog component) async {
    if (knowsBroadcasters) return;
    final needed = library.allChannels.any(
      (c) => c.variants.any((v) => isWltvUrl(v.entry.streamUrl)),
    );
    // The component, once ready, tells it by itself (see [WltvClient]).
    if (needed) await component.check();
  }

  /// `rai` from `plugin://plugin.video.wltvhelper/?play/rai/Rai 1`; `null` for
  /// the channels without a broadcaster of their own.
  static String? broadcasterOf(String url) {
    final m = _broadcaster.firstMatch(_key(url));
    return m?.group(1);
  }

  static final _broadcaster = RegExp(
    r'^plugin://plugin\.video\.wltvhelper/*\??/*(?:play|webcam)/([A-Za-z0-9_]+)/',
    caseSensitive: false,
  );

  /// Without the headers after `|`: they do not change the protection. Of web
  /// addresses not even what follows `?`, which can hold a token: this goes to
  /// the disk in clear.
  static String _key(String url) {
    final link = url.trim().split('|').first;
    return link.startsWith('http') ? link.split('?').first : link;
  }

  void _changed() {
    _save();
    _changes.add(null);
  }

  void _load() {
    try {
      final data = jsonDecode(file!.readAsStringSync()) as Map;
      if (data['links'] case final Map<String, Object?> links) {
        for (final MapEntry(:key, :value) in links.entries) {
          if (value is bool) _links[key] = value;
        }
      }
      if (data['free'] case final List<Object?> free) {
        _free = {for (final name in free) '$name'};
      }
    } on Object {
      // No file, or unreadable: it is learned again.
    }
  }

  void _save() {
    final file = this.file;
    if (file == null) return;
    try {
      File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({'links': _links, 'free': ?_free?.toList()}),
          flush: true,
        )
        ..renameSync(file.path);
    } on FileSystemException {
      // Full or read-only disk: it stays in memory.
    }
  }
}
