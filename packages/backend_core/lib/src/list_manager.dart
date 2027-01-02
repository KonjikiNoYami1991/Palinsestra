// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart' show EpgSource;
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'backend.dart';
import 'guide_sources.dart';
import 'import_drafts.dart';
import 'list_library.dart';
import 'remote_view.dart';
import 'services.dart';

/// What the `tv/remote/` page can do with the playlists of [library]: the same
/// requests as the app for LG TVs (`tv/webos/service/remote.js`).
class ListManager {
  ListManager(
    this.library,
    this.view, {
    required this.device,
    required this.save,
    this.vpn,
    this.saver,
    this.log,
    GuideSources? guideSources,
  }) : guideSources = guideSources ?? GuideSources();

  final ListLibrary library;
  final RemoteView view;

  /// The guides to choose from, by country.
  final GuideSources guideSources;

  /// How it introduces itself in the page title.
  final String device;

  /// Writes to disk what [view] remembers.
  final Future<void> Function() save;

  /// The VPNs to manage from the same page; `null` if not possible here.
  final Map<String, Object?>? Function()? vpn;

  /// Data saving (`max`, and `mobile` where the system knows which networks are
  /// metered); `null` if it is not set from here.
  final Map<String, Object?>? Function()? saver;
  final void Function(String message)? log;

  /// The choices of what to import under way.
  late final _imports = ImportDrafts(library);

  bool _busy = false;

  /// Recent changes: `op` → outcome.
  final _done = <String, Future<void>>{};
  ChannelLibrary? _followed;
  bool _following = false;

  /// Runs [action] and tells what the state is afterwards. If the network
  /// hiccups the page sends the same request again, with the same `op`: it must
  /// not run twice.
  Future<Map<String, Object?>> run(
    Future<void> Function(Map<String, Object?> data) action,
    Map<String, Object?> data,
  ) async {
    final op = data['op'];
    var work = _done[op];
    if (work == null) {
      if (_busy) {
        throw RemoteRefused(
          tr(
            'Still making the previous change',
            'Sto ancora facendo la modifica di prima',
          ),
        );
      }
      _busy = true;
      // Inside a future: an action refused at once must not leave it busy.
      work = Future.sync(() => action(data))
          .whenComplete(() => _busy = false)
          // At once, while it is known who made the change.
          .then((_) => view.history?.flush());
      if (op is String) _done[op] = work;
      if (_done.length > 20) _done.remove(_done.keys.first);
    }
    await work;
    return state();
  }

  /// To be called when the library changes: new channels of the playlists in
  /// LCN order get their number.
  void follow() {
    final now = library.library;
    if (_following || _busy || view.lists.isEmpty) return;
    if (identical(now, _followed)) return;
    _following = true;
    // Later: the notifier is still notifying the others.
    Timer.run(() async {
      try {
        await view.follow();
      } on Object catch (e) {
        log?.call(
          tr(
            'LCN numbers not updated: ${e.runtimeType}',
            'Numeri LCN non aggiornati: ${e.runtimeType}',
          ),
        );
      }
      _followed = library.library;
      _following = false;
    });
  }

  /// Reads: groups and channels of a playlist.
  Future<Object?>? read(String path, Map<String, Object?> data) =>
      switch (path) {
        '/api/groups' => view.groups(_find(data).id, data),
        '/api/channels' => view.channels(_find(data).id, data),
        // Choosing is not a change yet: that is `/api/choose`.
        '/api/import' => _imports.step(_find(data).id, data),
        '/api/settings' => _settings(_find(data)),
        '/api/guideSources' => library.guides().then(guideSources.countries),
        '/api/guideCheck' => guideSources.check(data['ids']),
        '/api/history' => view.history?.list(data),
        '/api/export' => _export(_find(data), data),
        '/api/compare' => view.history?.compared(data),
        _ => null,
      };

  /// The change requested with [path], to run one at a time; `null` if it does
  /// not exist.
  Future<void> Function(Map<String, Object?> data)? action(String path) =>
      switch (path) {
        '/api/add' => _add,
        '/api/choose' => (data) => _imports.save(_find(data).id, data),
        '/api/edit' => _edit,
        '/api/move' => _move,
        '/api/remove' => _remove,
        '/api/refresh' => _refresh,
        '/api/show' => (data) => view.show(_find(data).id, data),
        '/api/place' => _place,
        '/api/sort' => _sort,
        '/api/number' => _number,
        '/api/rules' => _rules,
        '/api/guides' => _guides,
        '/api/restore' => view.history?.restored,
        '/api/keep' => view.history?.keep,
        _ => null,
      };

  static bool _isXtream(PlaylistSource s) =>
      s.kind == SourceKind.url && XtreamLogin.isSource(s.location);

