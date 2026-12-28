// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';

import 'backend.dart';
import 'list_library.dart';
import 'remote_view.dart';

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
        '/api/history' => view.history?.list(data),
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
    'loading': library.loading,
    'orders': view.lcn.options(),
    'history': view.history != null,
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
    }
    await library.editSource(
      old.copyWith(
        name: name.isEmpty ? null : name,
        location: location,
        enabled: enabled is bool ? enabled : null,
      ),
    );
    // Con le sole credenziali cambiate l'indirizzo salvato resta lo stesso, e
    // da sé non si ricaricherebbe.
    if (location != null && _find(data).location == old.location) {
      await library.refreshNow(sourceId: old.id);
    }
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

  Future<void> _refresh(Map<String, Object?> _) async {
    // Può durare molto: la pagina segue l'avanzamento da sola.
    unawaited(
      library.refreshNow().catchError((Object e) {
        log?.call('Aggiornamento non riuscito: ${e.runtimeType}');
      }),
    );
  }
}
