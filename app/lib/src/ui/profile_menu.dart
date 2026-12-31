// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'home_page.dart' show askName;

/// Source profiles button: one click to move from one set of active playlists
/// to another ("Home", "Sport"…), with undo. A drop-down menu: it also suits
/// the remote control and phones.
class ProfileMenu extends StatelessWidget {
  const ProfileMenu({super.key, required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final active = library.activeSourceProfile;
    return PopupMenuButton<_Pick>(
      key: const Key('profile-menu'),
      tooltip: active == null
          ? tr('Playlist profiles', 'Profili di playlist')
          : tr('Profile: ${active.name}', 'Profilo: ${active.name}'),
      icon: const Icon(Icons.layers_outlined),
      onSelected: (pick) => switch (pick) {
        _Apply(:final profile) => applyProfileWithUndo(
          context,
          library,
          profile,
        ),
        _SaveNew() => saveNewProfile(context, library),
        _Manage() => showProfilesDialog(context, library),
      },
      itemBuilder: (context) => [
        for (final p in library.profiles)
          CheckedPopupMenuItem(
            value: _Apply(p),
            checked: p.id == active?.id,
            child: Text('${p.name} (${p.sources.length})'),
          ),
        if (library.profiles.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem(
          value: const _SaveNew(),
          child: Text(
            tr(
              'Save the active playlists as a profile…',
              'Salva le playlist attive come profilo…',
            ),
          ),
        ),
        if (library.profiles.isNotEmpty)
          PopupMenuItem(
            value: const _Manage(),
            child: Text(tr('Manage profiles…', 'Gestisci profili…')),
          ),
      ],
    );
  }
}

sealed class _Pick {
  const _Pick();
}

final class _Apply extends _Pick {
  const _Apply(this.profile);
  final SourceProfile profile;
}

final class _SaveNew extends _Pick {
  const _SaveNew();
}

final class _Manage extends _Pick {
  const _Manage();
}

/// Applies a profile and offers "Undo" (back to the playlists that were on
/// before).
Future<void> applyProfileWithUndo(
  BuildContext context,
  LibraryController library,
  SourceProfile profile,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final before = await library.applyProfile(profile.id);
  if (before == null) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'The profile ${profile.name} has no playlists left: edit it',
            'Il profilo ${profile.name} non ha più playlist: modificalo',
          ),
        ),
      ),
    );
    return;
  }
  final n = library.enabledSources.length;
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        tr(
          'Profile ${profile.name}: $n ${n == 1 ? 'playlist attiva' : 'playlist attive'}',
          'Profilo ${profile.name}: $n ${n == 1 ? 'playlist attiva' : 'playlist attive'}',
        ),
      ),
      action: SnackBarAction(
        label: tr('Undo', 'Annulla'),
        onPressed: () => library.setEnabledSources(before),
      ),
    ),
  );
}

/// The playlists on right now become a profile.
Future<void> saveNewProfile(
  BuildContext context,
  LibraryController library,
) async {
  if (library.enabledSources.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          tr('Turn on at least one playlist', 'Accendi almeno una playlist'),
        ),
      ),
    );
    return;
  }
  final name = await askProfileName(
    context,
    title: tr('New profile', 'Nuovo profilo'),
  );
  if (name == null) return;
  await library.saveProfile(name);
}

/// Asks for the name of a profile (`null` if cancelled or empty).
Future<String?> askProfileName(
  BuildContext context, {
  required String title,
  String initial = '',
}) => askName(
  context,
  title: title,
  initial: initial,
  label: tr('Name (e.g. Home, Sport)', 'Nome (es. Casa, Sport)'),
  fieldKey: const Key('profile-name'),
);

/// Profile management: apply, rename, update with the active playlists, delete.
Future<void> showProfilesDialog(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final active = library.activeSourceProfile;
      final names = {for (final s in library.sources) s.id: s.name};
      return AlertDialog(
        title: Text(tr('Playlist profiles', 'Profili di playlist')),
        content: SizedBox(
          width: 480,
          child: library.profiles.isEmpty
              ? Text(tr('No profiles.', 'Nessun profilo.'))
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in library.profiles)
                      _ProfileTile(
                        library: library,
                        profile: p,
                        active: p.id == active?.id,
                        members: [for (final id in p.sources) ?names[id]],
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => saveNewProfile(context, library),
            child: Text(tr('New from the active ones', 'Nuovo dalle attive')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Close', 'Chiudi')),
          ),
        ],
      );
    },
  ),
);

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.library,
    required this.profile,
    required this.active,
    required this.members,
  });

  final LibraryController library;
  final SourceProfile profile;
  final bool active;
  final List<String> members;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(active ? Icons.radio_button_checked : Icons.radio_button_off),
    title: Text(profile.name),
    subtitle: Text(
      members.isEmpty
          ? tr('no playlists left', 'nessuna playlist rimasta')
          : members.join(', '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: active || members.isEmpty
        ? null
        : () => applyProfileWithUndo(context, library, profile),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tr('Rename', 'Rinomina'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: () async {
            final name = await askProfileName(
              context,
              title: tr('Rename profile', 'Rinomina profilo'),
              initial: profile.name,
            );
            if (name == null || members.isEmpty) return;
            await library.saveProfile(
              name,
              id: profile.id,
              sources: profile.sources,
            );
          },
        ),
        IconButton(
          tooltip: tr(
            'Use the playlists active now',
            'Usa le playlist attive ora',
          ),
          icon: const Icon(Icons.sync),
          onPressed: active || library.enabledSources.isEmpty
              ? null
              : () => library.saveProfile(profile.name, id: profile.id),
        ),
        IconButton(
          tooltip: tr('Delete profile', 'Elimina profilo'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            await library.removeProfile(profile.id);
            if (!context.mounted) return;
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Profile ${profile.name} deleted',
                    'Profilo ${profile.name} eliminato',
                  ),
                ),
                action: profile.sources.isEmpty
                    ? null
                    : SnackBarAction(
                        label: tr('Undo', 'Annulla'),
                        onPressed: () => library.saveProfile(
                          profile.name,
                          sources: profile.sources,
                        ),
                      ),
              ),
            );
          },
        ),
      ],
    ),
  );
}