  /// What is visible from outside: never full addresses, users or passwords.
  Map<String, Object?> state() => {
    'device': device,
    'guide': false,
    // Whoever manages from outside may be older, or newer: this tells them
    // whether `settings`, `number`, `rules` and `guides` are here too.
    'settings': true,
    // `import` and `choose`: what to import, before or after adding.
    'import': true,
    'loading': library.loading,
    'orders': view.lcn.options(),
    'unnumbered': view.lcn.unnumbered,
    'history': view.history != null,
    // `show` takes several groups together (`keys`).
    'several': true,
    'export': true,
    'vpn': vpn?.call(),
    'saver': ?saver?.call(),
    'lists': [
      for (final s in library.sources)
        {
          'id': s.id,
          'name': s.name,
          'type': switch (s.kind) {
            SourceKind.url => _isXtream(s) ? 'xtream' : 'm3u',
            _ => 'other',
          },
          'where': switch (s.kind) {
            SourceKind.url => Uri.tryParse(s.location)?.host ?? '',
            SourceKind.file => tr('File on the device', 'File sul dispositivo'),
            SourceKind.derived => tr('Derived playlist', 'Playlist derivata'),
          },
          'enabled': s.enabled,
          if (library.isPending(s.id)) 'pending': true,
          'count': library.statusOf(s.id)?.entries,
          'error': library.errors[s.id],
          'sort': view.sortOf(s.id),
          ...?view.ruleOf?.call(RouteTarget.source(s.id)),
        },
    ],
  };

  static String _text(Map<String, Object?> data, String key, [int max = 2000]) {
    final v = data[key];
    if (v is! String) return '';
    final text = v.trim();
    return text.length > max ? text.substring(0, max) : text;
  }

  static String _link(Map<String, Object?> data) {
    final url = _text(data, 'url');
    if (!isRemoteUrl(directDownloadUrl(url))) {
      throw RemoteRefused(
        tr(
          'The link must start with http://, https://, ftp:// or ftps://',
          'Il link deve cominciare con http://, https://, ftp:// o ftps://',
        ),
      );
    }
    return url;
  }

  /// A link to a YouTube channel is read before adding it: this gives its name
  /// and the link that always leads there. The others stay as they are.
  static Future<({String name, String link})> youtube(
    String link,
    String name,
  ) async {
    if (!YoutubeChannel.isLink(link)) return (name: name, link: link);
    try {
      final c = await YoutubeChannel.read(link, name: name);
      return (name: name.isEmpty ? c.title : name, link: c.link);
    } on YoutubeException catch (e) {
      throw RemoteRefused(e.message);
    } on Exception {
      throw RemoteRefused(
        tr('YouTube does not answer', 'YouTube non risponde'),
      );
    }
  }

  static XtreamLogin xtreamLogin(
    String server,
    String username,
    String password,
  ) {
    final parsed = XtreamLogin.parse(server);
    if (parsed == null) {
      throw RemoteRefused(
        tr('Invalid server address', 'Indirizzo del server non valido'),
      );
    }
    if (username.isEmpty || password.isEmpty) {
      throw RemoteRefused(
        tr('User and password are needed', 'Servono utente e password'),
      );
    }
    return XtreamLogin(parsed.base, username, password);
  }

  PlaylistSource _find(Map<String, Object?> data) =>
      library.sources.where((s) => s.id == data['id']).firstOrNull ??
      (throw RemoteRefused(
        tr('This playlist is no longer there', 'Questa playlist non c\'è più'),
      ));

  // ------------------------------------------------------- settings of one

  /// Besides name, link and order: never the address of the guides or the
  /// passwords.
  Future<Map<String, Object?>> _settings(PlaylistSource s) async {
    final status = library.statusOf(s.id);
    final url = s.kind == SourceKind.url;
    final names = {for (final x in library.sources) x.id: x.name};
    return {
      'every': s.refreshInterval?.inMinutes ?? 0,
      if (url) 'adaptive': s.adaptive,
      if (url) 'agent': s.userAgent ?? '',
      'login': url && !_isXtream(s),
      // Older devices do not have the choice of the guides by country.
      'guideSources': true,
      // And do not remove several guides together.
      'removeGuides': true,
      'updated': status?.updatedAt?.millisecondsSinceEpoch,
      'checked': status?.checkedAt?.millisecondsSinceEpoch,
      'fresh':
          (await library.sourceFilter(s.id)).newGroups ==
          NewGroupPolicy.include,
      'rules': [
        for (final r in await library.backend.sourceRules(s.id)) r.toJson(),
      ],
      'guides': [
        for (final g in await library.guides())
          if (!AppServices.isPlaylistGuide(g.name))
            {'name': g.name, 'mine': true, ..._guideState(g)}
          else if (g.name.split(':')[1] == s.id)
            {
              'name': tr(
                'From the playlist ${names[s.id]}',
                'Dalla playlist ${names[s.id]}',
              ),
              'mine': false,
              ..._guideState(g),
            },
      ],
    };
  }

