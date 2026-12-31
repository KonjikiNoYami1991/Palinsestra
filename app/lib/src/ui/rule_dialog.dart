// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart'
    show ProgrammeQuery, SafePattern, TitleMatch;
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';

import '../local_recorder.dart';
import 'guide_page.dart' show formatDay, formatSpan;
import 'record_now.dart' show allowedToRecord;

/// Automatic recording rule: new (from [title] and [channel]) or to edit
/// ([rule]).
Future<void> showRuleDialog(
  BuildContext context,
  LocalRecorder recorder, {
  RecordRule? rule,
  String title = '',
  ChannelNode? channel,
}) => showDialog<void>(
  context: context,
  builder: (_) => _RuleDialog(
    recorder: recorder,
    rule: rule,
    title: title,
    channel: channel,
  ),
);

class _RuleDialog extends StatefulWidget {
  const _RuleDialog({
    required this.recorder,
    required this.rule,
    required this.title,
    required this.channel,
  });

  final LocalRecorder recorder;
  final RecordRule? rule;
  final String title;
  final ChannelNode? channel;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late final _text = TextEditingController(
    text: widget.rule?.text ?? widget.title.trim(),
  );
  late TitleMatch _match =
      widget.rule?.match ??
      (widget.title.isEmpty ? TitleMatch.contains : TitleMatch.exact);
  late final Set<int> _days = {...?widget.rule?.days};
  late int? _from = widget.rule?.fromMinute;
  late int? _to = widget.rule?.toMinute;
  late int _keep = widget.rule?.keep ?? 0;
  late bool _everywhere = widget.rule?.everywhere ?? false;

  /// Channels and groups chosen (none = everywhere).
  final _places = <_Place>[];

  // Advanced part.
  late final _label = TextEditingController(text: widget.rule?.label ?? '');
  late bool _caseSensitive = widget.rule?.caseSensitive ?? false;
  late final _include = TextEditingController(
    text: _filterText(widget.rule?.include),
  );
  late final _exclude = TextEditingController(
    text: _filterText(widget.rule?.exclude),
  );
  late Repeats _repeats = widget.rule?.repeats ?? Repeats.skip;
  late String? _fromDate = widget.rule?.fromDate;
  late String? _toDate = widget.rule?.toDate;
  late final _min = _number(widget.rule?.minMinutes, zeroIsEmpty: true);
  late final _max = _number(widget.rule?.maxMinutes, zeroIsEmpty: true);
  late final _before = _number(widget.rule?.before);
  late final _after = _number(widget.rule?.after);
  late final _folder = TextEditingController(text: widget.rule?.folder ?? '');
  late final _fileName = TextEditingController(
    text: widget.rule?.fileName ?? '',
  );
  late final _limit = _number(widget.rule?.limit, zeroIsEmpty: true);
  late int _priority = widget.rule?.priority ?? 1;
  String? _error;
  List<FoundProgramme>? _found;

  /// Channels the last preview could not record, with the reason.
  Map<String, String> _blocked = const {};

  static const _dayNames = [
    'Lunedì',
    'Martedì',
    'Mercoledì',
    'Giovedì',
    'Venerdì',
    'Sabato',
    'Domenica',
  ];
  static const _keepChoices = [0, 1, 3, 5, 10, 20, 50];
  static const _filterWords = {
    FilterField.title: 'titolo',
    FilterField.subtitle: 'sottotitolo',
    FilterField.description: 'trama',
  };

  static TextEditingController _number(int? n, {bool zeroIsEmpty = false}) =>
      TextEditingController(
        text: n == null || (zeroIsEmpty && n == 0) ? '' : '$n',
      );

  /// One filter per line; `titolo:`, `sottotitolo:` or `trama:` in front
  /// looks in that place only.
  static String _filterText(List<RuleFilter>? all) => [
    for (final f in all ?? const <RuleFilter>[])
      '${_filterWords[f.field] == null ? '' : '${_filterWords[f.field]}: '}'
          '${f.text}',
  ].join('\n');

  static List<RuleFilter> _filters(String text) => [
    for (final raw in text.split('\n'))
      if (raw.trim().isNotEmpty)
        () {
          final line = raw.trim();
          final m = RegExp(
            r'^(titolo|sottotitolo|trama)\s*:\s*(.+)$',
            caseSensitive: false,
          ).firstMatch(line);
          if (m == null) return RuleFilter(line);
          final field = _filterWords.entries
              .firstWhere((e) => e.value == m[1]!.toLowerCase())
              .key;
          return RuleFilter(m[2]!.trim(), field);
        }(),
  ];

