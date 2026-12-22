// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'playlist_manager.dart' show formatWhen;

// ------------------------------------------------------ regole automatiche

/// Descrizione breve di una regola, per gli elenchi.
String describeRule(SourceRule r) {
  final how = switch (r.mode) {
    MatchMode.contains => 'contiene',
    MatchMode.equals => 'è',
    MatchMode.regex => 'corrisponde a',
  };
  final p = '"${r.pattern}"';
  final to = r.target.trim().isEmpty ? 'senza gruppo' : '"${r.target}"';
  return switch (r.action) {
    RuleAction.hideGroup => 'Nascondi i gruppi il cui nome $how $p',
    RuleAction.hideChannel => 'Nascondi i canali il cui nome $how $p',
    RuleAction.renameGroup => 'I gruppi il cui nome $how $p diventano $to',
    RuleAction.moveChannel => 'Sposta in $to i canali il cui nome $how $p',
  };
}

IconData ruleIcon(RuleAction a) => switch (a) {
  RuleAction.hideGroup => Icons.folder_off_outlined,
  RuleAction.hideChannel => Icons.visibility_off_outlined,
  RuleAction.renameGroup => Icons.drive_file_rename_outline,
  RuleAction.moveChannel => Icons.drive_file_move_outline,
};

/// Scheda "Regole": regole automatiche della playlist, in ordine. Ogni
/// modifica si salva subito (e resta nella cronologia delle scelte).
/// Niente trascinamento: su e giù con i pulsanti, anche col telecomando.
class RulesEditor extends StatefulWidget {
  const RulesEditor({super.key, required this.library, required this.sourceId});

  final LibraryController library;
  final String sourceId;

  @override
  State<RulesEditor> createState() => _RulesEditorState();
}