  /// The playlist as seen here, to make a file of it. Without `credentials` the
  /// addresses lose users and passwords, and `secrets` says how many channels
  /// had them: whoever downloads must know that the file may not work. `full`
  /// tells the page whether it can also ask for the complete file.
  Future<Map<String, Object?>> _export(
    PlaylistSource s,
    Map<String, Object?> data,
  ) async {
    final all = library.library;
    if (!s.enabled || all == null) {
      throw RemoteRefused(
        tr(
          'Turn the playlist on and wait until it is loaded, then try again',
          'Accendi la playlist e aspetta che sia caricata, poi riprova',
        ),
      );
    }
    final doc = documentAsSeen(
      all,
      s.id,
      groupOrder: library.groupOrder,
      numbers: library.numbers,
    );
    final count = doc.entries.length;
    if (count == 0) {
      throw RemoteRefused(
        tr(
          'There is no visible channel to export',
          'Non c\'è nessun canale visibile da esportare',
        ),
      );
    }
    final clean = withoutCredentials(doc);
    return {
      'name': s.name,
      'count': count,
      'secrets': clean.secrets,
      'full': data['full'] != false,
      'text': (data['credentials'] == true ? doc : clean.document).toText(),
    };
  }

  static Map<String, Object?> _guideState(EpgSource g) => {
    'updated': g.importedAt?.millisecondsSinceEpoch,
    'error': ?g.error,
  };

  /// Gives channel `key` of `group` a number, or gives back the list's. A
  /// number belongs to one channel only.
  Future<void> _number(Map<String, Object?> data) async {
    final group = data['group'], key = data['key'];
    final found = group is String && key is String
        ? view.channelTarget(_find(data).id, group, key)
        : null;
    if (found == null) {
      throw RemoteRefused(
        tr(
          'This channel is hidden: show it first',
          'Questo canale non si vede: prima mostralo',
        ),
      );
    }
    final n = data['number'];
    if (n != null && (n is! int || n < 1 || n > 99999)) {
      throw RemoteRefused(
        tr('The number goes from 1 to 99999', 'Il numero va da 1 a 99999'),
      );
    }
    library.setNumbers({
      for (final MapEntry(key: k, :value) in library.numbers.entries)
        if (k != key && value != n) k: value,
      if (n is int) key! as String: n,
    });
    // Without a number of its own it takes the LCN one again, if the list uses
    // it.
    if (n == null) await view.follow();
  }

  /// The playlist's rules, all together.
  Future<void> _rules(Map<String, Object?> data) async {
    final rules = [
      if (data['rules'] case final List<Object?> all)
        for (final r in all.take(200))
          SourceRule.fromJson(r) ??
              (throw RemoteRefused(tr('Invalid rule', 'Regola non valida'))),
    ];
    for (final r in rules) {
      if (!r.isValid || r.pattern.length > 500 || r.target.length > 200) {
        throw RemoteRefused(
          tr(
            'The text of the rule is not valid',
            'Il testo della regola non è valido',
          ),
        );
      }
    }
    await library.setSourceRules(_find(data).id, rules);
  }

  /// Adds a guide (`url`, `name`), those chosen by country (`pick`), or removes
  /// those called `remove` (one name or several).
  Future<void> _guides(Map<String, Object?> data) async {
    if (data['pick'] case final pick?) return guideSources.add(pick, library);
    final remove = switch (data['remove']) {
      final List<Object?> all => all.whereType<String>().toSet(),
      _ => {_text(data, 'remove', 200)}..remove(''),
    };
    if (remove.isNotEmpty) {
      final found = [
        for (final g in await library.guides())
          if (remove.contains(g.name) && !AppServices.isPlaylistGuide(g.name))
            g.name,
      ];
      if (found.isEmpty) {
        throw RemoteRefused(
          tr('This guide is no longer there', 'Questa guida non c\'è più'),
        );
      }
      for (final name in found) {
        await library.removeGuide(name);
      }
      return;
    }
    final problem = await library.addGuide(
      name: _text(data, 'name', 60),
      location: _link(data),
    );
    if (problem != null) throw RemoteRefused(problem);
  }

  Future<void> _add(Map<String, Object?> data) async {
    final name = _text(data, 'name', 60);
    final choose = data['choose'] == true;
    if (data['type'] == 'xtream') {
      final login = xtreamLogin(
        _text(data, 'server'),
        _text(data, 'username', 200),
        _text(data, 'password', 200),
      );
      await login.check();
      await library.addSource(
        name: name.isEmpty ? login.base.host : name,
        location: login.apiUrl,
        choose: choose,
      );
    } else {
      final found = await youtube(_link(data), name);
      await library.addSource(
        name: found.name,
        location: found.link,
        choose: choose,
      );
    }
  }

