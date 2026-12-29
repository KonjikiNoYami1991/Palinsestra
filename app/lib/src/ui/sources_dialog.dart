// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart' show isRemoteUrl;
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'import_dialog.dart';
import 'pick_file.dart';
import 'playlist_manager.dart';

/// Finestra per aggiungere una playlist: prima il tipo, poi i suoi campi.
Future<void> showAddSourceDialog(
  BuildContext context,
  LibraryController library, {
  String? location,
}) => showDialog<void>(
  context: context,
  builder: (_) => _AddSourceDialog(library: library, location: location),
);

/// Riapre la scelta di liste e gruppi di una playlist WorldLiveTV.
Future<void> showWorldLiveDialog(
  BuildContext context,
  LibraryController library,
  String sourceId,
) => showDialog<void>(
  context: context,
  builder: (_) => _WorldLiveDialog(
    library: library,
    catalog: library.worldLive!,
    sourceId: sourceId,
  ),
);

/// Finestra per collegare un server Palinsestra: indirizzo e token, oppure
/// indirizzo e un codice da scrivere nella pagina del server.
Future<void> showAddServerDialog(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (_) => _AddServerDialog(library: library),
);

class _AddServerDialog extends StatefulWidget {
  const _AddServerDialog({required this.library});

  final LibraryController library;

  @override
  State<_AddServerDialog> createState() => _AddServerDialogState();
}

class _AddServerDialogState extends State<_AddServerDialog> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Codice mostrato, in attesa che qualcuno lo scriva sul server.
  ServerPairing? _pairing;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    _name.dispose();
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  /// Chiede un codice al server e aspetta che venga scritto lì.
  Future<void> _pair() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    ServerPairing? pairing;
    String? error;
    try {
      pairing = await ServerPairing.begin(_address.text);
    } on ServerLinkException catch (e) {
      error = e.message;
    } on Object {
      error = 'Collegamento non riuscito';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      _pairing = pairing;
    });
    if (pairing != null) {
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _collect());
    }
  }

  bool _collecting = false;

  Future<void> _collect() async {
    final pairing = _pairing;
    if (pairing == null || _collecting) return;
    _collecting = true;
    String? error;
    var done = false;
    try {
      final link = await pairing.collect();
      if (link == null) return;
      _poll?.cancel();
      await widget.library.addServerLink(name: _name.text, link: link);
      done = true;
    } on ServerLinkException catch (e) {
      // Un intoppo di rete passa da solo: si smette solo se il codice è scaduto.
      if (e.message.contains('scaduto')) error = e.message;
    } on Object {
      error = 'Collegamento non riuscito';
    } finally {
      _collecting = false;
    }
    if (!mounted) return;
    if (done) return Navigator.of(context).pop();
    if (error != null) _stopPairing(error);
  }

  void _stopPairing([String? error]) {
    _poll?.cancel();
    setState(() {
      _pairing = null;
      _error = error;
    });
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await widget.library.addServer(
        name: _name.text,
        address: _address.text,
        token: _token.text,
      );
    } on ServerLinkException catch (e) {
      error = e.message;
    } on Object {
      error = 'Collegamento non riuscito';
    }
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop();
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_pairing case final pairing?) {
      final code = pairing.code;
      return AlertDialog(
        title: const Text('Scrivi questo codice sul server'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Semantics(
                label: 'Codice ${code.split('').join(' ')}',
                excludeSemantics: true,
                child: Text(
                  '${code.substring(0, 3)} ${code.substring(3)}',
                  key: const Key('server-pair-code'),
                  style: theme.textTheme.displayMedium,
                ),
              ),
              Text(
                'Dal telefono o dal computer apri la pagina del server, '
                '${pairing.base.toString().replaceFirst(RegExp(r'/$'), '')}, '
                'e scrivilo in «Collega una TV». Qui non devi fare altro: '
                'appena lo scrivi, i canali arrivano da soli.',
                textAlign: TextAlign.center,
              ),
              Text(
                'Il codice vale dieci minuti.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: _stopPairing,
            child: const Text('Annulla'),
          ),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Collega un server Palinsestra'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            TextField(
              controller: _address,
              autofocus: true,
              autocorrect: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Indirizzo del server',
                helperText: 'Per esempio 192.168.1.10',
              ),
            ),
            TextField(
              controller: _token,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Token',
                helperText: 'Non serve se colleghi con un codice',
              ),
              onSubmitted: (_) => _connect(),
            ),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Nome (facoltativo)',
              ),
              onSubmitted: (_) => _connect(),
            ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Text(
              'Senza token: scrivi solo l\'indirizzo e scegli «Collega con un '
              'codice». Compare un codice di sei cifre da scrivere nella '
              'pagina del server, comodo se hai solo il telecomando.\n\n'
              'Canali e guida arrivano dal server. Se usi il token di '
              'amministrazione, qui resta solo quello per guardare: l\'altro '
              'ti verrà chiesto quando registri dalla guida.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        OutlinedButton(
          key: const Key('server-pair'),
          onPressed: _busy ? null : _pair,
          child: const Text('Collega con un codice'),
        ),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: Text(_busy ? 'Collegamento…' : 'Collega'),
        ),
      ],
    );
  }
}

