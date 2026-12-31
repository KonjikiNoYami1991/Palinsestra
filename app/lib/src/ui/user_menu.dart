// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../settings.dart';
import 'home_page.dart' show askName;

/// Quick user change: it only appears if there is more than one.
class UserMenu extends StatelessWidget {
  const UserMenu({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: const Key('user-menu'),
    tooltip: 'Utente: ${settings.user.name}',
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
      SnackBar(content: Text('Esiste già un utente di nome $name')),
    );
  }

  Future<void> _remove(BuildContext context) async {
    final user = settings.user;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare ${user.name}?'),
        content: const Text(
          'Si perdono solo le sue preferenze: playlist, preferiti e '
          'promemoria restano.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            key: const Key('user-remove-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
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
        label: const Text('Chi sta guardando'),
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
              title: 'Nuovo utente',
              apply: (name) => settings.addUser(name) != null,
            ),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Nuovo…'),
          ),
          OutlinedButton.icon(
            key: const Key('user-rename'),
            onPressed: () => _ask(
              context,
              title: 'Rinomina utente',
              initial: settings.user.name,
              apply: (name) => settings.renameUser(settings.user.id, name),
            ),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Rinomina…'),
          ),
          if (settings.user.id != AppSettings.mainUserId)
            OutlinedButton.icon(
              key: const Key('user-remove'),
              onPressed: () => _remove(context),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Elimina…'),
            ),
        ],
      ),
    ],
  );
}
