// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../library_controller.dart';
import 'ask_before_leaving.dart';
import 'load_failed.dart';
import 'pick_file.dart' show askReplace, pickProblem, saveTextFile;
import 'playlist_manager.dart' show formatWhen;
import 'version_history_page.dart';

// --------------------------------------------------------- automatic rules

/// Short description of a rule, for lists.
String describeRule(SourceRule r) {
  final how = switch (r.mode) {
    MatchMode.contains => tr('contains', 'contiene'),
    MatchMode.equals => tr('is', 'è'),
    MatchMode.regex => tr('matches', 'corrisponde a'),
  };
  final p = '"${r.pattern}"';
  final to = r.target.trim().isEmpty
      ? tr('no group', 'senza gruppo')
      : '"${r.target}"';
  return switch (r.action) {
    RuleAction.hideGroup => tr(
      'Hide the groups whose name $how $p',
      'Nascondi i gruppi il cui nome $how $p',
    ),
    RuleAction.hideChannel => tr(
      'Hide the channels whose name $how $p',
      'Nascondi i canali il cui nome $how $p',
    ),
    RuleAction.renameGroup => tr(
      'The groups whose name $how $p become $to',
      'I gruppi il cui nome $how $p diventano $to',
    ),
    RuleAction.moveChannel => tr(
      'Move to $to the channels whose name $how $p',
      'Sposta in $to i canali il cui nome $how $p',
    ),
  };
}

IconData ruleIcon(RuleAction a) => switch (a) {
  RuleAction.hideGroup => Icons.folder_off_outlined,
  RuleAction.hideChannel => Icons.visibility_off_outlined,
  RuleAction.renameGroup => Icons.drive_file_rename_outline,
  RuleAction.moveChannel => Icons.drive_file_move_outline,
};

/// Where [rule], seen at [i], is in [now]: the rules can change meanwhile, from
/// another device. Negative: it is gone.
int placeOfRule(List<SourceRule> now, int i, SourceRule rule) =>
    i < now.length && now[i] == rule ? i : now.indexOf(rule);

/// "Rules" tab: the playlist's automatic rules, in order. Every change is saved
/// at once (and stays in the history of choices). No dragging: up and down with
/// the buttons, from the remote control too.
class RulesEditor extends StatefulWidget {
  const RulesEditor({super.key, required this.library, required this.sourceId});

  final LibraryController library;
  final String sourceId;

  @override
  State<RulesEditor> createState() => _RulesEditorState();
}

