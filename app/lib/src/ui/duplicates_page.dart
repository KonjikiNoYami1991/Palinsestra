// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'load_failed.dart';
import 'page_scaffold.dart';

/// Runs [change]; `false`, with a message, if it was not saved.
Future<bool> _saved(
  ScaffoldMessengerState messenger,
  Future<void> Function() change,
) async {
  try {
    await change();
    return true;
  } on Object catch (e) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(tr('Not saved: $e', 'Non salvato: $e'))),
      );
    return false;
  }
}

/// Opens the duplicate cleanup.
Future<void> showDuplicates(BuildContext context, LibraryController library) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DuplicatesPage(library: library)),
    );

/// Duplicate cleanup: entries stay in the playlists (the originals are not
/// touched), they are only hidden from the list and can be shown again.
/// Channels that are merely "similar" by name are never hidden in bulk.
class DuplicatesPage extends StatefulWidget {
  const DuplicatesPage({
    super.key,
    required this.library,
    this.sourceId,
    this.embedded = false,
  });

  final LibraryController library;

  /// Only the duplicates that involve this playlist (`null`: all).
  final String? sourceId;

  /// Inside another page (playlist manager): without the bar.
  final bool embedded;

  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  List<DuplicateView>? _sets;
  Object? _error;
  int _hidden = 0;

  LibraryController get _lib => widget.library;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final id = widget.sourceId;
    final List<DuplicateView> sets;
    final List<Object> hidden;
    try {
      sets = [
        for (final d in await _lib.duplicates())
          if (id == null || d.members.any((m) => m.key.sourceId == id)) d,
      ];
      hidden = [
        for (final h in await _lib.hiddenVariants())
          if (id == null || h.key.sourceId == id) h,
      ];
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
      return;
    }
    if (!mounted) return;
    setState(() {
      _error = null;
      _sets = sets;
      _hidden = hidden.length;
    });
  }

  Future<void> _hide(Set<VariantKey> keys, String what) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _saved(messenger, () => _lib.setHidden(keys, true))) return;
    await _reload();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(what),
        action: SnackBarAction(
          label: tr('Undo', 'Annulla'),
          onPressed: () async {
            await _saved(messenger, () => _lib.setHidden(keys, false));
            await _reload();
          },
        ),
      ),
    );
  }

  Future<void> _dismiss(DuplicateView d) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _saved(
      messenger,
      () => _lib.setDuplicateDismissed(d.id, true),
    )) {
      return;
    }
    await _reload();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(tr('Kept separate', 'Tenuti separati')),
        action: SnackBarAction(
          label: tr('Undo', 'Annulla'),
          onPressed: () async {
            await _saved(
              messenger,
              () => _lib.setDuplicateDismissed(d.id, false),
            );
            await _reload();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sets = _sets;
    final certain = [
      for (final d in sets ?? const <DuplicateView>[])
        if (d.isCertain) d,
    ];
    final body = sets == null
        ? _error == null
              ? const Center(child: CircularProgressIndicator())
              : LoadFailed(_error!, _reload)
        : sets.isEmpty
        ? Center(
            child: Text(tr('No duplicates found.', 'Nessun doppione trovato.')),
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(
                        '${sets.length} groups of duplicates, ${certain.length} certain. '
                            'The original playlists are not changed: hidden entries can be '
                            'shown again.',
                        '${sets.length} gruppi di doppioni, '
                            '${certain.length} certi. Le playlist originali non '
                            'vengono modificate: le voci nascoste si possono '
                            'rimostrare.',
                      ),
                    ),
                  ),
                  if (certain.isNotEmpty)
                    FilledButton.tonal(
                      onPressed: () => _hide(
                        {for (final d in certain) ...d.extras},
                        tr(
                          'Certain duplicates hidden',
                          'Doppioni certi nascosti',
                        ),
                      ),
                      child: Text(
                        tr(
                          'Hide all the certain ones',
                          'Nascondi tutti i certi',
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              for (final d in sets)
                _DuplicateCard(
                  set: d,
                  onHide: () => _hide(
                    d.extras,
                    tr('Duplicates hidden', 'Doppioni nascosti'),
                  ),
                  onDismiss: () => _dismiss(d),
                ),
            ],
          );
    if (widget.embedded) return body;
    return PageScaffold(
      appBar: AppBar(
        title: Text(tr('Duplicate cleanup', 'Pulizia doppioni')),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await showHiddenVariants(context, _lib);
              await _reload();
            },
            icon: const Icon(Icons.visibility_off_outlined),
            label: Text(tr('Hidden ($_hidden)', 'Nascosti ($_hidden)')),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: body,
    );
  }
}