/// Tipi di lista accettati, con ciò che serve per aggiungerla.
/// Liste di WorldLiveTV: si spuntano liste e gruppi, il link lo compone il
/// suo componente. Qui non c'è nessun indirizzo di liste.
class _WorldLiveDialog extends StatefulWidget {
  const _WorldLiveDialog({
    required this.library,
    required this.catalog,
    this.sourceId,
  });

  final LibraryController library;
  final WltvCatalog catalog;

  /// Playlist già aggiunta di cui cambiare le scelte; `null` = una nuova.
  final String? sourceId;

  @override
  State<_WorldLiveDialog> createState() => _WorldLiveDialogState();
}

class _WorldLiveDialogState extends State<_WorldLiveDialog> {
  List<WltvList>? _lists;
  String? _error;
  bool _busy = false;

  /// Lista scelta e suoi gruppi; nessun gruppo = tutta la lista.
  final _picks = <String, Set<String>>{};

  @override
  void initState() {
    super.initState();
    if (widget.sourceId case final id?) {
      for (final e in (widget.library.worldLivePicks(id) ?? const {}).entries) {
        _picks[e.key] = {...e.value};
      }
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _lists = null;
      _error = null;
    });
    String? error;
    List<WltvList>? lists;
    try {
      error = await widget.catalog.check();
      if (error == null) {
        lists = await widget.catalog.lists();
        if (lists.isEmpty) {
          error = 'WorldLiveTV non offre liste in questo momento';
        }
      }
    } on WltvException catch (e) {
      error = e.code == 'broadcaster_error' || e.code == 'timeout'
          ? 'Il servizio di WorldLiveTV non risponde. Funziona solo '
                'dall\'Italia: controlla la connessione e riprova'
          : e.message;
    }
    if (!mounted) return;
    setState(() {
      _lists = lists;
      _error = error;
    });
  }

  void _toggleList(WltvList list, bool on) => setState(() {
    on ? _picks[list.id] = {} : _picks.remove(list.id);
  });

  void _toggleGroup(WltvList list, String group, bool on) => setState(() {
    final all = {for (final g in list.groups) g.id};
    final now = switch (_picks[list.id]) {
      null => <String>{},
      final s when s.isEmpty => {...all},
      final s => {...s},
    };
    on ? now.add(group) : now.remove(group);
    if (now.isEmpty) {
      _picks.remove(list.id);
    } else {
      _picks[list.id] = now.length == all.length ? {} : now;
    }
  });

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await widget.library.saveWorldLive(_picks, sourceId: widget.sourceId);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is WltvException ? e.message : 'Aggiunta non riuscita';
      });
      return;
    }
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final lists = _lists;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('WorldLiveTV'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const Text(
              'Spunta le liste che vuoi; con la freccia scegli solo alcuni '
              'gruppi di canali. Liste e canali sono di WorldLiveTV, un '
              'progetto separato da Palinsestra, e funzionano dall\'Italia.',
            ),
            if (lists == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  spacing: 16,
                  children: [
                    CircularProgressIndicator(),
                    Expanded(
                      child: Text(
                        'Chiedo l\'elenco a WorldLiveTV… la prima volta può '
                        'volerci un minuto',
                      ),
                    ),
                  ],
                ),
              ),
            if (_error case final error?)
              Text(
                error,
                key: const Key('worldlive-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            for (final list in lists ?? const <WltvList>[])
              if (list.groups.length < 2)
                CheckboxListTile(
                  key: Key('worldlive-list-${list.id}'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(list.name),
                  value: _picks.containsKey(list.id),
                  onChanged: (v) => _toggleList(list, v ?? false),
                )
              else
                ExpansionTile(
                  key: Key('worldlive-groups-${list.id}'),
                  tilePadding: EdgeInsets.zero,
                  leading: Checkbox(
                    key: Key('worldlive-list-${list.id}'),
                    tristate: true,
                    value: switch (_picks[list.id]) {
                      null => false,
                      final s when s.isEmpty => true,
                      _ => null,
                    },
                    onChanged: (v) =>
                        _toggleList(list, !_picks.containsKey(list.id)),
                  ),
                  title: Text(list.name),
                  subtitle: Text(switch (_picks[list.id]) {
                    null => '${list.groups.length} gruppi',
                    final s when s.isEmpty => 'Tutti i gruppi',
                    final s => '${s.length} gruppi su ${list.groups.length}',
                  }),
                  children: [
                    for (final g in list.groups)
                      CheckboxListTile(
                        key: Key('worldlive-group-${list.id}-${g.id}'),
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(g.name),
                        value: switch (_picks[list.id]) {
                          null => false,
                          final s => s.isEmpty || s.contains(g.id),
                        },
                        onChanged: (v) => _toggleGroup(list, g.id, v ?? false),
                      ),
                  ],
                ),
          ],
        ),
      ),
      actions: [
        if (lists == null && _error != null)
          TextButton(onPressed: _load, child: const Text('Riprova')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          key: const Key('worldlive-add'),
          onPressed: _busy || _picks.isEmpty ? null : _add,
          child: Text(
            _busy
                ? 'Un attimo…'
                : widget.sourceId == null
                ? 'Aggiungi'
                : 'Salva',
          ),
        ),
      ],
    );
  }
}