  /// The rule already uses something of the advanced part: shown open.
  late final bool _advancedOpen = () {
    final r = widget.rule;
    return r != null &&
        (r.label != null ||
            r.caseSensitive ||
            r.include.isNotEmpty ||
            r.exclude.isNotEmpty ||
            r.repeats != Repeats.skip ||
            r.fromDate != null ||
            r.toDate != null ||
            r.minMinutes > 0 ||
            r.maxMinutes > 0 ||
            r.before != null ||
            r.after != null ||
            r.folder != null ||
            r.fileName != null ||
            r.limit > 0 ||
            r.priority != 1);
  }();

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    if (rule != null) {
      for (final (i, id) in rule.channelIds.indexed) {
        _places.add(
          _Place(
            i < rule.channelNames.length ? rule.channelNames[i] : id,
            id: id,
          ),
        );
      }
      for (final g in rule.groups) {
        _places.add(_Place('Gruppo: ${g.join(' › ')}', group: g));
      }
    } else if (widget.channel case final node?) {
      final id = widget.recorder.channelOf(node)?.id;
      if (id != null) _places.add(_Place(node.name, id: id));
    }
  }

  @override
  void dispose() {
    for (final c in [
      _text,
      _label,
      _include,
      _exclude,
      _min,
      _max,
      _before,
      _after,
      _folder,
      _fileName,
      _limit,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  RecordRule? _rule() {
    final text = _text.text.trim();
    String? problem;
    if (text.isEmpty || text.length > 200) {
      problem = 'Scrivi il titolo da cercare';
    } else if (_match == TitleMatch.regex) {
      try {
        SafePattern.parse(text, caseSensitive: _caseSensitive);
      } on FormatException catch (e) {
        problem = e.message;
      }
    } else if (ProgrammeQuery(text).isEmpty) {
      problem = 'Scrivi il titolo da cercare';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return null;
    }
    int? n(TextEditingController c) => int.tryParse(c.text.trim());
    try {
      final rule = RecordRule.fromJson({
        'id': widget.rule?.id ?? RecordRule.newId(),
        'text': text,
        'label': _label.text,
        'match': _match.name,
        'caseSensitive': _caseSensitive,
        'everywhere': _everywhere,
        'channelIds': [for (final p in _places) ?p.id],
        'channelNames': [
          for (final p in _places)
            if (p.id != null) p.label,
        ],
        'groups': [for (final p in _places) ?p.group],
        'days': _days.toList(),
        'fromMinute': _from,
        'toMinute': _to,
        'fromDate': _fromDate,
        'toDate': _toDate,
        'minMinutes': n(_min) ?? 0,
        'maxMinutes': n(_max) ?? 0,
        'include': [for (final f in _filters(_include.text)) f.toJson()],
        'exclude': [for (final f in _filters(_exclude.text)) f.toJson()],
        'repeats': _repeats.name,
        'before': n(_before),
        'after': n(_after),
        'folder': _folder.text,
        'fileName': _fileName.text,
        'keep': _keep,
        'limit': n(_limit) ?? 0,
        'priority': _priority,
        'enabled': widget.rule?.enabled ?? true,
      });
      setState(() => _error = null);
      return rule;
    } on FormatException catch (e) {
      setState(() => _error = 'Un valore non va bene (${e.message})');
      return null;
    }
  }

  Future<void> _preview() async {
    final rule = _rule();
    if (rule == null) return;
    final blocked = <String, String>{};
    final found = await widget.recorder.preview(rule, blocked: blocked);
    if (mounted) {
      setState(() {
        _found = found;
        _blocked = blocked;
      });
    }
  }

  Future<void> _save() async {
    final rule = _rule();
    if (rule == null) return;
    if (widget.channel case final c?
        when !await allowedToRecord(widget.recorder, c)) {
      return;
    }
    await widget.recorder.saveRule(rule);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _addPlaces() async {
    final picked = await showDialog<List<_Place>>(
      context: context,
      builder: (_) => _PlacePicker(
        channels: widget.recorder.index.channels,
        chosen: _places,
      ),
    );
    if (picked != null && mounted) {
      setState(
        () => _places
          ..clear()
          ..addAll(picked),
      );
    }
  }

  Widget _date(
    String label,
    Key key,
    String? value,
    ValueChanged<String?> set,
  ) => InputChip(
    key: key,
    label: Text(value == null ? '$label: sempre' : '$label $value'),
    deleteButtonTooltipMessage: 'Togli la data',
    onDeleted: value == null ? null : () => setState(() => set(null)),
    onPressed: () async {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(value ?? '') ?? now,
        firstDate: DateTime(now.year - 1),
        lastDate: DateTime(now.year + 5),
      );
      if (picked != null && mounted) {
        setState(
          () => set(
            '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}',
          ),
        );
      }
    },
  );

  Widget _minutes(
    String label,
    Key key,
    TextEditingController c, {
    String? hint,
  }) => SizedBox(
    width: 230,
    child: TextField(
      key: key,
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(5),
      ],
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );

  List<Widget> _advanced(ThemeData t) => [
    TextField(
      key: const Key('rule-label'),
      controller: _label,
      maxLength: 100,
      decoration: const InputDecoration(
        labelText: 'Nome della regola',
        hintText: 'Vuoto = il titolo cercato',
        counterText: '',
      ),
    ),
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Distingui maiuscole e minuscole'),
      value: _caseSensitive,
      onChanged: (v) => setState(() => _caseSensitive = v!),
    ),
    TextField(
      key: const Key('rule-include'),
      controller: _include,
      minLines: 1,
      maxLines: 4,
      decoration: const InputDecoration(
        labelText: 'Deve contenere almeno una di queste',
        hintText: 'Una per riga, per esempio: prima visione',
      ),
    ),
    TextField(
      key: const Key('rule-exclude'),
      controller: _exclude,
      minLines: 1,
      maxLines: 4,
      decoration: const InputDecoration(
        labelText: 'Non deve contenere nessuna di queste',
        hintText: 'Una per riga, per esempio: replica',
        helperText:
            'Si cerca in titolo, sottotitolo e trama. Per un posto solo '
            'comincia la riga con titolo:, sottotitolo: o trama:',
        helperMaxLines: 3,
      ),
    ),
    DropdownMenu<Repeats>(
      label: const Text('Se una puntata torna in onda'),
      width: 340,
      initialSelection: _repeats,
      onSelected: (v) => setState(() => _repeats = v ?? _repeats),
      dropdownMenuEntries: const [
        DropdownMenuEntry(
          value: Repeats.skip,
          label: 'Registrala una volta sola',
        ),
        DropdownMenuEntry(
          value: Repeats.perChannel,
          label: 'Una volta per ogni canale',
        ),
        DropdownMenuEntry(
          value: Repeats.all,
          label: 'Registra ogni messa in onda',
        ),
      ],
    ),
    Text('Periodo in cui vale', style: t.textTheme.titleSmall),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _date(
          'Dal',
          const Key('rule-date-from'),
          _fromDate,
          (v) => _fromDate = v,
        ),
        _date('Al', const Key('rule-date-to'), _toDate, (v) => _toDate = v),
      ],
    ),
    Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _minutes('Durata minima (minuti)', const Key('rule-min'), _min),
        _minutes('Durata massima (minuti)', const Key('rule-max'), _max),
        _minutes(
          'Minuti in più prima',
          const Key('rule-before'),
          _before,
          hint: 'Come nelle impostazioni',
        ),
        _minutes(
          'Minuti in più dopo',
          const Key('rule-after'),
          _after,
          hint: 'Come nelle impostazioni',
        ),
      ],
    ),
    TextField(
      key: const Key('rule-folder'),
      controller: _folder,
      maxLength: 200,
      decoration: const InputDecoration(
        labelText: 'Sottocartella delle registrazioni',
        hintText: 'Per esempio: Serie/Montalbano',
        counterText: '',
      ),
    ),
    TextField(
      key: const Key('rule-file'),
      controller: _fileName,
      maxLength: 120,
      decoration: const InputDecoration(
        labelText: 'Nome dei file',
        hintText: 'Vuoto = data-ora-canale-trasmissione',
        helperText:
            'Puoi usare {title}, {channel}, {date} e {time}. I segni che '
            'Windows non accetta si tolgono da soli.',
        helperMaxLines: 3,
        counterText: '',
      ),
    ),
    _minutes(
      'Fermati dopo (registrazioni)',
      const Key('rule-limit'),
      _limit,
      hint: 'Mai',
    ),
    DropdownMenu<int>(
      label: const Text('Se il fornitore non ha collegamenti liberi'),
      width: 340,
      initialSelection: _priority,
      onSelected: (v) => setState(() => _priority = v ?? _priority),
      dropdownMenuEntries: const [
        DropdownMenuEntry(value: 2, label: 'Questa regola passa davanti'),
        DropdownMenuEntry(value: 1, label: 'Vale chi è arrivato prima'),
        DropdownMenuEntry(value: 0, label: 'Questa regola lascia il posto'),
      ],
    ),
    Text(
      'Vale per gli abbonamenti che dichiarano quanti collegamenti danno '
      '(Xtream Codes). Chi resta fuori prende la prossima replica; le '
      'registrazioni scelte a mano non si toccano.',
      style: t.textTheme.bodySmall,
    ),
  ];

  static String _hm(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:'
      '${(minute % 60).toString().padLeft(2, '0')}';

  Widget _time(String label, Key key, int? value, ValueChanged<int?> set) =>
      InputChip(
        key: key,
        label: Text(value == null ? '$label: sempre' : '$label ${_hm(value)}'),
        deleteButtonTooltipMessage: 'Togli l\'orario',
        onDeleted: value == null ? null : () => setState(() => set(null)),
        onPressed: () async {
          final picked = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(
              hour: (value ?? 1200) ~/ 60,
              minute: (value ?? 1200) % 60,
            ),
          );
          if (picked != null && mounted) {
            setState(() => set(picked.hour * 60 + picked.minute));
          }
        },
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final found = _found;
    return AlertDialog(
      title: Text(
        widget.rule == null ? 'Registra sempre' : 'Modifica la regola',
      ),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            TextField(
              key: const Key('rule-text'),
              controller: _text,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Titolo della trasmissione',
                errorText: _error,
              ),
              onSubmitted: (_) => _preview(),
            ),
            DropdownMenu<TitleMatch>(
              label: const Text('Il titolo'),
              width: 300,
              initialSelection: _match,
              onSelected: (v) => setState(() => _match = v ?? _match),
              dropdownMenuEntries: const [
                DropdownMenuEntry(
                  value: TitleMatch.exact,
                  label: 'È proprio questo',
                ),
                DropdownMenuEntry(
                  value: TitleMatch.startsWith,
                  label: 'Comincia così',
                ),
                DropdownMenuEntry(
                  value: TitleMatch.contains,
                  label: 'Contiene queste parole',
                ),
                DropdownMenuEntry(
                  value: TitleMatch.regex,
                  label: "Corrisponde a un'espressione regolare",
                ),
              ],
            ),
            if (_match == TitleMatch.regex)
              Text(
                r'Esempi: ^tg\d (inizia con «tg» e una cifra), film|cinema '
                r'(uno dei due). Niente (?=…), (?!…) né \1: per escludere '
                'qualcosa usa «Non deve contenere» nelle opzioni avanzate.',
                style: t.textTheme.bodySmall,
              ),
            if (_match == TitleMatch.contains || _match == TitleMatch.regex)
              CheckboxListTile(
                key: const Key('rule-everywhere'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Cerca anche in sottotitolo e trama'),
                value: _everywhere,
                onChanged: (v) => setState(() => _everywhere = v!),
              ),
            Text('Dove', style: t.textTheme.titleSmall),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_places.isEmpty) const Text('Su tutti i canali'),
                for (final p in _places)
                  InputChip(
                    label: Text(p.label),
                    deleteButtonTooltipMessage: 'Togli ${p.label}',
                    onDeleted: () => setState(() => _places.remove(p)),
                  ),
                ActionChip(
                  key: const Key('rule-places'),
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('Canali o gruppi…'),
                  onPressed: _addPlaces,
                ),
              ],
            ),
            Text('Giorni (nessuno = tutti)', style: t.textTheme.titleSmall),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, name) in _dayNames.indexed)
                  FilterChip(
                    label: Text(name),
                    selected: _days.contains(i + 1),
                    onSelected: (on) => setState(
                      () => on ? _days.add(i + 1) : _days.remove(i + 1),
                    ),
                  ),
              ],
            ),
            Text('Ora d\'inizio', style: t.textTheme.titleSmall),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _time('Dalle', const Key('rule-from'), _from, (v) => _from = v),
                _time('Alle', const Key('rule-to'), _to, (v) => _to = v),
              ],
            ),
            DropdownMenu<int>(
              label: const Text('Da conservare'),
              width: 300,
              initialSelection: _keep,
              onSelected: (v) => setState(() => _keep = v ?? _keep),
              dropdownMenuEntries: [
                for (final n in {..._keepChoices, _keep}.toList()..sort())
                  DropdownMenuEntry(
                    value: n,
                    label: n == 0
                        ? 'Tutte'
                        : n == 1
                        ? "Solo l'ultima (elimina le altre)"
                        : 'Le ultime $n (elimina le altre)',
                  ),
              ],
            ),
            ExpansionTile(
              key: const Key('rule-advanced'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              initiallyExpanded: _advancedOpen,
              maintainState: true,
              title: const Text('Opzioni avanzate'),
              subtitle: const Text(
                'Filtri, repliche, periodo, durata, cartella, nome dei file',
              ),
              children: [
                for (final w in _advanced(t))
                  Padding(padding: const EdgeInsets.only(top: 12), child: w),
              ],
            ),
            OutlinedButton.icon(
              key: const Key('rule-preview'),
              onPressed: _preview,
              icon: const Icon(Icons.search),
              label: const Text('Che cosa registrerebbe?'),
            ),
            for (final MapEntry(:key, :value) in _blocked.entries)
              Text(
                'Non registra su $key: $value',
                style: TextStyle(color: t.colorScheme.error),
              ),
            if (found != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  found.isEmpty
                      ? 'Niente nei prossimi 7 giorni. La regola resta e '
                            'vale per la guida che arriverà.'
                      : [
                          for (final f in found.take(8))
                            '${formatDay(f.start)} ${formatSpan(f.start, f.stop)}'
                                ' · ${f.channel.node.name} · '
                                '${f.programme.title}',
                          if (found.length > 8) '… e altre ${found.length - 8}',
                        ].join('\n'),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        FilledButton(
          key: const Key('rule-save'),
          onPressed: _save,
          child: const Text('Salva'),
        ),
      ],
    );
  }
}

