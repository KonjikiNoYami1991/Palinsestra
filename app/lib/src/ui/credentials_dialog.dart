// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';

/// `true` if a source's error depends on the credentials (401, 403 or a
/// placeholder with no value in the keychain).
bool isCredentialError(String? error) =>
    error != null &&
    (error.contains('HTTP 401') ||
        error.contains('HTTP 403') ||
        error.contains(
          tr(
            'does not recognise user or password',
            'non riconosce utente o password',
          ),
        ) ||
        error.startsWith(tr('Missing credentials', 'Credenziali mancanti')));

/// New credentials for a source: they only end up in the keychain, then the
/// playlist is downloaded again.
Future<void> showCredentialsDialog(
  BuildContext context,
  LibraryController library,
  PlaylistSource source,
) async {
  final username = await library.usernameOf(source.id);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _CredentialsDialog(library, source, username ?? ''),
  );
}

class _CredentialsDialog extends StatefulWidget {
  const _CredentialsDialog(this.library, this.source, this.username);

  final LibraryController library;
  final PlaylistSource source;
  final String username;

  @override
  State<_CredentialsDialog> createState() => _CredentialsDialogState();
}

class _CredentialsDialogState extends State<_CredentialsDialog> {
  late final _user = TextEditingController(text: widget.username);
  final _password = TextEditingController();
  final _token = TextEditingController();
  var _hidden = true;
  var _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await widget.library.updateCredentials(
      widget.source.id,
      username: _user.text,
      password: _password.text,
      token: _token.text,
    );
    // Without waiting: the list already shows the download, which can take
    // minutes.
    unawaited(widget.library.refreshNow(sourceId: widget.source.id));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      tr(
        'Credentials of ${widget.source.name}',
        'Credenziali di ${widget.source.name}',
      ),
    ),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'They stay only in the system keychain, never in the playlist '
                  'nor in error messages.',
              'Restano solo nel portachiavi del sistema, mai nella playlist '
                  'né nei messaggi di errore.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('credentials-username'),
            controller: _user,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(
              labelText: tr('User name', 'Nome utente'),
            ),
          ),
          TextField(
            key: const Key('credentials-password'),
            controller: _password,
            obscureText: _hidden,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: tr(
                'Empty: the saved one stays',
                'Vuota: resta quella salvata',
              ),
              suffixIcon: IconButton(
                tooltip: _hidden
                    ? tr('Show the password', 'Mostra la password')
                    : tr('Hide the password', 'Nascondi la password'),
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ),
          TextField(
            key: const Key('credentials-token'),
            controller: _token,
            obscureText: true,
            decoration: InputDecoration(
              labelText: tr('Token (optional)', 'Token (facoltativo)'),
              helperText: tr(
                'Empty: the saved one stays',
                'Vuoto: resta quello salvato',
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        key: const Key('credentials-save'),
        onPressed: _busy ? null : _save,
        child: Text(tr('Save and try again', 'Salva e riprova')),
      ),
    ],
  );
}