enum _SourceType {
  worldLive(
    Icons.live_tv_outlined,
    'WorldLiveTV',
    'Canali gratuiti italiani e non solo: scegli le liste e i gruppi, senza '
        'link da cercare. Progetto separato da Palinsestra, funziona dall\'Italia',
  ),
  link(
    Icons.link,
    'Link',
    'Una lista M3U, JSON (W3U, JSPF) o XML (XSPF): il formato si riconosce da solo. Un indirizzo web, anche condiviso da Google Drive, Dropbox, OneDrive o '
        'Nextcloud. Vale anche per le liste WorldLiveTV',
  ),
  xtream(
    Icons.vpn_key_outlined,
    'Xtream Codes',
    'Indirizzo del server, nome utente e password',
  ),
  file(
    Icons.insert_drive_file_outlined,
    'File sul dispositivo',
    'Una lista M3U, JSON (.w3u, .jspf) o XML (.xspf)',
  ),
  network(
    Icons.folder_shared_outlined,
    'FTP o WebDAV',
    'Un file su un NAS o un server, con utente e password se servono',
  ),
  server(
    Icons.dns_outlined,
    'Server Palinsestra',
    'Indirizzo del tuo server, poi un codice di sei cifre oppure il token',
  );

  const _SourceType(this.icon, this.title, this.hint);

  final IconData icon;
  final String title;
  final String hint;
}

class _AddSourceDialog extends StatefulWidget {
  const _AddSourceDialog({required this.library, this.location});

  final LibraryController library;

  /// Link o percorso già scritto (playlist aperta da fuori).
  final String? location;

  @override
  State<_AddSourceDialog> createState() => _AddSourceDialogState();
}

class _AddSourceDialogState extends State<_AddSourceDialog> {
  final _name = TextEditingController();
  late final _location = TextEditingController(text: widget.location);
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  bool _choose = true;
  String? _error;

  /// `null` = si sta ancora scegliendo.
  late _SourceType? _type = switch (widget.location) {
    null => null,
    final l when isRemoteUrl(directDownloadUrl(l)) => _SourceType.link,
    _ => _SourceType.file,
  };

  /// Cosa succederà al link incollato: credenziali tolte e/o link di
  /// condivisione trasformato. Mai mostrate le credenziali stesse.
  ({bool secrets, bool shared, bool xtream, String saved})? _preview;

  @override
  void initState() {
    super.initState();
    if (_type == _SourceType.link) _preview = _inspect(_location.text);
  }

