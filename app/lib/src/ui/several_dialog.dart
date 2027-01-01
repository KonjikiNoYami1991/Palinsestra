// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

/// An entry that can be ticked in [chooseSeveral].
typedef SeveralItem = ({
  String id,
  String name,
  String note,

  /// `false` = "Select all" leaves it out: it has to be ticked by hand.
  bool easy,
});

/// What can be done to the ticked entries.
class SeveralAction {
  const SeveralAction(this.label, {this.on, this.ask});

  /// The button says it with the number: `Delete (3)`.
  final String label;

  /// Which entries it applies to; `null` = all of them.
  final bool Function(String id)? on;

  /// Title and text of the confirmation; `null` = no question.
  final (String, String) Function(List<String> ids)? ask;
}

/// The one way of choosing several entries of a list and doing something to
/// them: guides, recordings, playlists, groups. Returns which of the [actions]
/// was pressed and the entries it applies to; `null` = none.
Future<({int action, List<String> ids})?> chooseSeveral(
  BuildContext context, {
  required String title,
  required List<SeveralItem> items,
  required List<SeveralAction> actions,
  String? note,
}) => showDialog(
  context: context,
  builder: (_) =>
      _SeveralDialog(title: title, items: items, actions: actions, note: note),
);

/// `act` on each of the [ids], even if one fails. Returns how many failed and
/// the first reason.
Future<({int failed, Object? why})> forEach(
  List<String> ids,
  Future<void> Function(String id) act,
) async {
  var failed = 0;
  Object? why;
  for (final id in ids) {
    try {
      await act(id);
    } on Object catch (e) {
      failed++;
      why ??= e;
    }
  }
  return (failed: failed, why: why);
}

/// The actions on recordings, the same for those here and on a server.
/// [size] gives the bytes of a recording.
List<SeveralAction> recordingActions({
  required bool Function(String id) ended,
  required bool Function(String id) running,
  required bool Function(String id) waiting,
  required String Function(List<String> ids) size,
  required bool server,
}) => [
  SeveralAction(
    tr('Delete', 'Elimina'),
    on: ended,
    ask: (ids) => (
      ids.length == 1
          ? tr('Delete 1 recording?', 'Eliminare 1 registrazione?')
          : tr(
              'Delete ${ids.length} recordings?',
              'Eliminare ${ids.length} registrazioni?',
            ),
      [
        server
            ? tr(
                'The files on the server are deleted too, forever and for '
                    'everyone.',
                'Si eliminano anche i file sul server, per sempre e per tutti.',
              )
            : tr(
                'The files are deleted too, forever.',
                'Si eliminano anche i file, per sempre.',
              ),
        tr('Space freed: ${size(ids)}.', 'Spazio liberato: ${size(ids)}.'),
      ].join(' '),
    ),
  ),
  SeveralAction(
    tr('Stop', 'Ferma'),
    on: running,
    ask: (ids) => (
      ids.length == 1
          ? tr('Stop 1 recording?', 'Fermare 1 registrazione?')
          : tr(
              'Stop ${ids.length} recordings?',
              'Fermare ${ids.length} registrazioni?',
            ),
      tr('The recorded part stays.', 'La parte registrata resta.'),
    ),
  ),
  SeveralAction(
    tr('Cancel the scheduled ones', 'Annulla quelle in programma'),
    on: waiting,
    ask: (ids) => (
      ids.length == 1
          ? tr(
              'Cancel 1 scheduled recording?',
              'Annullare 1 registrazione in programma?',
            )
          : tr(
              'Cancel ${ids.length} scheduled recordings?',
              'Annullare ${ids.length} registrazioni in programma?',
            ),
      tr('They will not be recorded.', 'Non si registreranno.'),
    ),
  ),
];

/// Title and text of the question before removing several playlists.
(String, String) askRemovePlaylists(List<String> names, {String? from}) => (
  switch ((names.length, from)) {
    (1, null) => tr('Delete 1 playlist?', 'Eliminare 1 playlist?'),
    (final n, null) => tr('Delete $n playlists?', 'Eliminare $n playlist?'),
    (1, final d?) => tr(
      'Remove 1 playlist from $d?',
      'Togliere 1 playlist da $d?',
    ),
    (final n, final d?) => tr(
      'Remove $n playlists from $d?',
      'Togliere $n playlist da $d?',
    ),
  },
  [
    names.take(12).join(', ') + (names.length > 12 ? '…' : ''),
    tr(
      'The choices made on groups and channels and their history go too: '
          'they cannot be recovered.',
      'Spariscono anche le scelte su gruppi e canali e la loro cronologia: '
          'non si recuperano.',
    ),
  ].join('\n\n'),
);

