// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart' show isRemoteUrl;
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../library_controller.dart';
import 'credentials_dialog.dart' show isCredentialError;
import 'import_dialog.dart';
import 'pick_file.dart';
import 'playlist_manager.dart';

/// Window to add a playlist: first the type, then its fields.
Future<void> showAddSourceDialog(
  BuildContext context,
  LibraryController library, {
  String? location,
}) => showDialog<void>(
  context: context,
  builder: (_) => _AddSourceDialog(library: library, location: location),
);

/// Reopens the choice of lists and groups of a WorldLiveTV playlist.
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

/// Window to link a Palinsestra server: address and token, or address and a
/// code to type in the server's page.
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

  /// Code shown, waiting for someone to type it on the server.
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

  /// Asks the server for a code and waits for it to be typed there.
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
      error = tr('Connection failed', 'Collegamento non riuscito');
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
      final library = widget.library;
      final id = await library.addServerLink(name: _name.text, link: link);
      if (!mounted) await library.removeSource(id); // Cancelled meanwhile.
      done = true;
    } on ServerLinkException catch (e) {
      // A network hiccup passes by itself: it only stops if the code has
      // expired.
      if (e.expired) error = e.message;
    } on Object {
      error = tr('Connection failed', 'Collegamento non riuscito');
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
      final library = widget.library;
      final id = await library.addServer(
        name: _name.text,
        address: _address.text,
        token: _token.text,
      );
      if (!mounted) await library.removeSource(id); // Cancelled meanwhile.
    } on ServerLinkException catch (e) {
      error = e.message;
    } on Object {
      error = tr('Connection failed', 'Collegamento non riuscito');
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
        title: Text(
          tr('Type this code on the server', 'Scrivi questo codice sul server'),
        ),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Semantics(
                label: tr(
                  'Code ${code.split('').join(' ')}',
                  'Codice ${code.split('').join(' ')}',
                ),
                excludeSemantics: true,
                child: Text(
                  '${code.substring(0, 3)} ${code.substring(3)}',
                  key: const Key('server-pair-code'),
                  style: theme.textTheme.displayMedium,
                ),
              ),
              Text(
                tr(
                  'From your phone or computer open the server\'s page, ${pairing.base.toString().replaceFirst(RegExp(r'/$'), '')}, '
                      'and type it in “Link a TV”. There is nothing else to do here: '
                      'as soon as you type it, the channels arrive by themselves.',
                  'Dal telefono o dal computer apri la pagina del server, '
                      '${pairing.base.toString().replaceFirst(RegExp(r'/$'), '')}, '
                      'e scrivilo in «Collega una TV». Qui non devi fare altro: '
                      'appena lo scrivi, i canali arrivano da soli.',
                ),
                textAlign: TextAlign.center,
              ),
              Text(
                tr(
                  'The code lasts ten minutes.',
                  'Il codice vale dieci minuti.',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: _stopPairing,
            child: Text(tr('Cancel', 'Annulla')),
          ),
        ],
      );
    }
    return AlertDialog(
      title: Text(
        tr('Link a Palinsestra server', 'Collega un server Palinsestra'),
      ),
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
              decoration: InputDecoration(
                labelText: tr('Server address', 'Indirizzo del server'),
                helperText: tr(
                  'For example 192.168.1.10',
                  'Per esempio 192.168.1.10',
                ),
              ),
            ),
            TextField(
              controller: _token,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Token',
                helperText: tr(
                  'Not needed if you link with a code',
                  'Non serve se colleghi con un codice',
                ),
              ),
              onSubmitted: (_) => _connect(),
            ),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: tr('Name (optional)', 'Nome (facoltativo)'),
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
              tr(
                'Without a token: type only the address and choose “Link with '
                    'a code”. A six-digit code appears, to be typed in the server\'s '
                    'page, handy if you only have the remote control.\n\nChannels '
                    'and guide come from the server. If you use the administration '
                    'token, only the one for watching stays here: the other will be '
                    'asked for when you record from the guide.',
                'Senza token: scrivi solo l\'indirizzo e scegli «Collega con un '
                    'codice». Compare un codice di sei cifre da scrivere nella '
                    'pagina del server, comodo se hai solo il telecomando.\n\n'
                    'Canali e guida arrivano dal server. Se usi il token di '
                    'amministrazione, qui resta solo quello per guardare: l\'altro '
                    'ti verrà chiesto quando registri dalla guida.',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        OutlinedButton(
          key: const Key('server-pair'),
          onPressed: _busy ? null : _pair,
          child: Text(tr('Link with a code', 'Collega con un codice')),
        ),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: Text(
            _busy ? tr('Linking…', 'Collegamento…') : tr('Link', 'Collega'),
          ),
        ),
      ],
    );
  }
}