  Future<void> _edit(Map<String, Object?> data) async {
    final old = _find(data);
    final name = _text(data, 'name', 60);
    final enabled = data['enabled'];
    String? location;
    var secrets = false;
    if (_isXtream(old)) {
      final server = _text(data, 'server');
      final username = _text(data, 'username', 200);
      final password = _text(data, 'password', 200);
      // A new server must not receive the old one's password.
      if (server.isNotEmpty && (username.isEmpty || password.isEmpty)) {
        throw RemoteRefused(
          tr(
            'If you change the server type user and password too',
            'Se cambi il server scrivi anche utente e password',
          ),
        );
      }
      if (server.isNotEmpty || username.isNotEmpty || password.isNotEmpty) {
        final saved = await library.backend.credentials.read(old.id);
        final login = xtreamLogin(
          server.isEmpty ? old.location : server,
          username.isEmpty ? saved?.username ?? '' : username,
          password.isEmpty ? saved?.password ?? '' : password,
        );
        await login.check();
        location = login.apiUrl;
      }
    } else if (old.kind == SourceKind.url && _text(data, 'url').isNotEmpty) {
      location = (await youtube(
        _link(data),
        name.isEmpty ? old.name : name,
      )).link;
      // The old link's credentials do not go to the new one.
      await library.backend.credentials.delete(old.id);
    } else if (old.kind == SourceKind.url) {
      secrets = await _login(old, data);
    }
    final every = data['every'], agent = data['agent'];
    if (every is int && (every < 0 || every > 60 * 24 * 90)) {
      throw RemoteRefused(tr('Invalid interval', 'Intervallo non valido'));
    }
    await library.editSource(
      PlaylistSource(
        id: old.id,
        name: name.isEmpty ? old.name : name,
        kind: old.kind,
        location: location ?? old.location,
        enabled: enabled is bool ? enabled : old.enabled,
        priority: old.priority,
        refreshInterval: every is! int
            ? old.refreshInterval
            : every == 0
            ? null
            : Duration(minutes: every),
        userAgent: agent is! String
            ? old.userAgent
            : agent.trim().isEmpty
            ? null
            : _text(data, 'agent', 300).replaceAll(RegExp(r'[\r\n]'), ' '),
        adaptive: switch (data['adaptive']) {
          final bool on => on,
          _ => old.adaptive,
        },
      ),
    );
    if (data['fresh'] case final bool fresh) await view.fresh(old.id, fresh);
    // With only the credentials changed the saved address stays the same, and
    // by itself it would not reload.
    if (secrets || location != null && _find(data).location == old.location) {
      await library.refreshNow(sourceId: old.id);
    }
  }

  /// New user, password or token for the same link; empty = as before.
  Future<bool> _login(PlaylistSource s, Map<String, Object?> data) async {
    final username = _text(data, 'username', 200);
    final password = _text(data, 'password', 200);
    final token = _text(data, 'token', 2000);
    if (username.isEmpty && password.isEmpty && token.isEmpty) return false;
    final vault = library.backend.credentials;
    final old = await vault.read(s.id) ?? const SourceCredentials();
    String? pick(String now, String? before) => now.isEmpty ? before : now;
    await vault.write(
      s.id,
      SourceCredentials(
        username: pick(username, old.username),
        password: pick(password, old.password),
        token: pick(token, old.token),
        headers: old.headers,
        values: old.values,
      ),
    );
    return true;
  }

  Future<void> _move(Map<String, Object?> data) =>
      library.placeSource(_find(data).id, switch (data['to']) {
        final int n => n,
        _ => 0,
      });

  Future<void> _place(Map<String, Object?> data) async {
    await view.place(_find(data).id, data);
    await save();
  }

  Future<void> _sort(Map<String, Object?> data) async {
    await view.sort(_find(data).id, _text(data, 'sort', 40));
    await save();
  }

  Future<void> _remove(Map<String, Object?> data) =>
      library.removeSource(_find(data).id);

  /// One playlist, or all of them without `id`.
  Future<void> _refresh(Map<String, Object?> data) async {
    final id = data['id'] == null ? null : _find(data).id;
    // It can take long: the page follows the progress by itself.
    unawaited(
      library.refreshNow(sourceId: id).catchError((Object e) {
        log?.call(
          tr(
            'Update failed: ${e.runtimeType}',
            'Aggiornamento non riuscito: ${e.runtimeType}',
          ),
        );
      }),
    );
  }
}
