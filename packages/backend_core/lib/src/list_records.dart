// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'list_library.dart';
import 'remote_view.dart';

/// This app's playlists as [ListRecord]s, to compare with those of another
/// device, and the other way round.
class ListRecords {
  ListRecords(this.library, this.view, this.save);

  final ListLibrary library;
  final RemoteView view;

  /// Writes to disk what [view] remembers.
  final Future<void> Function() save;

  /// Changes when something of what [read] gives may have changed.
  Object get version => (
    library.library,
    library.sources,
    Object.hashAll([
      for (final MapEntry(:key, :value) in library.groupOrder.entries)
        Object.hash(key, Object.hashAll(value)),
    ]),
  );

  /// Only the playlists another device can open: not files, derived ones,
  /// Palinsestra servers (they have a link of their own) nor those whose groups
  /// the user has not chosen yet.
  Future<List<ListRecord>> read() async {
    final out = <ListRecord>[];
    for (final s in library.sources) {
      final link = await _link(s);
      if (link == null || (await library.sourceFilter(s.id)).isPending) {
        continue;
      }
      out.add({
        'id': s.id,
        'name': s.name,
        'enabled': s.enabled,
        'link': link,
        ...await view.choices(s.id),
      });
    }
    return out;
  }

  Future<Map<String, Object?>?> _link(PlaylistSource s) async {
    if (s.kind != SourceKind.url) return null;
    final secrets = await library.backend.credentials.read(s.id);
    final url = secrets?.expand(s.location) ?? s.location;
    final u = Uri.tryParse(url);
    if (u == null ||
        !(u.isScheme('http') || u.isScheme('https')) ||
        SourceCredentials.placeholder.hasMatch(url) ||
        XtreamLogin.fromServer(url) != null) {
      return null;
    }
    if (XtreamLogin.isSource(s.location)) {
      final login = XtreamLogin.fromLink(url);
      return login == null
          ? null
          : {
              'type': 'xtream',
              'server': '${login.base}',
              'username': login.username,
              'password': login.password,
            };
    }
    return {'type': 'm3u', 'url': url};
  }

  static String _location(ListRecord r) {
    final link = r['link'];
    if (link is Map<String, Object?>) {
      if (link['type'] == 'xtream') {
        final base = XtreamLogin.parse('${link['server']}');
        if (base != null) {
          return XtreamLogin(
            base.base,
            '${link['username']}',
            '${link['password']}',
          ).apiUrl;
        }
      } else if (link['url'] case final String url
          when url.startsWith(RegExp('https?://', caseSensitive: false))) {
        return url;
      }
    }
    throw RemoteRefused(
      tr('Invalid playlist address', 'Indirizzo della playlist non valido'),
    );
  }

  static String? _name(ListRecord r) => switch (r['name']) {
    final String n when n.trim().isNotEmpty =>
      n.trim().length > 60 ? n.trim().substring(0, 60) : n.trim(),
    _ => null,
  };

  /// Adds playlist [r] and returns its identifier here.
  Future<String> create(ListRecord r, {String? id}) async {
    final made = await library.addSource(
      name: _name(r) ?? '',
      location: _location(r),
      id: id != null && RegExp(r'^[0-9a-zA-Z]{8,40}$').hasMatch(id) ? id : null,
    );
    await patch(made, {...r}..remove('link'));
    return made;
  }

  /// Changes the fields of [r] that are present.
  Future<void> patch(String id, ListRecord r) async {
    final old = library.sources.firstWhere((s) => s.id == id);
    final location = r['link'] == null ? null : _location(r);
    final enabled = switch (r['enabled']) {
      final bool b => b,
      _ => old.enabled,
    };
    final name = _name(r) ?? old.name;
    if (location != null) {
      // The old link's credentials do not go to the new one.
      await library.backend.credentials.delete(id);
    }
    if (location != null || enabled != old.enabled || name != old.name) {
      await library.editSource(
        old.copyWith(name: name, location: location, enabled: enabled),
      );
      if (location != null) await library.refreshNow(sourceId: id);
    }
    if (const ['sort', 'hidden', 'groups', 'channels'].any(r.containsKey)) {
      try {
        await view.choose(id, r);
      } on RemoteRefused {
        // Playlist that cannot be read now: the choices will arrive with the
        // next comparison.
      }
      await save();
    }
  }

  Future<void> order(List<String> ids) async {
    final all = [for (final s in library.sources) s.id];
    final wanted = [...ids.where(all.contains)];
    final next = [...wanted, ...all.where((id) => !wanted.contains(id))];
    for (final (i, id) in next.indexed) {
      if (library.sources[i].id != id) await library.placeSource(id, i);
    }
  }
}
