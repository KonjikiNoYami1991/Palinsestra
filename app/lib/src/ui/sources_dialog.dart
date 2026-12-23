// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart' show isRemoteUrl;
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'import_dialog.dart';
import 'pick_file.dart';
import 'playlist_manager.dart';

/// Finestra per aggiungere una playlist (file locale o link).
Future<void> showAddSourceDialog(
  BuildContext context,
  LibraryController library, {
  String? location,
}) => showDialog<void>(
  context: context,
  builder: (_) => _AddSourceDialog(library: library, location: location),
);

/// Finestra per collegare un server Palinsestra (indirizzo e token).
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

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _token.dispose();
    super.dispose();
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
              decoration: const InputDecoration(labelText: 'Token'),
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
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: Text(_busy ? 'Collegamento…' : 'Collega'),
        ),
      ],
    );
  }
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
  bool _busy = false;
  bool _choose = true;

  /// Cosa succederà al link incollato: credenziali tolte e/o link di
  /// condivisione trasformato. Mai mostrate le credenziali stesse.
  ({bool secrets, bool shared, String saved})? _preview;

  void _inspect(String value) {
    final text = value.trim();
    final direct = directDownloadUrl(text);
    if (!isRemoteUrl(direct)) {
      if (_preview != null) setState(() => _preview = null);
      return;
    }
    final extracted = extractCredentials(direct);
    setState(
      () => _preview = (
        secrets: extracted.credentials != null,
        shared: direct != text,
        saved: redactUrl(extracted.template),
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_location.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final id = await widget.library.addSource(
      name: _name.text,
      location: _location.text,
      choose: _choose,
    );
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
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Aggiungi playlist'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome (facoltativo)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _location,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Link (http, ftp, WebDAV) o percorso del file M3U',
              suffixIcon: BrowseButton(
                key: const Key('add-source-browse'),
                label: 'Playlist',
                extensions: const ['m3u', 'm3u8'],
                onPicked: (path) {
                  _location.text = path;
                  _inspect(path);
                },
              ),
            ),
            onChanged: _inspect,
            onSubmitted: (_) => _add(),
          ),
          if (_preview case final p? when p.secrets || p.shared)
            _LinkNotice(preview: p),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _choose,
            onChanged: (v) => setState(() => _choose = v ?? true),
            title: const Text('Scegli gruppi e canali prima di importare'),
          ),
          Text(
            'Utente, password e token nel link vanno nel portachiavi del '
            'sistema: con la playlist resta solo l\'indirizzo senza segreti.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _busy
                ? null
                : () {
                    final navigator = Navigator.of(context)..pop();
                    showAddServerDialog(navigator.context, widget.library);
                  },
            icon: const Icon(Icons.dns_outlined),
            label: const Text('Collega un server Palinsestra'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _busy ? null : _add,
        child: const Text('Aggiungi'),
      ),
    ],
  );
}

/// Avviso sotto il link: credenziali riconosciute e/o link di condivisione.
class _LinkNotice extends StatelessWidget {
  const _LinkNotice({required this.preview});

  final ({bool secrets, bool shared, String saved}) preview;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('add-source-notice'),
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