  static ({bool secrets, bool shared, bool xtream, String saved})? _inspect(
    String value,
  ) {
    final text = value.trim();
    final direct = directDownloadUrl(text);
    if (!isRemoteUrl(direct)) return null;
    final extracted = extractCredentials(direct);
    return (
      secrets: extracted.credentials != null,
      shared: direct != text,
      xtream: XtreamLogin.fromLink(direct) != null,
      saved: redactUrl(extracted.template),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  void _pick(_SourceType? type) {
    if (type == _SourceType.worldLive) {
      final navigator = Navigator.of(context)..pop();
      showDialog<void>(
        context: navigator.context,
        builder: (_) => _WorldLiveDialog(
          library: widget.library,
          catalog: widget.library.worldLive!,
        ),
      );
      return;
    }
    if (type == _SourceType.server) {
      final navigator = Navigator.of(context)..pop();
      showAddServerDialog(navigator.context, widget.library);
      return;
    }
    setState(() {
      _type = type;
      _error = null;
      _preview = null;
      _location.clear();
      _user.clear();
      _password.clear();
    });
  }

  /// Un link completo (`get.php?username=…`) riempie i tre campi.
  void _fillXtream(XtreamLogin login) => setState(() {
    _type = _SourceType.xtream;
    _error = null;
    _preview = null;
    _location.text = '${login.base}';
    _user.text = login.username;
    _password.text = login.password;
  });

  void _changed(String value) {
    if (_type == _SourceType.xtream) {
      if (XtreamLogin.fromLink(value) case final login?) _fillXtream(login);
    } else if (_type == _SourceType.link) {
      setState(() => _preview = _inspect(value));
    }
  }

  /// Aggiunge la lista e ne restituisce l'id. Se manca qualcosa lancia
  /// [XtreamException] o [FormatException] con il motivo.
  Future<String> _save() async {
    final lib = widget.library;
    final text = _location.text.trim();
    final user = _user.text.trim();
    var location = text;
    switch (_type!) {
      case _SourceType.xtream:
        final server = XtreamLogin.parse(text);
        if (server == null) {
          throw const FormatException('Indirizzo del server non valido');
        }
        if (user.isEmpty || _password.text.isEmpty) {
          throw const FormatException('Servono nome utente e password');
        }
        return lib.addXtream(
          name: _name.text,
          login: XtreamLogin(server.base, user, _password.text),
          choose: _choose,
        );
      case _SourceType.link:
        if (!isRemoteUrl(directDownloadUrl(text))) {
          throw const FormatException(
            'Il link deve iniziare con http:// o https://',
          );
        }
      case _SourceType.network:
        final uri = Uri.tryParse(text);
        if (uri == null ||
            uri.host.isEmpty ||
            !isRemoteUrl(directDownloadUrl(text))) {
          throw const FormatException(
            'L\'indirizzo deve iniziare con ftp://, ftps://, webdav:// o '
            'webdavs://',
          );
        }
        if (user.isNotEmpty) {
          final info =
              '${Uri.encodeComponent(user)}:'
              '${Uri.encodeComponent(_password.text)}';
          location = uri.replace(userInfo: info).toString();
        }
      case _SourceType.file:
        if (!File(text).existsSync()) {
          throw const FormatException(
            'File non trovato: serve il percorso completo, senza virgolette',
          );
        }
      case _SourceType.server || _SourceType.worldLive:
        throw StateError('Ha la sua finestra');
    }
    return lib.addSource(name: _name.text, location: location, choose: _choose);
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final String id;
    try {
      id = await _save();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e) {
          XtreamException(:final message) => message,
          FormatException(:final message) => message,
          _ => 'Aggiunta non riuscita',
        };
      });
      return;
    }
    if (!mounted) return;
    navigator.pop();
    final context2 = navigator.context;
    if (!context2.mounted) return;
    // Prima le liste "sorelle": se è la nuova versione di una playlist che
    // c'è già, non serve scegliere di nuovo.
    if (await offerSisters(context2, widget.library, id)) return;
    if (_choose && context2.mounted) {
      await showImportChoice(context2, widget.library, id, isNew: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = _type;
    return AlertDialog(
      title: Text(type == null ? 'Aggiungi playlist' : type.title),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: type == null ? _types() : _form(context, type),
      ),
      actions: [
        if (type != null)
          TextButton(
            onPressed: _busy ? null : () => _pick(null),
            child: const Text('Cambia tipo'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        if (type != null)
          FilledButton(
            onPressed: _busy ? null : _add,
            child: Text(_busy ? 'Un attimo…' : 'Aggiungi'),
          ),
      ],
    );
  }

  Widget _types() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Che tipo di lista hai?'),
      const SizedBox(height: 8),
      for (final t in _SourceType.values)
        if (t != _SourceType.worldLive || widget.library.worldLive != null)
          ListTile(
            key: Key('source-type-${t.name}'),
            autofocus: t == _SourceType.values.first,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: Icon(t.icon),
            title: Text(t.title),
            subtitle: Text(t.hint),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pick(t),
          ),
    ],
  );

