// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart' show SourceRule;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart' show DeviceException;
import 'device_lists_page.dart' show ListsCall;
import 'export_dialog.dart';
import 'guide_sources_dialog.dart';
import 'page_scaffold.dart';
import 'playlist_manager.dart' show formatEvery, formatWhen;
import 'several_dialog.dart';
import 'source_history.dart'
    show RuleDialog, describeRule, placeOfRule, ruleIcon;

typedef _Json = Map<String, Object?>;

/// How often a playlist can be read again, in minutes (0 = only by hand).
const _intervals = [0, 60, 360, 720, 1440, 10080];

String _every(int minutes) => minutes == 0
    ? tr('Only by hand', 'Solo a mano')
    : tr(
        'Every ${formatEvery(Duration(minutes: minutes))}',
        'Ogni ${formatEvery(Duration(minutes: minutes))}',
      );

/// The other settings of a playlist, of this device or another: update, new
/// groups, guides, User-Agent, login and rules.
///
/// Only rows to choose from: they suit finger, mouse and arrows.
class ListSettingsPage extends StatefulWidget {
  const ListSettingsPage({
    super.key,
    required this.call,
    required this.list,
    required this.name,
    this.groups,
    this.own,
    this.export = false,
  });

  final ListsCall call;
  final String list;
  final String name;

  /// Group names, for the preview of the rules.
  final Future<List<String>> Function()? groups;

  /// See [showListExport].
  final List<String> Function()? own;

  /// It can be exported to a file (older devices do not know how).
  final bool export;

  @override
  State<ListSettingsPage> createState() => _ListSettingsPageState();
}