class _RulesEditorState extends State<RulesEditor> {
  List<SourceRule>? _rules;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final r = await widget.library.sourceRules(widget.sourceId);
    if (mounted) setState(() => _rules = r);
  }

  Future<void> _save(List<SourceRule> rules) async {
    setState(() => _rules = rules);
    await widget.library.setSourceRules(widget.sourceId, rules);
  }

  Future<void> _edit([int? index]) async {
    final rules = _rules ?? const [];
    final result = await showDialog<SourceRule>(
      context: context,
      builder: (_) => RuleDialog(
        library: widget.library,
        sourceId: widget.sourceId,
        initial: index == null ? null : rules[index],
      ),
    );
    if (result == null) return;
    await _save([
      for (var i = 0; i < rules.length; i++) i == index ? result : rules[i],
      if (index == null) result,
    ]);
  }

  void _move(int i, int delta) {
    final rules = [...?_rules];
    final r = rules.removeAt(i);
    rules.insert(i + delta, r);
    _save(rules);
  }

  Future<void> _copy() async {
    final text = await widget.library.exportChoices(widget.sourceId);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Scelte e regole copiate: incollale in un\'altra playlist',
        ),
      ),
    );
  }

  static bool get _desktop =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  static const _jsonType = XTypeGroup(
    label: 'Regole di Palinsestra (JSON)',
    extensions: ['json'],
  );

  /// Salva scelte e regole in un file JSON (stesso testo di "Copia").
  Future<void> _saveFile() async {
    final loc = await getSaveLocation(
      suggestedName: 'regole.json',
      acceptedTypeGroups: const [_jsonType],
    );
    if (loc == null) return;
    final text = await widget.library.exportChoices(widget.sourceId);
    final messenger = mounted ? ScaffoldMessenger.of(context) : null;
    try {
      await File(loc.path).writeAsString(text, flush: true);
      messenger?.showSnackBar(
        SnackBar(content: Text('Salvate in ${loc.path}')),
      );
    } on FileSystemException catch (e) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Salvataggio non riuscito: ${e.message}')),
      );
    }
  }

  Future<void> _openFile() async {
    final file = await openFile(acceptedTypeGroups: const [_jsonType]);
    if (file == null) return;
    final String text;
    try {
      text = await file.readAsString();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('File illeggibile')));
      }
      return;
    }
    await _apply(text.trim(), from: 'Nel file');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    await _apply(data?.text?.trim() ?? '', from: 'Negli appunti');
  }

  /// Sostituisce scelte e regole con [text] (JSON `palinsestra-regole`),
  /// dopo conferma.
  Future<void> _apply(String text, {required String from}) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (text.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text('$from non c\'è niente')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Incollare le regole?'),
        content: const Text(
          'Scelte e regole di questa playlist verranno sostituite da quelle '
          'copiate. Puoi sempre tornare indietro dalla scheda Cronologia.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sostituisci'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.library.importChoices(widget.sourceId, text);
      messenger.showSnackBar(const SnackBar(content: Text('Regole incollate')));
      await _reload();
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = _rules;
    if (rules == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Le regole si riapplicano da sole a ogni aggiornamento, in ordine '
          'dall\'alto: ognuna vede il risultato delle precedenti. La playlist '
          'originale non viene toccata.',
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
              label: const Text('Aggiungi regola'),
            ),
            OutlinedButton.icon(
              onPressed: _copy,
              icon: const Icon(Icons.copy),
              label: const Text('Copia regole'),
            ),
            OutlinedButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.paste),
              label: const Text('Incolla regole'),
            ),
            if (_desktop) ...[
              OutlinedButton.icon(
                key: const Key('rules-save-file'),
                onPressed: _saveFile,
                icon: const Icon(Icons.save_alt),
                label: const Text('Salva su file…'),
              ),
              OutlinedButton.icon(
                key: const Key('rules-open-file'),
                onPressed: _openFile,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Apri da file…'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (rules.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Nessuna regola. Esempi: nascondi i gruppi che contengono '
              '"XXX", rinomina "ITA | SPORT" in "Sport", sposta i canali che '
              'contengono "TG" in "Notizie".',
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
                  : const Text('Testo non valido: la regola non fa nulla'),
              onTap: () => _edit(i),
              trailing: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Switch(
                    value: rules[i].enabled,
                    onChanged: (v) => _save([
                      for (var j = 0; j < rules.length; j++)
                        j == i ? rules[j].copyWith(enabled: v) : rules[j],
                    ]),
                  ),
                  IconButton(
                    tooltip: 'Su',
                    onPressed: i == 0 ? null : () => _move(i, -1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Giù',
                    onPressed: i == rules.length - 1 ? null : () => _move(i, 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: 'Elimina',
                    onPressed: () => _save([...rules]..removeAt(i)),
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

/// Finestra per creare o modificare una regola, con anteprima dei gruppi
/// della playlist che corrispondono.
class RuleDialog extends StatefulWidget {
  const RuleDialog({
    super.key,
    required this.library,
    required this.sourceId,
    this.initial,
  });

  final LibraryController library;
  final String sourceId;
  final SourceRule? initial;

  @override
  State<RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<RuleDialog> {
  late RuleAction _action = widget.initial?.action ?? RuleAction.hideGroup;
  late MatchMode _mode = widget.initial?.mode ?? MatchMode.contains;
  late final _pattern = TextEditingController(text: widget.initial?.pattern);
  late final _target = TextEditingController(text: widget.initial?.target);
  late final Future<List<String>> _groups = widget.library.sourceGroups(
    widget.sourceId,
  );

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
  Widget build(BuildContext context) {
    final rule = _rule;
    return AlertDialog(
      title: Text(widget.initial == null ? 'Nuova regola' : 'Modifica regola'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<RuleAction>(
                initialValue: _action,
                decoration: const InputDecoration(labelText: 'Cosa fare'),
                items: const [
                  DropdownMenuItem(
                    value: RuleAction.hideGroup,
                    child: Text('Nascondi gruppi'),
                  ),
                  DropdownMenuItem(
                    value: RuleAction.hideChannel,
                    child: Text('Nascondi canali'),
                  ),
                  DropdownMenuItem(
                    value: RuleAction.renameGroup,
                    child: Text('Rinomina gruppi'),
                  ),
                  DropdownMenuItem(
                    value: RuleAction.moveChannel,
                    child: Text('Sposta canali in un gruppo'),
                  ),
                ],
                onChanged: (v) => setState(() => _action = v ?? _action),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<MatchMode>(
                initialValue: _mode,
                decoration: InputDecoration(
                  labelText: _action.onGroup
                      ? 'Quando il nome del gruppo'
                      : 'Quando il nome del canale',
                ),
                items: const [
                  DropdownMenuItem(
                    value: MatchMode.contains,
                    child: Text('contiene'),
                  ),
                  DropdownMenuItem(value: MatchMode.equals, child: Text('è')),
                  DropdownMenuItem(
                    value: MatchMode.regex,
                    child: Text('corrisponde all\'espressione regolare'),
                  ),
                ],
                onChanged: (v) => setState(() => _mode = v ?? _mode),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('rule-pattern'),
                controller: _pattern,
                decoration: const InputDecoration(
                  labelText: 'Testo (maiuscole indifferenti)',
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
                        ? 'Nuovo nome (vuoto = senza gruppo)'
                        : 'Gruppo di destinazione (vuoto = senza gruppo)',
                    helperText: 'Usa "|" per i sottogruppi, es. Italia | Sport',
                  ),
                ),
              ],
              if (_action.onGroup) ...[
                const SizedBox(height: 12),
                FutureBuilder(
                  future: _groups,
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
                      return const Text('Espressione non valida');
                    }
                    return Text(
                      hits.isEmpty
                          ? 'Nessun gruppo corrisponde, per ora'
                          : 'Gruppi che corrispondono (${hits.length}): '
                                '${hits.take(6).join(', ')}'
                                '${hits.length > 6 ? '…' : ''}',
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
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: rule.isValid ? () => Navigator.pop(context, rule) : null,
          child: const Text('Salva'),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- cronologia

/// Scheda "Cronologia": cosa è cambiato a ogni aggiornamento della playlist
/// e versioni precedenti delle scelte, da ripristinare.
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
  late Future<List<ChoiceSnapshot>> _choices;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _changes = widget.library.changeHistory(widget.sourceId);
    _choices = widget.library.choiceHistory(widget.sourceId);
  }

  Future<void> _restore(ChoiceSnapshot s) async {
    await widget.library.restoreChoices(widget.sourceId, s.choices);
    if (!mounted) return;
    setState(_reload);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Scelte riportate al ${formatWhen(s.at)}'),
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () async {
            final h = await widget.library.choiceHistory(widget.sourceId);
            if (h.isEmpty) return;
            await widget.library.restoreChoices(
              widget.sourceId,
              h.first.choices,
            );
            if (mounted) setState(_reload);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Aggiornamenti', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        FutureBuilder(
          future: _changes,
          builder: (context, snap) {
            final list = snap.data;
            if (list == null) return const LinearProgressIndicator();
            if (list.isEmpty) {
              return const Text(
                'Ancora nessun cambiamento: qui vedrai i canali aggiunti, '
                'tolti o modificati a ogni aggiornamento.',
              );
            }
            return Column(children: [for (final r in list) _ChangeTile(r)]);
          },
        ),
        const SizedBox(height: 24),
        Text('Le tue scelte', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Prima di ogni modifica (gruppi, nascosti, regole) viene salvata la '
          'versione precedente: puoi tornarci quando vuoi.',
          style: theme.textTheme.bodySmall,
        ),
        FutureBuilder(
          future: _choices,
          builder: (context, snap) {
            final list = snap.data;
            if (list == null) return const LinearProgressIndicator();
            if (list.isEmpty) {
              return const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Nessuna versione salvata.'),
              );
            }
            return Column(
              children: [
                for (final s in list)
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text('Prima di: ${s.label}'),
                    subtitle: Text(
                      '${formatWhen(s.at)} · ${summarizeChoices(s.choices)}',
                    ),
                    trailing: TextButton(
                      onPressed: () => _restore(s),
                      child: const Text('Ripristina'),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Riassunto di una versione delle scelte.
String summarizeChoices(SourceChoices c) {
  if (c.isEmpty) return 'tutto importato, nessuna regola';
  final f = c.filter;
  return [
    if (f.isPending) 'in attesa di scelta',
    if (f.excludedGroups.isNotEmpty)
      '${f.excludedGroups.length} gruppi esclusi',
    if (f.excludedVariants.isNotEmpty)
      '${f.excludedVariants.length} voci nascoste',
    if (c.rules.isNotEmpty)
      c.rules.length == 1 ? '1 regola' : '${c.rules.length} regole',
  ].join(' · ');
}

/// Riassunto di un aggiornamento, es. `+3 · −1 · 2 link cambiati`.
String summarizeChanges(PlaylistChanges c) => [
  if (c.added > 0) '+${c.added} nuovi',
  if (c.removed > 0) '−${c.removed} tolti',
  if (c.urlChanged > 0) '${c.urlChanged} link cambiati',
  if (c.groupChanged > 0) '${c.groupChanged} spostati di gruppo',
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
              ChangeKind.added => 'Nuovo',
              ChangeKind.removed => 'Tolto',
              ChangeKind.url => 'Link cambiato',
              ChangeKind.group =>
                'Da "${d.before ?? 'senza gruppo'}" a '
                    '"${d.after ?? 'senza gruppo'}"',
            }),
          ),
        if (more > 0)
          ListTile(dense: true, title: Text('… e altri $more cambiamenti')),
      ],
    );
  }
}