class _RulesEditorState extends State<RulesEditor> {
  List<SourceRule>? _rules;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.library.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.library.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final r = await widget.library.sourceRules(widget.sourceId);
      if (!mounted) return;
      setState(() {
        _rules = r;
        _error = null;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _saving = Future.value();

  /// Applies [change] to the rules as they are when its turn comes: others may
  /// have arrived from another device. [change] returns `null` if it can no
  /// longer be made.
  Future<void> _save(List<SourceRule>? Function(List<SourceRule> now) change) =>
      _saving = _saving.then((_) async {
        String? said;
        try {
          final now = await widget.library.sourceRules(widget.sourceId);
          if (change([...now]) case final rules?) {
            if (mounted) setState(() => _rules = rules);
            await widget.library.setSourceRules(widget.sourceId, rules);
          } else {
            said = tr(
              'The rules have changed meanwhile: check and try again',
              'Le regole nel frattempo sono cambiate: controlla e riprova',
            );
          }
        } on Object catch (e) {
          said = tr('Rules not saved: $e', 'Regole non salvate: $e');
        }
        if (said == null || !mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(said)));
        await _reload();
      });

  /// Like [_save], for the rule [rule] that was at [i] on screen.
  Future<void> _saveRule(
    int i,
    SourceRule rule,
    List<SourceRule>? Function(List<SourceRule> now, int at) change,
  ) => _save((now) {
    final at = placeOfRule(now, i, rule);
    return at < 0 ? null : change(now, at);
  });

  Future<void> _edit([int? index, SourceRule? rule]) async {
    final result = await showDialog<SourceRule>(
      context: context,
      builder: (_) => RuleDialog(
        groups: widget.library.sourceGroups(widget.sourceId),
        initial: rule,
      ),
    );
    if (result == null) return;
    if (index == null || rule == null) {
      return _save((now) => now..add(result));
    }
    await _save((now) {
      final at = placeOfRule(now, index, rule);
      // Removed elsewhere meanwhile: what was written here is not lost.
      if (at < 0) return now..add(result);
      return now..[at] = result;
    });
  }

  void _move(int i, SourceRule rule, int delta) =>
      _saveRule(i, rule, (now, at) {
        final to = at + delta;
        if (to < 0 || to >= now.length) return now;
        return now..insert(to, now.removeAt(at));
      });

  Future<void> _copy() async {
    final text = await widget.library.exportChoices(widget.sourceId);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Choices and rules copied: paste them into another playlist',
            'Scelte e regole copiate: incollale in un\'altra playlist',
          ),
        ),
      ),
    );
  }

  static bool get _desktop =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  static XTypeGroup get _jsonType => XTypeGroup(
    label: tr('Palinsestra rules (JSON)', 'Regole di Palinsestra (JSON)'),
    extensions: const ['json'],
  );

  /// Saves choices and rules to a JSON file (same text as "Copy").
  Future<void> _saveFile() async {
    final messenger = ScaffoldMessenger.of(context);
    String? said;
    try {
      final text = await widget.library.exportChoices(widget.sourceId);
      if (!mounted) return;
      final to = await saveTextFile(
        tr('rules', 'regole'),
        'json',
        text,
        replace: askReplace(context),
        own: widget.library.ownFiles,
      );
      if (to != null) said = tr('Saved in $to', 'Salvate in $to');
    } on Object catch (e) {
      said = tr('Save failed: $e', 'Salvataggio non riuscito: $e');
    }
    if (said != null) messenger.showSnackBar(SnackBar(content: Text(said)));
  }

  Future<void> _openFile() async {
    final String text;
    try {
      final file = await openFile(
        // Phones filter by type and not by extension: everything is shown.
        acceptedTypeGroups: [if (!AppFolders.mobile) _jsonType],
      );
      if (file == null) return;
      text = await file.readAsString();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(pickProblem(e))));
      }
      return;
    }
    await _apply(text.trim(), from: tr('In the file', 'Nel file'));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    await _apply(
      data?.text?.trim() ?? '',
      from: tr('In the clipboard', 'Negli appunti'),
    );
  }

  /// Replaces choices and rules with [text] (`palinsestra-regole` JSON), after
  /// confirmation.
  Future<void> _apply(String text, {required String from}) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (text.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tr('$from there is nothing', '$from non c\'è niente')),
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Paste the rules?', 'Incollare le regole?')),
        content: Text(
          tr(
            'The choices and rules of this playlist will be replaced by the '
                'copied ones. You can always go back from the History tab.',
            'Scelte e regole di questa playlist verranno sostituite da quelle '
                'copiate. Puoi sempre tornare indietro dalla scheda Cronologia.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Replace', 'Sostituisci')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.library.importChoices(widget.sourceId, text);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Rules pasted', 'Regole incollate'))),
      );
      await _reload();
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = _rules;
    if (rules == null) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : LoadFailed(_error!, _reload);
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr(
            'The rules apply again by themselves at every update, from the '
                'top down: each one sees the result of the previous ones. The '
                'original playlist is not touched.',
            'Le regole si riapplicano da sole a ogni aggiornamento, in ordine '
                'dall\'alto: ognuna vede il risultato delle precedenti. La playlist '
                'originale non viene toccata.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              autofocus: true,
              onPressed: _edit,
              icon: const Icon(Icons.add),
              label: Text(tr('Add rule', 'Aggiungi regola')),
            ),
            OutlinedButton.icon(
              onPressed: _copy,
              icon: const Icon(Icons.copy),
              label: Text(tr('Copy rules', 'Copia regole')),
            ),
            OutlinedButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.paste),
              label: Text(tr('Paste rules', 'Incolla regole')),
            ),
            if (_desktop) ...[
              OutlinedButton.icon(
                key: const Key('rules-save-file'),
                onPressed: _saveFile,
                icon: const Icon(Icons.save_alt),
                label: Text(tr('Save to file…', 'Salva su file…')),
              ),
              OutlinedButton.icon(
                key: const Key('rules-open-file'),
                onPressed: _openFile,
                icon: const Icon(Icons.file_open_outlined),
                label: Text(tr('Open from file…', 'Apri da file…')),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (rules.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              tr(
                'No rules. Examples: hide the groups that contain “XXX”, rename '
                    '“ITA | SPORT” to “Sport”, move the channels that contain “TG” '
                    'to “News”.',
                'Nessuna regola. Esempi: nascondi i gruppi che contengono '
                    '"XXX", rinomina "ITA | SPORT" in "Sport", sposta i canali che '
                    'contengono "TG" in "Notizie".',
              ),
            ),
          ),
        for (var i = 0; i < rules.length; i++)
          Card(
            child: ListTile(
              leading: Icon(ruleIcon(rules[i].action)),
              title: Text(
                describeRule(rules[i]),
                style: rules[i].enabled
                    ? null
                    : TextStyle(color: Theme.of(context).disabledColor),
              ),
              subtitle: rules[i].isValid
                  ? null
                  : Text(
                      tr(
                        'Text not valid: the rule does nothing',
                        'Testo non valido: la regola non fa nulla',
                      ),
                    ),
              onTap: () => _edit(i, rules[i]),
              trailing: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Switch(
                    value: rules[i].enabled,
                    onChanged: (v) => _saveRule(
                      i,
                      rules[i],
                      (now, at) => now..[at] = now[at].copyWith(enabled: v),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Up', 'Su'),
                    onPressed: i == 0 ? null : () => _move(i, rules[i], -1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: tr('Down', 'Giù'),
                    onPressed: i == rules.length - 1
                        ? null
                        : () => _move(i, rules[i], 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: tr('Delete', 'Elimina'),
                    onPressed: () =>
                        _saveRule(i, rules[i], (now, at) => now..removeAt(at)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Window to create or edit a rule, with a preview of the playlist groups that
/// match.
class RuleDialog extends StatefulWidget {
  const RuleDialog({super.key, this.groups, this.initial});

  /// Playlist groups (`null`: no preview).
  final Future<List<String>>? groups;
  final SourceRule? initial;

  @override
  State<RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<RuleDialog> {
  late RuleAction _action = widget.initial?.action ?? RuleAction.hideGroup;
  late MatchMode _mode = widget.initial?.mode ?? MatchMode.contains;
  late final _pattern = TextEditingController(text: widget.initial?.pattern);
  late final _target = TextEditingController(text: widget.initial?.target);

  @override
  void dispose() {
    _pattern.dispose();
    _target.dispose();
    super.dispose();
  }

  SourceRule get _rule => SourceRule(
    action: _action,
    pattern: _pattern.text,
    mode: _mode,
    target: _action.needsTarget ? _target.text.trim() : '',
    enabled: widget.initial?.enabled ?? true,
  );

  @override
  Widget build(BuildContext context) => AskBeforeLeaving(
    changed: () =>
        _pattern.text != (widget.initial?.pattern ?? '') ||
        _target.text != (widget.initial?.target ?? ''),
    child: _window(context),
  );

  Widget _window(BuildContext context) {
    final rule = _rule;
    return AlertDialog(
      title: Text(
        widget.initial == null
            ? tr('New rule', 'Nuova regola')
            : tr('Edit rule', 'Modifica regola'),
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<RuleAction>(
                isExpanded: true,
                initialValue: _action,
                decoration: InputDecoration(
                  labelText: tr('What to do', 'Cosa fare'),
                ),
                items: [
                  DropdownMenuItem(
                    value: RuleAction.hideGroup,
                    child: Text(tr('Hide groups', 'Nascondi gruppi')),
                  ),
                  DropdownMenuItem(
                    value: RuleAction.hideChannel,
                    child: Text(tr('Hide channels', 'Nascondi canali')),
                  ),
                  DropdownMenuItem(
                    value: RuleAction.renameGroup,
                    child: Text(tr('Rename groups', 'Rinomina gruppi')),
                  ),
                  DropdownMenuItem(
                    value: RuleAction.moveChannel,
                    child: Text(
                      tr(
                        'Move channels to a group',
                        'Sposta canali in un gruppo',
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _action = v ?? _action),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<MatchMode>(
                isExpanded: true,
                initialValue: _mode,
                decoration: InputDecoration(
                  labelText: _action.onGroup
                      ? tr('When the group name', 'Quando il nome del gruppo')
                      : tr(
                          'When the channel name',
                          'Quando il nome del canale',
                        ),
                ),
                items: [
                  DropdownMenuItem(
                    value: MatchMode.contains,
                    child: Text(tr('contains', 'contiene')),
                  ),
                  DropdownMenuItem(
                    value: MatchMode.equals,
                    child: Text(tr('is', 'è')),
                  ),
                  DropdownMenuItem(
                    value: MatchMode.regex,
                    child: Text(
                      tr(
                        'matches the regular expression',
                        'corrisponde all\'espressione regolare',
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _mode = v ?? _mode),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('rule-pattern'),
                controller: _pattern,
                decoration: InputDecoration(
                  labelText: tr(
                    'Text (case ignored)',
                    'Testo (maiuscole indifferenti)',
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (_action.needsTarget) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('rule-target'),
                  controller: _target,
                  decoration: InputDecoration(
                    labelText: _action == RuleAction.renameGroup
                        ? tr(
                            'New name (empty = no group)',
                            'Nuovo nome (vuoto = senza gruppo)',
                          )
                        : tr(
                            'Destination group (empty = no group)',
                            'Gruppo di destinazione (vuoto = senza gruppo)',
                          ),
                    helperText: tr(
                      'Use “|” for subgroups, e.g. Italy | Sport',
                      'Usa "|" per i sottogruppi, es. Italia | Sport',
                    ),
                  ),
                ),
              ],
              if (_action.onGroup && widget.groups != null) ...[
                const SizedBox(height: 12),
                FutureBuilder(
                  future: widget.groups,
                  builder: (context, snap) {
                    final groups = snap.data ?? const <String>[];
                    final hits = [
                      for (final g in groups)
                        if (rule.matches(g)) g,
                    ];
                    if (_pattern.text.trim().isEmpty) {
                      return const SizedBox.shrink();
                    }
                    if (!rule.isValid) {
                      return Text(
                        tr('Invalid expression', 'Espressione non valida'),
                      );
                    }
                    return Text(
                      hits.isEmpty
                          ? tr(
                              'No group matches, for now',
                              'Nessun gruppo corrisponde, per ora',
                            )
                          : tr(
                              'Matching groups (${hits.length}): ${hits.take(6).join(', ')}${hits.length > 6 ? '…' : ''}',
                              'Gruppi che corrispondono (${hits.length}): '
                                  '${hits.take(6).join(', ')}'
                                  '${hits.length > 6 ? '…' : ''}',
                            ),
                      style: Theme.of(context).textTheme.bodySmall,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        FilledButton(
          onPressed: rule.isValid ? () => Navigator.pop(context, rule) : null,
          child: Text(tr('Save', 'Salva')),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ history

/// "History" tab: versions of the playlist to restore and what changed at every
/// update.
class SourceHistory extends StatefulWidget {
  const SourceHistory({
    super.key,
    required this.library,
    required this.sourceId,
  });

  final LibraryController library;
  final String sourceId;

  @override
  State<SourceHistory> createState() => _SourceHistoryState();
}

class _SourceHistoryState extends State<SourceHistory> {
  late Future<List<ChangeRecord>> _changes;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _open(HistoryScope scope, PlaylistSource source) =>
      showVersionHistory(context, widget.library, scope, source);

  void _reload() => _changes = widget.library.changeHistory(widget.sourceId);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final source = widget.library.sources
        .where((s) => s.id == widget.sourceId)
        .firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(tr('Versions', 'Versioni'), style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          tr(
            'Every change is saved by itself: you can see what changed and '
                'go back whenever you like.',
            'Ogni modifica si salva da sola: puoi vedere che cosa è cambiato e '
                'tornare indietro quando vuoi.',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (source?.kind == SourceKind.derived)
              FilledButton.icon(
                key: const Key('history-content'),
                onPressed: () => _open(HistoryScope.editor, source!),
                icon: const Icon(Icons.history),
                label: Text(
                  tr('Contents of the playlist', 'Contenuto della playlist'),
                ),
              ),
            if (source != null)
              FilledButton.tonalIcon(
                key: const Key('history-settings'),
                onPressed: () => _open(HistoryScope.playlist, source),
                icon: const Icon(Icons.tune),
                label: Text(
                  tr(
                    'Settings, groups and rules',
                    'Impostazioni, gruppi e regole',
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          tr('Updates', 'Aggiornamenti'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        FutureBuilder(
          future: _changes,
          builder: (context, snap) {
            if (snap.error case final e?) {
              return LoadFailed(
                e,
                () => setState(() {
                  _reload();
                }),
              );
            }
            final list = snap.data;
            if (list == null) return const LinearProgressIndicator();
            if (list.isEmpty) {
              return Text(
                tr(
                  'No changes yet: here you will see the channels added, removed '
                      'or changed at every update.',
                  'Ancora nessun cambiamento: qui vedrai i canali aggiunti, '
                      'tolti o modificati a ogni aggiornamento.',
                ),
              );
            }
            return Column(children: [for (final r in list) _ChangeTile(r)]);
          },
        ),
      ],
    );
  }
}

/// Summary of an update, e.g. `+3 · −1 · 2 links changed`.
String summarizeChanges(PlaylistChanges c) => [
  if (c.added > 0) tr('+${c.added} new', '+${c.added} nuovi'),
  if (c.removed > 0) tr('−${c.removed} removed', '−${c.removed} tolti'),
  if (c.urlChanged > 0)
    tr('${c.urlChanged} links changed', '${c.urlChanged} link cambiati'),
  if (c.groupChanged > 0)
    tr(
      '${c.groupChanged} moved to another group',
      '${c.groupChanged} spostati di gruppo',
    ),
].join(' · ');

class _ChangeTile extends StatelessWidget {
  const _ChangeTile(this.record);

  final ChangeRecord record;

  @override
  Widget build(BuildContext context) {
    final c = record.changes;
    final more = c.total - c.details.length;
    return ExpansionTile(
      leading: const Icon(Icons.update),
      title: Text(formatWhen(record.at)),
      subtitle: Text(summarizeChanges(c)),
      children: [
        for (final d in c.details)
          ListTile(
            dense: true,
            leading: Icon(switch (d.kind) {
              ChangeKind.added => Icons.add_circle_outline,
              ChangeKind.removed => Icons.remove_circle_outline,
              ChangeKind.url => Icons.link,
              ChangeKind.group => Icons.drive_file_move_outline,
            }),
            title: Text(d.title),
            subtitle: Text(switch (d.kind) {
              ChangeKind.added => tr('New', 'Nuovo'),
              ChangeKind.removed => tr('Removed', 'Tolto'),
              ChangeKind.url => tr('Link changed', 'Link cambiato'),
              ChangeKind.group => tr(
                'From “${d.before ?? 'no group'}” to “${d.after ?? 'no group'}”',
                'Da "${d.before ?? 'senza gruppo'}" a '
                    '"${d.after ?? 'senza gruppo'}"',
              ),
            }),
          ),
        if (more > 0)
          ListTile(
            dense: true,
            title: Text(
              tr('… and $more more changes', '… e altri $more cambiamenti'),
            ),
          ),
      ],
    );
  }
}