  Widget _form(BuildContext context, _SourceType type) {
    final theme = Theme.of(context);
    final login = type == _SourceType.xtream || type == _SourceType.network;
    final optional = type == _SourceType.network ? ' (facoltativo)' : '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        TextField(
          key: const Key('source-location'),
          controller: _location,
          autofocus: true,
          autocorrect: false,
          keyboardType: type == _SourceType.file ? null : TextInputType.url,
          textInputAction: login ? TextInputAction.next : null,
          decoration: InputDecoration(
            labelText: switch (type) {
              _SourceType.link => 'Link della playlist',
              _SourceType.file => 'Percorso del file',
              _SourceType.network => 'Indirizzo del file',
              _ => 'Indirizzo del server',
            },
            helperText: switch (type) {
              _SourceType.link => 'Per esempio https://esempio.it/lista.m3u',
              _SourceType.file => null,
              _SourceType.network =>
                'Per esempio ftp://nas/lista.m3u o webdavs://nas/lista.m3u',
              _ =>
                'Per esempio http://tv.esempio.it:8080. Se hai un link '
                    'completo, incollalo qui',
            },
            helperMaxLines: 2,
            suffixIcon: type == _SourceType.file
                ? BrowseButton(
                    key: const Key('add-source-browse'),
                    label: 'Playlist',
                    extensions: ForeignList.extensions,
                    onPicked: (path) => _location.text = path,
                  )
                : null,
          ),
          onChanged: _changed,
          onSubmitted: login ? null : (_) => _add(),
        ),
        if (_preview case final p? when p.secrets || p.shared)
          _LinkNotice(
            preview: p,
            onXtream: p.xtream
                ? () => _fillXtream(XtreamLogin.fromLink(_location.text)!)
                : null,
          ),
        if (login) ...[
          TextField(
            key: const Key('source-username'),
            controller: _user,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: 'Nome utente$optional'),
          ),
          TextField(
            key: const Key('source-password'),
            controller: _password,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Password$optional',
              suffixIcon: IconButton(
                tooltip: _hidden
                    ? 'Mostra la password'
                    : 'Nascondi la password',
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
            onSubmitted: (_) => _add(),
          ),
        ],
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome (facoltativo)'),
          onSubmitted: (_) => _add(),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _choose,
          onChanged: (v) => setState(() => _choose = v ?? true),
          title: const Text('Scegli gruppi e canali prima di importare'),
        ),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              key: const Key('add-source-error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (type != _SourceType.file)
          Text(
            '${type == _SourceType.xtream ? 'Arrivano canali in diretta, guida '
                      'TV, film e serie. ' : ''}'
            'Utente, password e token vanno nel portachiavi del sistema: '
            'con la playlist resta solo l\'indirizzo senza segreti.',
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// Avviso sotto il link: credenziali riconosciute e/o link di condivisione.
class _LinkNotice extends StatelessWidget {
  const _LinkNotice({required this.preview, this.onXtream});

  final ({bool secrets, bool shared, bool xtream, String saved}) preview;

  /// Passa ai campi Xtream Codes, se il link è di quel tipo.
  final VoidCallback? onXtream;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('add-source-notice'),
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              preview.secrets ? Icons.key : Icons.link,
              size: 18,
              color: scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (preview.secrets)
                    Text(
                      'Nel link ci sono credenziali: vanno nel portachiavi e '
                      'non si vedranno più.',
                      style: t.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  if (preview.shared)
                    Text(
                      'Link di condivisione: la playlist si scaricherà '
                      'direttamente.',
                      style: t.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  Text(
                    'Salvato come: ${preview.saved}',
                    style: t.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                  if (onXtream case final use?) ...[
                    const SizedBox(height: 8),
                    Text(
                      'È un accesso Xtream Codes: usandolo come tale arriva '
                      'anche la guida TV.',
                      style: t.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FilledButton(
                      key: const Key('use-xtream'),
                      onPressed: use,
                      child: const Text('Usa come Xtream Codes'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
