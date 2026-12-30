// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart' show EpgSource;
import 'package:library_core/library_core.dart';

import 'backend.dart';
import 'list_library.dart';
import 'remote_view.dart';
import 'services.dart';

/// Che cosa può fare la pagina `tv/remote/` con le playlist di [library]: le
/// stesse richieste dell'app per le TV LG (`tv/webos/service/remote.js`).
class ListManager {
  ListManager(
    this.library,
    this.view, {
    required this.device,
    required this.save,
    this.vpn,
    this.log,
  });

  final ListLibrary library;
  final RemoteView view;

  /// Come si presenta nel titolo della pagina.
  final String device;

  /// Scrive su disco ciò che [view] ricorda.
  final Future<void> Function() save;

  /// Le VPN da gestire dalla stessa pagina; `null` se qui non si può.
  final Map<String, Object?>? Function()? vpn;
  final void Function(String message)? log;

  bool _busy = false;

  /// Modifiche recenti: `op` → esito.
  final _done = <String, Future<void>>{};
  ChannelLibrary? _followed;
  bool _following = false;

  /// Esegue [action] e dice com'è lo stato dopo. Se la rete si inceppa la
  /// pagina rimanda la stessa richiesta, con lo stesso `op`: non va eseguita
  /// due volte.
  Future<Map<String, Object?>> run(
    Future<void> Function(Map<String, Object?> data) action,
    Map<String, Object?> data,
  ) async {
    final op = data['op'];
    var work = _done[op];
    if (work == null) {
      if (_busy) {
        throw const RemoteRefused('Sto ancora facendo la modifica di prima');
      }
      _busy = true;
      work = action(data)
          .whenComplete(() => _busy = false)
          // Subito, finché si sa chi ha fatto la modifica.
          .then((_) => view.history?.flush());
      if (op is String) _done[op] = work;
      if (_done.length > 20) _done.remove(_done.keys.first);
    }
    await work;
    return state();
  }

  /// Da chiamare quando la libreria cambia: i canali nuovi delle playlist in
  /// ordine LCN prendono il loro numero.
  void follow() {
    final now = library.library;
    if (_following || _busy || view.lists.isEmpty) return;
    if (identical(now, _followed)) return;
    _following = true;
    // Dopo: chi avvisa sta ancora notificando gli altri.
    Timer.run(() async {
      try {
        await view.follow();
      } on Object catch (e) {
        log?.call('Numeri LCN non aggiornati: ${e.runtimeType}');
      }
      _followed = library.library;
      _following = false;
    });
  }

  /// Letture: gruppi e canali di una playlist.
  Future<Object?>? read(String path, Map<String, Object?> data) =>
      switch (path) {
        '/api/groups' => view.groups(_find(data).id, data),
        '/api/channels' => view.channels(_find(data).id, data),
        '/api/settings' => _settings(_find(data)),
        '/api/history' => view.history?.list(data),
        '/api/export' => _export(_find(data), data),
        '/api/compare' => view.history?.compared(data),
        _ => null,
      };