/// A channel or a group of the rule.
final class _Place {
  const _Place(this.label, {this.id, this.group});

  final String label;
  final String? id;
  final List<String>? group;

  String get key => id ?? '\n${group!.join('\n')}';
}

/// Chooses channels and groups, with a search: a library can have tens of
/// thousands of channels, so only the first matches are shown.
class _PlacePicker extends StatefulWidget {
  const _PlacePicker({required this.channels, required this.chosen});

  final List<ServedChannel> channels;
  final List<_Place> chosen;

  @override
  State<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<_PlacePicker> {
  late final _chosen = {for (final p in widget.chosen) p.key: p};
  late final List<_Place> _all = () {
    final groups = <String, _Place>{};
    for (final c in widget.channels) {
      for (var i = 1; i <= c.group.length; i++) {
        final path = c.group.sublist(0, i);
        final p = _Place('Gruppo: ${path.join(' › ')}', group: path);
        groups.putIfAbsent(p.key, () => p);
      }
    }
    return [
      ...groups.values,
      for (final c in widget.channels) _Place(c.node.name, id: c.id),
    ];
  }();
  String _words = '';

  static const _shown = 200;

  @override
  Widget build(BuildContext context) {
    final words = ProgrammeQuery.fold(_words).split(' ')
      ..removeWhere((w) => w.isEmpty);
    final found = [
      // What is already chosen stays on top, so it can be removed.
      if (words.isEmpty) ..._chosen.values,
      for (final p in _all)
        if (!(words.isEmpty && _chosen.containsKey(p.key)) &&
            words.every(ProgrammeQuery.fold(p.label).contains))
          p,
    ];
    return AlertDialog(
      title: const Text('Canali o gruppi'),
      content: SizedBox(
        width: 440,
        height: 460,
        child: Column(
          children: [
            TextField(
              key: const Key('places-search'),
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Cerca un canale o un gruppo',
              ),
              onChanged: (v) => setState(() => _words = v),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: found.length > _shown ? _shown + 1 : found.length,
                itemBuilder: (_, i) {
                  if (i == _shown) {
                    return ListTile(
                      title: Text(
                        'Altri ${found.length - _shown}: scrivi qualche '
                        'lettera per trovarli',
                      ),
                    );
                  }
                  final p = found[i];
                  return CheckboxListTile(
                    dense: true,
                    secondary: Icon(
                      p.group == null ? Icons.tv : Icons.folder_outlined,
                    ),
                    title: Text(p.label),
                    value: _chosen.containsKey(p.key),
                    onChanged: (on) => setState(
                      () => on! ? _chosen[p.key] = p : _chosen.remove(p.key),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        FilledButton(
          key: const Key('places-done'),
          onPressed: () => Navigator.pop(context, _chosen.values.toList()),
          child: Text(
            _chosen.isEmpty ? 'Tutti i canali' : 'Scegli (${_chosen.length})',
          ),
        ),
      ],
    );
  }
}