/// Accepted list types, with what it takes to add one. WorldLiveTV lists: tick
/// lists and groups, its component composes the link. There is no list address
/// in here.
class _WorldLiveDialog extends StatefulWidget {
  const _WorldLiveDialog({
    required this.library,
    required this.catalog,
    this.sourceId,
  });

  final LibraryController library;
  final WltvCatalog catalog;

  /// Playlist already added whose choices are to be changed; `null` = a new
  /// one.
  final String? sourceId;

  @override
  State<_WorldLiveDialog> createState() => _WorldLiveDialogState();
}

class _WorldLiveDialogState extends State<_WorldLiveDialog> {
  List<WltvList>? _lists;
  String? _error;
  bool _busy = false;

  /// Chosen list and its groups; no group = the whole list.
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
          error = tr(
            'WorldLiveTV offers no lists right now',
            'WorldLiveTV non offre liste in questo momento',
          );
        }
      }
    } on WltvException catch (e) {
      error = e.code == 'broadcaster_error' || e.code == 'timeout'
          ? tr(
              'The WorldLiveTV service does not answer. It works only from Italy: '
                  'check the connection and try again',
              'Il servizio di WorldLiveTV non risponde. Funziona solo '
                  'dall\'Italia: controlla la connessione e riprova',
            )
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
      final library = widget.library, isNew = widget.sourceId == null;
      final id = await library.saveWorldLive(_picks, sourceId: widget.sourceId);
      // Cancelled meanwhile.
      if (!mounted && isNew) await library.removeSource(id);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is WltvException
            ? e.message
            : tr('Could not add it', 'Aggiunta non riuscita');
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
            Text(
              tr(
                'Tick the lists you want; with the arrow choose only some groups '
                    'of channels. Lists and channels belong to WorldLiveTV, a project '
                    'separate from Palinsestra, and work from Italy.',
                'Spunta le liste che vuoi; con la freccia scegli solo alcuni '
                    'gruppi di canali. Liste e canali sono di WorldLiveTV, un '
                    'progetto separato da Palinsestra, e funzionano dall\'Italia.',
              ),
            ),
            if (lists == null && _error == null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  spacing: 16,
                  children: [
                    const CircularProgressIndicator(),
                    Expanded(
                      child: Text(
                        tr(
                          'Asking WorldLiveTV for the list… the first time it may take a minute',
                          'Chiedo l\'elenco a WorldLiveTV… la prima volta può '
                              'volerci un minuto',
                        ),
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
                    null => tr(
                      '${list.groups.length} groups',
                      '${list.groups.length} gruppi',
                    ),
                    final s when s.isEmpty => tr(
                      'All groups',
                      'Tutti i gruppi',
                    ),
                    final s => tr(
                      '${s.length} groups of ${list.groups.length}',
                      '${s.length} gruppi su ${list.groups.length}',
                    ),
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
          TextButton(onPressed: _load, child: Text(tr('Try again', 'Riprova'))),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        FilledButton(
          key: const Key('worldlive-add'),
          onPressed: _busy || _picks.isEmpty ? null : _add,
          child: Text(
            _busy
                ? tr('One moment…', 'Un attimo…')
                : widget.sourceId == null
                ? tr('Add', 'Aggiungi')
                : tr('Save', 'Salva'),
          ),
        ),
      ],
    );
  }
}

enum _SourceType {
  worldLive(
    Icons.live_tv_outlined,
    ('WorldLiveTV', 'WorldLiveTV'),
    (
      'Free channels from Italy and beyond: choose lists and groups, '
          'with no links to look for. A project separate from Palinsestra, '
          'it works from Italy',
      'Canali gratuiti italiani e non solo: scegli le liste e i gruppi, senza '
          'link da cercare. Progetto separato da Palinsestra, funziona dall\'Italia',
    ),
  ),
  link(
    Icons.link,
    ('Link', 'Link'),
    (
      'An M3U, JSON (W3U, JSPF) or XML (XSPF) list: the format is recognised '
          'by itself. A web address, also shared from Google Drive, Dropbox, '
          'OneDrive or Nextcloud. WorldLiveTV lists are fine too',
      'Una lista M3U, JSON (W3U, JSPF) o XML (XSPF): il formato si riconosce da solo. Un indirizzo web, anche condiviso da Google Drive, Dropbox, OneDrive o '
          'Nextcloud. Vale anche per le liste WorldLiveTV',
    ),
  ),
  xtream(
    Icons.vpn_key_outlined,
    ('Xtream Codes', 'Xtream Codes'),
    (
      'Server address, user name and password',
      'Indirizzo del server, nome utente e password',
    ),
  ),
  youtube(
    Icons.smart_display_outlined,
    ('YouTube channel', 'Canale YouTube'),
    (
      'The live stream and the latest videos of a channel, with the official '
          'player. No account is needed',
      'La diretta e gli ultimi video di un canale, col lettore ufficiale. '
          'Non serve un account',
    ),
  ),
  file(
    Icons.insert_drive_file_outlined,
    ('File on the device', 'File sul dispositivo'),
    (
      'An M3U, JSON (.w3u, .jspf) or XML (.xspf) list',
      'Una lista M3U, JSON (.w3u, .jspf) o XML (.xspf)',
    ),
  ),
  network(
    Icons.folder_shared_outlined,
    ('FTP or WebDAV', 'FTP o WebDAV'),
    (
      'A file on a NAS or a server, with user and password if needed',
      'Un file su un NAS o un server, con utente e password se servono',
    ),
  ),
  server(
    Icons.dns_outlined,
    ('Palinsestra server', 'Server Palinsestra'),
    (
      'The address of your server, then a six-digit code or the token',
      'Indirizzo del tuo server, poi un codice di sei cifre oppure il token',
    ),
  );

  const _SourceType(this.icon, this._title, this._hint);

  final IconData icon;
  final (String, String) _title, _hint;
  String get title => trPair(_title);
  String get hint => trPair(_hint);
}

class _AddSourceDialog extends StatefulWidget {
  const _AddSourceDialog({required this.library, this.location});

  final LibraryController library;

  /// Link or path already written (playlist opened from outside).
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

  /// The link wants a user name and password of its own.
  bool _login = false;

  /// Playlist being added: closing the window means it is not wanted.
  String? _adding;

  /// Files chosen here and not added (yet).
  final _picked = <String>{};

  /// `null` = still choosing.
  late _SourceType? _type = switch (widget.location) {
    null => null,
    final l when YoutubeChannel.isLink(l) => _SourceType.youtube,
    final l when isRemoteUrl(directDownloadUrl(l)) => _SourceType.link,
    _ => _SourceType.file,
  };

  /// What will happen to the pasted link: credentials removed and/or sharing
  /// link transformed. The credentials themselves are never shown.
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
    if (_adding case final id?) unawaited(_discard(widget.library, id));
    _picked.forEach(AppFolders.forgetPicked);
    _name.dispose();
    _location.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  static Future<void> _discard(LibraryController library, String id) async {
    try {
      await library.removeSource(id);
    } on Object {
      // It stays in the manager, waiting: it can be deleted from there.
    }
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
      _login = false;
      _preview = null;
      _location.clear();
      _user.clear();
      _password.clear();
    });
  }

  /// A full link (`get.php?username=…`) fills in the three fields.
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

  /// Adds the list as [id]. If something is missing it throws
  /// [XtreamException] or [FormatException] with the reason.
  Future<void> _save(String id) async {
    final lib = widget.library;
    final text = _location.text.trim();
    final user = _user.text.trim();
    var location = text;
    switch (_type!) {
      case _SourceType.xtream:
        final server = XtreamLogin.parse(text);
        if (server == null) {
          throw FormatException(
            tr('Invalid server address', 'Indirizzo del server non valido'),
          );
        }
        if (user.isEmpty || _password.text.isEmpty) {
          throw FormatException(
            tr(
              'User name and password are needed',
              'Servono nome utente e password',
            ),
          );
        }
        await lib.addXtream(
          name: _name.text,
          login: XtreamLogin(server.base, user, _password.text),
          choose: _choose,
          id: id,
        );
        return;
      case _SourceType.link || _SourceType.youtube
          when YoutubeChannel.isLink(text):
        final c = await YoutubeChannel.read(text, name: _name.text);
        await lib.addSource(
          name: _name.text.trim().isEmpty ? c.title : _name.text,
          location: c.link,
          choose: _choose,
          id: id,
        );
        return;
      case _SourceType.youtube:
        throw FormatException(
          tr(
            'The link must lead to youtube.com',
            'Il link deve portare a youtube.com',
          ),
        );
      case _SourceType.link:
        if (!isRemoteUrl(directDownloadUrl(text))) {
          throw FormatException(
            tr(
              'The link must start with http:// or https://',
              'Il link deve iniziare con http:// o https://',
            ),
          );
        }
      case _SourceType.network:
        final uri = Uri.tryParse(text);
        if (uri == null ||
            uri.host.isEmpty ||
            !isRemoteUrl(directDownloadUrl(text))) {
          throw FormatException(
            tr(
              'The address must start with ftp://, ftps://, webdav:// or webdavs://',
              'L\'indirizzo deve iniziare con ftp://, ftps://, webdav:// o '
                  'webdavs://',
            ),
          );
        }
      case _SourceType.file:
        if (!File(text).existsSync()) {
          throw FormatException(
            tr(
              'File not found: the full path is needed, without quotes',
              'File non trovato: serve il percorso completo, senza virgolette',
            ),
          );
        }
      case _SourceType.server || _SourceType.worldLive:
        throw StateError(tr('It has its own window', 'Ha la sua finestra'));
    }
    if (_asksLogin && user.isNotEmpty) {
      final info =
          '${Uri.encodeComponent(user)}:'
          '${Uri.encodeComponent(_password.text)}';
      location = Uri.parse(text).replace(userInfo: info).toString();
    }
    await lib.addSource(
      name: _name.text,
      location: location,
      choose: _choose,
      id: id,
    );
  }

  /// The address and its login are in separate fields.
  bool get _asksLogin =>
      _type == _SourceType.network || _type == _SourceType.link && _login;

  /// Why the list just added cannot be read, for whoever can correct it.
  String _unreadable(String why) => !isCredentialError(why)
      ? tr(
          'The playlist cannot be read: $why',
          'Impossibile leggere la playlist: $why',
        )
      : _asksLogin || _type == _SourceType.xtream
      ? tr(
          'The server refuses access: check the address, user name and password '
              '($why)',
          'Il server rifiuta l\'accesso: controlla indirizzo, nome utente e '
              'password ($why)',
        )
      : tr(
          'The server refuses access: check the login in the link ($why)',
          'Il server rifiuta l\'accesso: controlla le credenziali nel link '
              '($why)',
        );

  Future<void> _add() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context), library = widget.library;
    final id = _adding = 's${DateTime.now().microsecondsSinceEpoch}';
    final file = _location.text.trim();
    String? unreadable;
    try {
      await _save(id);
      unreadable = _choose ? library.errors[id] : null;
      // Nothing to choose from: here the address can still be corrected.
      if (unreadable != null && mounted) await library.removeSource(id);
    } on Object catch (e) {
      if (!mounted) return _discard(library, id);
      setState(() {
        _busy = false;
        _adding = null;
        _error = switch (e) {
          XtreamException(:final message) => message,
          YoutubeException(:final message) => message,
          FormatException(:final message) => message,
          _ => tr('Could not add it', 'Aggiunta non riuscita'),
        };
      });
      return;
    }
    // Cancelled before it was saved: what came after goes away too.
    if (!mounted) return _discard(library, id);
    _adding = null;
    if (unreadable case final why?) {
      setState(() {
        _busy = false;
        _login |= isCredentialError(why) && !(_preview?.secrets ?? false);
        _error = _unreadable(why);
        // On phones the copy of a file that is not a list is already gone.
        if (_type == _SourceType.file && !File(file).existsSync()) {
          _location.clear();
        }
      });
      return;
    }
    _picked.remove(file);
    navigator.pop();
    final context2 = navigator.context;
    if (!context2.mounted) return;
    // First the "sister" lists: if it is the new version of a playlist that
    // already exists, there is no need to choose again.
    if (await offerSisters(context2, widget.library, id)) return;
    if (_choose && context2.mounted) {
      await showImportChoice(context2, widget.library, id, isNew: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = _type;
    return AlertDialog(
      title: Text(
        type == null ? tr('Add playlist', 'Aggiungi playlist') : type.title,
      ),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: type == null ? _types() : _form(context, type),
      ),
      actions: [
        if (type != null)
          TextButton(
            onPressed: _busy ? null : () => _pick(null),
            child: Text(tr('Change type', 'Cambia tipo')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        if (type != null)
          FilledButton(
            onPressed: _busy ? null : _add,
            child: Text(
              _busy ? tr('One moment…', 'Un attimo…') : tr('Add', 'Aggiungi'),
            ),
          ),
      ],
    );
  }

  Widget _types() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(tr('What kind of list do you have?', 'Che tipo di lista hai?')),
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
    final login = type == _SourceType.xtream || _asksLogin;
    final optional = type == _SourceType.network
        ? tr(' (optional)', ' (facoltativo)')
        : '';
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
              _SourceType.link => tr('Playlist link', 'Link della playlist'),
              _SourceType.youtube => tr(
                'Link of the channel',
                'Link del canale',
              ),
              _SourceType.file => tr('Path of the file', 'Percorso del file'),
              _SourceType.network => tr(
                'Address of the file',
                'Indirizzo del file',
              ),
              _ => tr('Server address', 'Indirizzo del server'),
            },
            helperText: switch (type) {
              _SourceType.link => tr(
                'For example https://example.com/list.m3u',
                'Per esempio https://esempio.it/lista.m3u',
              ),
              _SourceType.youtube => 'https://www.youtube.com/channel/UC…',
              _SourceType.file => null,
              _SourceType.network => tr(
                'For example ftp://nas/list.m3u or webdavs://nas/list.m3u',
                'Per esempio ftp://nas/lista.m3u o webdavs://nas/lista.m3u',
              ),
              _ => tr(
                'For example http://tv.example.com:8080. If you have a full link, '
                    'paste it here',
                'Per esempio http://tv.esempio.it:8080. Se hai un link '
                    'completo, incollalo qui',
              ),
            },
            helperMaxLines: 2,
            suffixIcon: type == _SourceType.file
                ? BrowseButton(
                    key: const Key('add-source-browse'),
                    label: 'Playlist',
                    extensions: ForeignList.extensions,
                    onPicked: (path) {
                      _picked.add(path);
                      _location.text = path;
                    },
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
            decoration: InputDecoration(
              labelText: tr('User name$optional', 'Nome utente$optional'),
            ),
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
                    ? tr('Show the password', 'Mostra la password')
                    : tr('Hide the password', 'Nascondi la password'),
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
            onSubmitted: (_) => _add(),
          ),
        ],
        TextField(
          controller: _name,
          decoration: InputDecoration(
            labelText: tr('Name (optional)', 'Nome (facoltativo)'),
          ),
          onSubmitted: (_) => _add(),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _choose,
          onChanged: (v) => setState(() => _choose = v ?? true),
          title: Text(
            tr(
              'Choose groups and channels before importing',
              'Scegli gruppi e canali prima di importare',
            ),
          ),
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
        if (type != _SourceType.file && type != _SourceType.youtube)
          Text(
            tr(
              '${type == _SourceType.xtream ? 'You get live channels, TV guide, '
                            'films and series. ' : ''}User, '
                  'password and token go into the system keychain: only the address '
                  'without secrets stays with the playlist.',
              '${type == _SourceType.xtream ? 'Arrivano canali in diretta, guida '
                            'TV, film e serie. ' : ''}'
                  'Utente, password e token vanno nel portachiavi del sistema: '
                  'con la playlist resta solo l\'indirizzo senza segreti.',
            ),
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// Notice under the link: credentials recognised and/or sharing link.
class _LinkNotice extends StatelessWidget {
  const _LinkNotice({required this.preview, this.onXtream});

  final ({bool secrets, bool shared, bool xtream, String saved}) preview;

  /// Moves to the Xtream Codes fields, if the link is of that kind.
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
                      tr(
                        'There is a login in the link: it goes into the keychain and will '
                            'no longer be shown.',
                        'Nel link ci sono credenziali: vanno nel portachiavi e '
                            'non si vedranno più.',
                      ),
                      style: t.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  if (preview.shared)
                    Text(
                      tr(
                        'Share link: the playlist will be downloaded directly.',
                        'Link di condivisione: la playlist si scaricherà '
                            'direttamente.',
                      ),
                      style: t.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  Text(
                    tr(
                      'Saved as: ${preview.saved}',
                      'Salvato come: ${preview.saved}',
                    ),
                    style: t.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                  if (onXtream case final use?) ...[
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'This is an Xtream Codes login: used as such, the TV guide comes too.',
                        'È un accesso Xtream Codes: usandolo come tale arriva '
                            'anche la guida TV.',
                      ),
                      style: t.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FilledButton(
                      key: const Key('use-xtream'),
                      onPressed: use,
                      child: Text(
                        tr('Use as Xtream Codes', 'Usa come Xtream Codes'),
                      ),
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