  /// La modifica chiesta con [path], da eseguire una alla volta; `null` se non
  /// esiste.
  Future<void> Function(Map<String, Object?> data)? action(String path) =>
      switch (path) {
        '/api/add' => _add,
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

  /// Ciò che si vede da fuori: mai indirizzi completi, utenti o password.
  Map<String, Object?> state() => {
    'device': device,
    'guide': false,
    // Chi gestisce da fuori può essere più vecchio, o più nuovo: così sa se
    // qui ci sono anche `settings`, `number`, `rules` e `guides`.
    'settings': true,
    'loading': library.loading,
    'orders': view.lcn.options(),
    'unnumbered': view.lcn.unnumbered,
    'history': view.history != null,
    'export': true,
    'vpn': vpn?.call(),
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
            SourceKind.file => 'File sul dispositivo',
            SourceKind.derived => 'Playlist derivata',
          },
          'enabled': s.enabled,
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
      throw const RemoteRefused(
        'Il link deve cominciare con http://, https://, ftp:// o ftps://',
      );
    }
    return url;
  }

  static XtreamLogin _xtreamLogin(
    String server,
    String username,
    String password,
  ) {
    final parsed = XtreamLogin.parse(server);
    if (parsed == null) {
      throw const RemoteRefused('Indirizzo del server non valido');
    }
    if (username.isEmpty || password.isEmpty) {
      throw const RemoteRefused('Servono utente e password');
    }
    return XtreamLogin(parsed.base, username, password);
  }

  PlaylistSource _find(Map<String, Object?> data) =>
      library.sources.where((s) => s.id == data['id']).firstOrNull ??
      (throw const RemoteRefused('Questa playlist non c\'è più'));

  // --------------------------------------------------- impostazioni di una

  /// Oltre a nome, link e ordine: mai l'indirizzo delle guide o le password.
  Future<Map<String, Object?>> _settings(PlaylistSource s) async {
    final status = library.statusOf(s.id);
    final url = s.kind == SourceKind.url;
    final names = {for (final x in library.sources) x.id: x.name};
    return {
      'every': s.refreshInterval?.inMinutes ?? 0,
      if (url) 'adaptive': s.adaptive,
      if (url) 'agent': s.userAgent ?? '',
      'login': url && !_isXtream(s),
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
              'name': 'Dalla playlist ${names[s.id]}',
              'mine': false,
              ..._guideState(g),
            },
      ],
    };
  }

  /// La playlist come si vede qui, per farne un file. Senza `credentials` gli
  /// indirizzi perdono utenti e password, e `secrets` dice quanti canali ne
  /// avevano: chi scarica deve sapere che quel file può non funzionare. `full`
  /// dice alla pagina se può chiedere anche il file completo.
  Future<Map<String, Object?>> _export(
    PlaylistSource s,
    Map<String, Object?> data,
  ) async {
    final all = library.library;
    if (!s.enabled || all == null) {
      throw const RemoteRefused(
        'Accendi la playlist e aspetta che sia caricata, poi riprova',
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
      throw const RemoteRefused('Non c\'è nessun canale visibile da esportare');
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

  /// Dà un numero al canale `key` di `group`, o gli rende quello della lista.
  /// Un numero sta su un canale solo.
  Future<void> _number(Map<String, Object?> data) async {
    final group = data['group'], key = data['key'];
    final found = group is String && key is String
        ? view.channelTarget(_find(data).id, group, key)
        : null;
    if (found == null) {
      throw const RemoteRefused('Questo canale non si vede: prima mostralo');
    }
    final n = data['number'];
    if (n != null && (n is! int || n < 1 || n > 99999)) {
      throw const RemoteRefused('Il numero va da 1 a 99999');
    }
    library.setNumbers({
      for (final MapEntry(key: k, :value) in library.numbers.entries)
        if (k != key && value != n) k: value,
      if (n is int) key! as String: n,
    });
    // Senza un numero suo riprende quello LCN, se la lista lo usa.
    if (n == null) await view.follow();
  }

  /// Le regole della playlist, tutte insieme.
  Future<void> _rules(Map<String, Object?> data) async {
    final rules = [
      if (data['rules'] case final List<Object?> all)
        for (final r in all.take(200))
          SourceRule.fromJson(r) ??
              (throw const RemoteRefused('Regola non valida')),
    ];
    for (final r in rules) {
      if (!r.isValid || r.pattern.length > 500 || r.target.length > 200) {
        throw const RemoteRefused('Il testo della regola non è valido');
      }
    }
    await library.setSourceRules(_find(data).id, rules);
  }

  /// Aggiunge una guida (`url`, `name`) o toglie quella che si chiama `remove`.
  Future<void> _guides(Map<String, Object?> data) async {
    final remove = _text(data, 'remove', 200);
    if (remove.isNotEmpty) {
      if (!(await library.guides()).any((g) => g.name == remove) ||
          AppServices.isPlaylistGuide(remove)) {
        throw const RemoteRefused('Questa guida non c\'è più');
      }
      return library.removeGuide(remove);
    }
    final problem = await library.addGuide(
      name: _text(data, 'name', 60),
      location: _link(data),
    );
    if (problem != null) throw RemoteRefused(problem);
  }

  Future<void> _add(Map<String, Object?> data) async {
    final name = _text(data, 'name', 60);
    if (data['type'] == 'xtream') {
      final login = _xtreamLogin(
        _text(data, 'server'),
        _text(data, 'username', 200),
        _text(data, 'password', 200),
      );
      await login.check();
      await library.addSource(
        name: name.isEmpty ? login.base.host : name,
        location: login.apiUrl,
      );
    } else {
      await library.addSource(name: name, location: _link(data));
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
      // Un server nuovo non deve ricevere la password di quello vecchio.
      if (server.isNotEmpty && (username.isEmpty || password.isEmpty)) {
        throw const RemoteRefused(
          'Se cambi il server scrivi anche utente e password',
        );
      }
      if (server.isNotEmpty || username.isNotEmpty || password.isNotEmpty) {
        final saved = await library.backend.credentials.read(old.id);
        final login = _xtreamLogin(
          server.isEmpty ? old.location : server,
          username.isEmpty ? saved?.username ?? '' : username,
          password.isEmpty ? saved?.password ?? '' : password,
        );
        await login.check();
        location = login.apiUrl;
      }
    } else if (old.kind == SourceKind.url && _text(data, 'url').isNotEmpty) {
      location = _link(data);
      // Le credenziali del link vecchio non vanno a quello nuovo.
      await library.backend.credentials.delete(old.id);
    } else if (old.kind == SourceKind.url) {
      secrets = await _login(old, data);
    }
    final every = data['every'], agent = data['agent'];
    if (every is int && (every < 0 || every > 60 * 24 * 90)) {
      throw const RemoteRefused('Intervallo non valido');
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
    // Con le sole credenziali cambiate l'indirizzo salvato resta lo stesso, e
    // da sé non si ricaricherebbe.
    if (secrets || location != null && _find(data).location == old.location) {
      await library.refreshNow(sourceId: old.id);
    }
  }

  /// Utente, password o token nuovi per lo stesso link; vuoto = come prima.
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

  /// Una playlist, o tutte senza `id`.
  Future<void> _refresh(Map<String, Object?> data) async {
    final id = data['id'] == null ? null : _find(data).id;
    // Può durare molto: la pagina segue l'avanzamento da sola.
    unawaited(
      library.refreshNow(sourceId: id).catchError((Object e) {
        log?.call('Aggiornamento non riuscito: ${e.runtimeType}');
      }),
    );
  }
}