class _DuplicateCard extends StatelessWidget {
  const _DuplicateCard({
    required this.set,
    required this.onHide,
    required this.onDismiss,
  });

  final DuplicateView set;
  final VoidCallback onHide;
  final VoidCallback onDismiss;

  static String reasonLabel(DuplicateReason r) => switch (r) {
    DuplicateReason.sameUrl => tr('Same address', 'Stesso indirizzo'),
    DuplicateReason.sameTvgId => tr(
      'Same channel (tvg-id) in several groups',
      'Stesso canale (tvg-id) in più gruppi',
    ),
    DuplicateReason.similarName => tr(
      'Similar name: to be checked',
      'Nome simile: da verificare',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reasonLabel(set.reason), style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final m in set.members)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  m.extra ? Icons.content_copy_outlined : Icons.check,
                  size: 18,
                ),
                title: Text(m.title),
                subtitle: Text(
                  [
                    m.source,
                    if (m.group.isNotEmpty) m.group.join(' › '),
                    m.url,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  m.extra ? tr('duplicate', 'doppione') : tr('stays', 'resta'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onDismiss,
                  child: Text(tr('Keep separate', 'Tieni separati')),
                ),
                const SizedBox(width: 8),
                // For similar ones it is an explicit choice of the user, entry
                // by entry: only one group at a time is confirmed here.
                FilledButton.tonal(
                  onPressed: set.extras.isEmpty ? null : onHide,
                  child: Text(
                    set.isCertain
                        ? tr('Hide duplicates', 'Nascondi doppioni')
                        : tr(
                            'They are the same: hide',
                            'Sono lo stesso: nascondi',
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// List of hidden entries (duplicate cleanup or partial import), with "Show
/// again".
Future<void> showHiddenVariants(
  BuildContext context,
  LibraryController library,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(tr('Hidden entries', 'Voci nascoste')),
    content: SizedBox(
      width: 480,
      height: 360,
      child: HiddenList(library: library),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Close', 'Chiudi')),
      ),
    ],
  ),
);

/// List of hidden entries (of one playlist or all), with "Show again".
class HiddenList extends StatefulWidget {
  const HiddenList({super.key, required this.library, this.sourceId});

  final LibraryController library;
  final String? sourceId;

  @override
  State<HiddenList> createState() => _HiddenListState();
}

class _HiddenListState extends State<HiddenList> {
  List<({VariantKey key, String source})>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final id = widget.sourceId;
    try {
      final items = [
        for (final h in await widget.library.hiddenVariants())
          if (id == null || h.key.sourceId == id) h,
      ];
      if (mounted) setState(() => _items = items);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : LoadFailed(_error!, _reload);
    }
    if (items.isEmpty) {
      return Center(
        child: Text(tr('No hidden entries.', 'Nessuna voce nascosta.')),
      );
    }
    return ListView(
      children: [
        for (final i in items)
          ListTile(
            dense: true,
            title: Text(i.key.title),
            subtitle: Text(i.source),
            trailing: TextButton(
              onPressed: () async {
                await _saved(
                  ScaffoldMessenger.of(context),
                  () => widget.library.setHidden({i.key}, false),
                );
                await _reload();
              },
              child: Text(tr('Show again', 'Rimostra')),
            ),
          ),
      ],
    );
  }
}