class _ListSettingsPageState extends State<ListSettingsPage> {
  _Json? _data;
  String? _error;
  int _pending = 0;
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      _data = await widget.call('settings', {'id': widget.list});
      _error = null;
    } on DeviceException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() {});
  }

  /// One change at a time, in the order they were made, then read again.
  Future<bool> _send(String path, _Json data, [String? done]) {
    _pending++;
    // A rule waiting for its turn is sent also if the page was left.
    if (mounted) setState(() {});
    final result = _queue.then((_) => _change(path, data, done));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<bool> _change(String path, _Json data, String? done) async {
    var ok = false;
    String said;
    try {
      await widget.call(path, {'id': widget.list, ...data});
      ok = true;
      said = done ?? tr('Saved', 'Salvato');
    } on DeviceException catch (e) {
      said = e.message;
    }
    if (ok) await _load();
    _pending--;
    if (!mounted) return ok;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(said)));
    return ok;
  }

  List<_Json> _all(String key) => switch (_data?[key]) {
    final List<Object?> all => all.whereType<_Json>().toList(),
    _ => const [],
  };

  List<SourceRule> get _rules =>
      _all('rules').map(SourceRule.fromJson).nonNulls.toList();

  Future<void> _chooseEvery(int now) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Automatic update', 'Aggiornamento automatico')),
        scrollable: true,
        content: RadioGroup<int>(
          groupValue: now,
          onChanged: (v) => Navigator.pop(context, v),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in {..._intervals, now}.toList()..sort())
                RadioListTile(
                  value: m,
                  autofocus: m == now,
                  title: Text(_every(m)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', 'Annulla')),
          ),
        ],
      ),
    );
    if (picked != null && picked != now) await _send('edit', {'every': picked});
  }

  Future<void> _editText(
    String key,
    String title, {
    String initial = '',
    String? help,
    bool secret = false,
    bool empty = false,
  }) async {
    final text = await askText(
      context,
      title: title,
      initial: initial,
      help: help,
      secret: secret,
    );
    if (text == null || text == initial || text.isEmpty && !empty) return;
    await _send('edit', {key: text});
  }

  Future<void> _addGuide() async {
    final url = await askText(
      context,
      title: tr('Link of the XMLTV guide', 'Link della guida XMLTV'),
      help: tr('“https://” can be left out.', '«https://» si può omettere.'),
    );
    if (url == null || url.isEmpty) return;
    await _send('guides', {
      'url': url.contains('://') ? url : 'https://$url',
    }, tr('Guide added', 'Guida aggiunta'));
  }

  Future<void> _chooseGuides() async {
    final picked = await chooseGuideSources(
      context,
      (path, [data]) => widget.call(path, {'id': widget.list, ...?data}),
    );
    if (picked == null) return;
    await _send('guides', {
      'pick': picked,
    }, tr('Guides added', 'Guide aggiunte'));
  }

  Future<void> _removeGuide(String name) async {
    final sure = await _confirm(
      context,
      tr('Remove the guide “$name”?', 'Togliere la guida «$name»?'),
    );
    if (sure) {
      await _send('guides', {
        'remove': name,
      }, tr('Guide removed', 'Guida tolta'));
    }
  }

  Future<void> _removeGuides(List<String> names) async {
    final ticked = await chooseGuidesToRemove(context, names);
    if (ticked == null) return;
    await _send('guides', {
      'remove': ticked,
    }, tr('Guides removed', 'Guide tolte'));
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return PageScaffold(
      appBar: AppBar(
        title: Text(
          tr(
            'Settings of “${widget.name}”',
            'Impostazioni di «${widget.name}»',
          ),
        ),
        bottom: _pending > 0 || data == null && _error == null
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: ListView(
        // Messages at the bottom do not cover the last row.
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          if (_error case final error?)
            ListTile(
              autofocus: true,
              leading: const Icon(Icons.error_outline),
              title: Text(error),
              subtitle: Text(tr('Try again', 'Riprova')),
              onTap: _load,
            ),
          if (data != null) ..._tiles(data),
        ],
      ),
    );
  }

  List<Widget> _tiles(_Json data) {
    final every = data['every'] as int? ?? 0;
    final agent = data['agent'] as String?;
    final guides = _all('guides');
    final own = [
      for (final g in guides)
        if (g['mine'] == true) '${g['name']}',
    ];
    final rules = _rules;
    final on = rules.where((r) => r.enabled).length;
    DateTime? when(Object? ms) =>
        ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    return [
      ListTile(
        autofocus: true,
        leading: const Icon(Icons.schedule),
        title: Text(tr('Automatic update', 'Aggiornamento automatico')),
        subtitle: Text(
          [
            _every(every),
            if (when(data['checked'] ?? data['updated']) case final at?)
              tr(
                'last check ${formatWhen(at)}',
                'ultimo controllo ${formatWhen(at)}',
              ),
          ].join(' · '),
        ),
        onTap: () => _chooseEvery(every),
      ),
      if (data['adaptive'] case final bool adaptive)
        SwitchListTile(
          secondary: const Icon(Icons.auto_mode),
          title: Text(tr('Adaptive interval', 'Intervallo adattivo')),
          subtitle: Text(
            tr(
              'Check less often a list that never changes',
              'Controlla meno spesso una lista che non cambia mai',
            ),
          ),
          value: adaptive,
          onChanged: (v) => _send('edit', {'adaptive': v}),
        ),
      SwitchListTile(
        secondary: const Icon(Icons.fiber_new_outlined),
        title: Text(
          tr(
            'Show the new groups by themselves',
            'Mostra da soli i gruppi nuovi',
          ),
        ),
        subtitle: Text(
          tr(
            'Those the list will add later on',
            'Quelli che la lista aggiungerà più avanti',
          ),
        ),
        value: data['fresh'] == true,
        onChanged: (v) => _send('edit', {'fresh': v}),
      ),
      for (final g in guides)
        ListTile(
          leading: const Icon(Icons.event_note_outlined),
          title: Text(tr('TV guide: ${g['name']}', 'Guida TV: ${g['name']}')),
          subtitle: switch ((g['error'], when(g['updated']))) {
            (final String error, _) => Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            (_, final at?) => Text(
              tr('Updated ${formatWhen(at)}', 'Aggiornata ${formatWhen(at)}'),
            ),
            _ => null,
          },
          trailing: g['mine'] == true ? Text(tr('Remove', 'Togli')) : null,
          onTap: g['mine'] == true ? () => _removeGuide('${g['name']}') : null,
        ),
      if (data['removeGuides'] == true && own.length > 1)
        ListTile(
          leading: const Icon(Icons.checklist),
          title: Text(tr('Remove several guides', 'Togli più guide')),
          onTap: () => _removeGuides(own),
        ),
      ListTile(
        leading: const Icon(Icons.add),
        title: Text(tr('Add a TV guide', 'Aggiungi una guida TV')),
        subtitle: Text(
          tr('The link of an XMLTV guide', 'Il link di una guida XMLTV'),
        ),
        onTap: _addGuide,
      ),
      if (data['guideSources'] == true)
        ListTile(
          leading: const Icon(Icons.public),
          title: Text(
            tr('Choose a TV guide by country', 'Scegli una guida TV per Paese'),
          ),
          subtitle: Text(
            tr('From the lists of EPGImport', 'Dagli elenchi di EPGImport'),
          ),
          onTap: _chooseGuides,
        ),
      if (agent != null)
        ListTile(
          leading: const Icon(Icons.badge_outlined),
          title: const Text('User-Agent'),
          subtitle: Text(
            agent.isEmpty
                ? tr('Palinsestra\'s one', 'Quello di Palinsestra')
                : agent,
          ),
          onTap: () => _editText(
            'agent',
            'User-Agent',
            initial: agent,
            empty: true,
            help: tr(
              'Only if the provider asks for one. Empty = Palinsestra\'s one.',
              'Solo se il fornitore ne chiede uno. Vuoto = quello di '
                  'Palinsestra.',
            ),
          ),
        ),
      if (data['login'] == true)
        for (final (key, label) in [
          ('username', tr('User', 'Utente')),
          ('password', 'Password'),
          ('token', 'Token'),
        ])
          ListTile(
            leading: const Icon(Icons.key_outlined),
            title: Text(tr('Login: $label', 'Accesso: $label')),
            subtitle: Text(
              tr(
                'It stays as it was, if you do not change it',
                'Resta com\'era, se non lo cambi',
              ),
            ),
            onTap: () => _editText(key, label, secret: key != 'username'),
          ),
      ListTile(
        leading: const Icon(Icons.rule),
        title: Text(tr('Rules', 'Regole')),
        subtitle: Text(
          rules.isEmpty
              ? tr(
                  'They hide, rename and move by themselves at every update',
                  'Nascondono, rinominano e spostano da sole a ogni aggiornamento',
                )
              : tr(
                  '$on on out of ${rules.length}',
                  '$on accese su ${rules.length}',
                ),
        ),
        onTap: () async {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => _RulesPage(
                rules: rules,
                read: () async {
                  await _load();
                  return _error == null ? _rules : null;
                },
                groups: widget.groups,
                save: (all) => _send('rules', {
                  'rules': [for (final r in all) r.toJson()],
                }),
              ),
            ),
          );
        },
      ),
      if (widget.export)
        ListTile(
          leading: const Icon(Icons.file_download_outlined),
          title: Text(tr('Export to file', 'Esporta su file')),
          subtitle: Text(
            tr(
              'With your changes: order, groups, numbers and visible channels',
              'Con le tue modifiche: ordine, gruppi, numeri e canali visibili',
            ),
          ),
          onTap: () => showListExport(
            context,
            widget.call,
            widget.list,
            widget.name,
            own: widget.own,
          ),
        ),
    ];
  }
}

