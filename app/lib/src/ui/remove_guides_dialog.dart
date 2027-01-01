// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

/// Which of the guides [names] to remove together. The button says how many:
/// there is no other confirmation. `null` = none.
Future<List<String>?> chooseGuidesToRemove(
  BuildContext context,
  List<String> names,
) {
  final ticked = <String>{};
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(tr('Remove several guides', 'Togli più guide')),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                tristate: true,
                value: ticked.isEmpty
                    ? false
                    : ticked.length == names.length
                    ? true
                    : null,
                onChanged: (_) => setState(
                  () => ticked.length == names.length
                      ? ticked.clear()
                      : ticked.addAll(names),
                ),
                title: Text(tr('Select all', 'Seleziona tutte')),
              ),
              const Divider(height: 8),
              for (final name in names)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: ticked.contains(name),
                  onChanged: (on) => setState(
                    () => on == true ? ticked.add(name) : ticked.remove(name),
                  ),
                  title: Text(name),
                ),
              const SizedBox(height: 12),
              Text(
                tr(
                  'Their programmes go too. Playlists, matches and the guides '
                      'given by the playlists stay as they are.',
                  'Spariscono anche i loro programmi. Playlist, abbinamenti e '
                      'guide indicate dalle playlist restano come sono.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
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
            onPressed: ticked.isEmpty
                ? null
                : () => Navigator.pop(context, ticked.toList()),
            child: Text(switch (ticked.length) {
              0 => tr('Remove', 'Togli'),
              1 => tr('Remove 1 guide', 'Togli 1 guida'),
              final n => tr('Remove $n guides', 'Togli $n guide'),
            }),
          ),
        ],
      ),
    ),
  );
}