/// Turn on, turn off and remove, for [chooseSeveral] on playlists.
List<SeveralAction> playlistActions({
  required String remove,
  required bool Function(String id) on,
  required (String, String) Function(List<String> ids) ask,
}) => [
  SeveralAction(tr('Turn on', 'Accendi'), on: (id) => !on(id)),
  SeveralAction(tr('Turn off', 'Spegni'), on: on),
  SeveralAction(remove, ask: ask),
];

/// Which of the guides [names] to remove together; `null` = none.
Future<List<String>?> chooseGuidesToRemove(
  BuildContext context,
  List<String> names,
) async => (await chooseSeveral(
  context,
  title: tr('Remove several guides', 'Togli più guide'),
  items: [for (final n in names) (id: n, name: n, note: '', easy: true)],
  actions: [SeveralAction(tr('Remove', 'Togli'))],
  note: tr(
    'Their programmes go too. Playlists, matches and the guides '
        'given by the playlists stay as they are.',
    'Spariscono anche i loro programmi. Playlist, abbinamenti e '
        'guide indicate dalle playlist restano come sono.',
  ),
))?.ids;

class _SeveralDialog extends StatefulWidget {
  const _SeveralDialog({
    required this.title,
    required this.items,
    required this.actions,
    required this.note,
  });

  final String title;
  final List<SeveralItem> items;
  final List<SeveralAction> actions;
  final String? note;

  @override
  State<_SeveralDialog> createState() => _SeveralDialogState();
}

class _SeveralDialogState extends State<_SeveralDialog> {
  final _ticked = <String>{};
  String _search = '';

  List<String> _for(SeveralAction a) => [
    for (final i in widget.items)
      if (_ticked.contains(i.id) && (a.on?.call(i.id) ?? true)) i.id,
  ];

  Future<void> _press(int n) async {
    final ids = _for(widget.actions[n]);
    if (widget.actions[n].ask?.call(ids) case (final title, final text)) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          scrollable: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Back', 'Indietro')),
            ),
            FilledButton(
              key: const Key('several-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(widget.actions[n].label),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    Navigator.pop(context, (action: n, ids: ids));
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.toLowerCase();
    final found = [
      for (final i in widget.items)
        if (i.name.toLowerCase().contains(q)) i,
    ];
    final easy = [
      for (final i in found)
        if (i.easy) i.id,
    ];
    final all = easy.isNotEmpty && _ticked.containsAll(easy);
    Widget tile(SeveralItem i) => CheckboxListTile(
      key: ValueKey(i.id),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: _ticked.contains(i.id),
      onChanged: (on) =>
          setState(() => on == true ? _ticked.add(i.id) : _ticked.remove(i.id)),
      title: Text(i.name),
      subtitle: i.note.isEmpty ? null : Text(i.note),
    );
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.items.length > 12)
              TextField(
                decoration: InputDecoration(
                  labelText: tr('Search', 'Cerca'),
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (text) => setState(() => _search = text.trim()),
              ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              tristate: true,
              value: _ticked.isEmpty
                  ? false
                  : all
                  ? true
                  : null,
              onChanged: easy.isEmpty
                  ? null
                  : (_) => setState(
                      () => all
                          ? _ticked.removeAll(found.map((i) => i.id))
                          : _ticked.addAll(easy),
                    ),
              title: Text(
                q.isEmpty
                    ? tr('Select all', 'Seleziona tutto')
                    : tr('Select the ones found', 'Seleziona i trovati'),
              ),
            ),
            const Divider(height: 8),
            Flexible(
              child: found.length > 50
                  ? ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (_, n) => tile(found[n]),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [for (final i in found) tile(i)],
                      ),
                    ),
            ),
            if (widget.note case final note?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(note, style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        for (final (n, a) in widget.actions.indexed)
          if (widget.items.any((i) => a.on?.call(i.id) ?? true))
            FilledButton.tonal(
              onPressed: _for(a).isEmpty ? null : () => _press(n),
              child: Text(switch (_for(a).length) {
                0 => a.label,
                final c => '${a.label} ($c)',
              }),
            ),
      ],
    );
  }
}