/// The rules, from first to last: every change is saved at once.
class _RulesPage extends StatefulWidget {
  const _RulesPage({
    required this.rules,
    required this.read,
    required this.save,
    this.groups,
  });

  final List<SourceRule> rules;

  /// The rules of the device as they are now (`null`: it does not answer).
  final Future<List<SourceRule>?> Function() read;
  final Future<bool> Function(List<SourceRule>) save;
  final Future<List<String>> Function()? groups;

  @override
  State<_RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<_RulesPage> {
  late List<SourceRule> _rules = widget.rules;

  int _waiting = 0;
  Future<void> _saving = Future.value();

  /// Applies [change], after the ones before it, to the rules the device has by
  /// then: others may have arrived from elsewhere. `null`: it can no longer be
  /// made.
  Future<void> _save(List<SourceRule>? Function(List<SourceRule> now) change) {
    setState(() => _waiting++);
    return _saving = _saving.then((_) async {
      String? said;
      final now = await widget.read();
      final rules = now == null ? null : change(now.toList());
      if (now == null) {
        said = tr(
          'The device does not answer: nothing has changed',
          'Il dispositivo non risponde: non è cambiato niente',
        );
      } else if (rules == null) {
        said = tr(
          'The rules have changed meanwhile: check and try again',
          'Le regole nel frattempo sono cambiate: controlla e riprova',
        );
      }
      final saved = rules != null && await widget.save(rules);
      if (!mounted) return;
      setState(() {
        _waiting--;
        _rules = (saved ? rules : now) ?? _rules;
      });
      if (said != null) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(said)));
      }
    });
  }

  Future<void> _edit([int? i, SourceRule? old]) async {
    final rule = await showDialog<SourceRule>(
      context: context,
      builder: (_) => RuleDialog(groups: widget.groups?.call(), initial: old),
    );
    if (rule == null || !mounted) return;
    await _save((now) {
      final at = i == null || old == null ? -1 : placeOfRule(now, i, old);
      // New, or removed elsewhere meanwhile: it goes at the end.
      return at < 0 ? (now..add(rule)) : (now..[at] = rule);
    });
  }

  Future<void> _options(int i) async {
    final r = _rules[i];
    final picked = await showDialog<VoidCallback>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(describeRule(r)),
        children: [
          for (final (n, (label, run)) in <(String, VoidCallback)>[
            (tr('Edit…', 'Modifica…'), () => _edit(i, r)),
            (
              r.enabled ? tr('Turn off', 'Spegni') : tr('Turn on', 'Accendi'),
              () => _save((now) {
                final at = placeOfRule(now, i, r);
                return at < 0
                    ? null
                    : (now..[at] = r.copyWith(enabled: !r.enabled));
              }),
            ),
            if (i > 0) (tr('Move up', 'Sposta su'), () => _move(i, r, -1)),
            if (i < _rules.length - 1)
              (tr('Move down', 'Sposta giù'), () => _move(i, r, 1)),
            (
              tr('Remove', 'Togli'),
              () => _save((now) {
                final at = placeOfRule(now, i, r);
                return at < 0 ? null : (now..removeAt(at));
              }),
            ),
          ].indexed)
            ListTile(
              autofocus: n == 0,
              title: Text(label),
              onTap: () => Navigator.pop(context, run),
            ),
        ],
      ),
    );
    picked?.call();
  }

  void _move(int i, SourceRule rule, int by) => unawaited(
    _save((now) {
      final at = placeOfRule(now, i, rule), to = at + by;
      if (at < 0) return null;
      return to < 0 || to >= now.length
          ? now
          : (now..insert(to, now.removeAt(at)));
    }),
  );

  @override
  Widget build(BuildContext context) => PageScaffold(
    appBar: AppBar(
      title: Text(tr('Rules', 'Regole')),
      bottom: _waiting > 0
          ? const PreferredSize(
              preferredSize: Size.fromHeight(4),
              child: LinearProgressIndicator(),
            )
          : null,
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            tr(
              'They are applied from the first to the last at every update. '
                  'The original list does not change.',
              'Si applicano dalla prima all\'ultima a ogni aggiornamento. La '
                  'lista originale non cambia.',
            ),
          ),
        ),
        for (final (i, r) in _rules.indexed)
          ListTile(
            autofocus: i == 0,
            leading: Icon(ruleIcon(r.action)),
            title: Text(
              describeRule(r),
              style: r.enabled
                  ? null
                  : TextStyle(color: Theme.of(context).disabledColor),
            ),
            trailing: r.enabled ? null : Text(tr('Off', 'Spenta')),
            onTap: () => _options(i),
          ),
        ListTile(
          autofocus: _rules.isEmpty,
          leading: const Icon(Icons.add),
          title: Text(tr('Add a rule', 'Aggiungi una regola')),
          onTap: _edit,
        ),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, String title) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Remove', 'Togli')),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for a text, possibly empty; `null` if cancelled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? help,
  bool secret = false,
  TextInputType? keyboard,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(
    title: title,
    initial: initial,
    help: help,
    secret: secret,
    keyboard: keyboard,
  ),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.initial,
    required this.secret,
    this.help,
    this.keyboard,
  });

  final String title;
  final String initial;
  final String? help;
  final bool secret;
  final TextInputType? keyboard;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: TextField(
      key: const Key('ask-text'),
      controller: _text,
      autofocus: true,
      autocorrect: false,
      obscureText: widget.secret,
      keyboardType: widget.keyboard,
      decoration: InputDecoration(helperText: widget.help, helperMaxLines: 3),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(onPressed: _done, child: const Text('OK')),
    ],
  );
}
