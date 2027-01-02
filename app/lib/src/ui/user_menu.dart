// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../settings.dart';
import 'home_page.dart' show askName;

/// Quick user change: it only appears if there is more than one.
class UserMenu extends StatelessWidget {
  const UserMenu({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: const Key('user-menu'),
    tooltip: tr('User: ${settings.user.name}', 'Utente: ${settings.user.name}'),
    icon: const Icon(Icons.person_outline),
    onSelected: settings.switchUser,
    itemBuilder: (context) => [
      for (final u in settings.users)
        CheckedPopupMenuItem(
          value: u.id,
          checked: u.id == settings.user.id,
          child: Text(u.name),
        ),
    ],
  );
}

/// Choice and management of the users inside the settings.
class UserSection extends StatelessWidget {
  const UserSection({super.key, required this.settings});

  final AppSettings settings;

  Future<void> _ask(
    BuildContext context, {
    required String title,
    String initial = '',
    required bool Function(String name) apply,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final name = await askName(
      context,
      title: title,
      initial: initial,
      fieldKey: const Key('user-name'),
    );
    if (name == null || apply(name)) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'There is already a user called $name',
            'Esiste già un utente di nome $name',
          ),
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context) async {
    final user = settings.user;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete ${user.name}?', 'Eliminare ${user.name}?')),
        content: Text(
          tr(
            'Their preferences, My list and the films they have begun are lost; '
                'playlists, favourites and reminders stay.',
            'Si perdono le sue preferenze, La mia lista e i film iniziati; '
                'playlist, preferiti e promemoria restano.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            key: const Key('user-remove-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete', 'Elimina')),
          ),
        ],
      ),
    );
    if (ok ?? false) settings.removeUser(user.id);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DropdownMenu<String>(
        // Recreated if names or user change: the text follows the choice.
        key: ValueKey(
          [
            'settings-user',
            settings.user.id,
            for (final u in settings.users) u.name,
          ].join('|'),
        ),
        label: Text(tr('Who is watching', 'Chi sta guardando')),
        width: 300,
        initialSelection: settings.user.id,
        onSelected: (id) {
          if (id != null) settings.switchUser(id);
        },
        dropdownMenuEntries: [
          for (final u in settings.users)
            DropdownMenuEntry(value: u.id, label: u.name),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            key: const Key('user-add'),
            onPressed: () => _ask(
              context,
              title: tr('New user', 'Nuovo utente'),
              apply: (name) => settings.addUser(name) != null,
            ),
            icon: const Icon(Icons.person_add_alt),
            label: Text(tr('New…', 'Nuovo…')),
          ),
          OutlinedButton.icon(
            key: const Key('user-rename'),
            onPressed: () => _ask(
              context,
              title: tr('Rename user', 'Rinomina utente'),
              initial: settings.user.name,
              apply: (name) => settings.renameUser(settings.user.id, name),
            ),
            icon: const Icon(Icons.edit_outlined),
            label: Text(tr('Rename…', 'Rinomina…')),
          ),
          if (settings.user.id != AppSettings.mainUserId)
            OutlinedButton.icon(
              key: const Key('user-remove'),
              onPressed: () => _remove(context),
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('Delete…', 'Elimina…')),
            ),
        ],
      ),
    ],
  );
}
