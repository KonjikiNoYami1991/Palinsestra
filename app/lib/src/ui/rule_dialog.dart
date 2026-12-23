// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart' show ProgrammeQuery, TitleMatch;
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';

import '../local_recorder.dart';
import 'guide_page.dart' show formatDay, formatSpan;
import 'record_now.dart' show allowedToRecord;

/// Regola di registrazione automatica: nuova (da [title] e [channel]) o da
/// modificare ([rule]).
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
  late final String? _channelId;
  late final String? _channelName;
  late bool _onlyChannel;
  String? _error;
  List<FoundProgramme>? _found;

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

  @override
  void initState() {
    super.initState();
    final node = widget.channel;
    _channelId =
        widget.rule?.channelId ??
        (node == null ? null : widget.recorder.channelOf(node)?.id);
    _channelName = widget.rule?.channel ?? node?.name;
    _onlyChannel = _channelId != null;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  RecordRule? _rule() {
    final text = _text.text.trim();
    if (ProgrammeQuery(text).isEmpty || text.length > 200) {
      setState(() => _error = 'Scrivi il titolo da cercare');
      return null;
    }
    setState(() => _error = null);
    return RecordRule(
      id: widget.rule?.id ?? RecordRule.newId(),
      text: text,
      match: _match,
      everywhere: widget.rule?.everywhere ?? false,
      channelId: _onlyChannel ? _channelId : null,
      channel: _onlyChannel ? _channelName : null,
      days: _days,
      fromMinute: _from,
      toMinute: _to,
      keep: _keep,
      enabled: widget.rule?.enabled ?? true,
    );
  }

  Future<void> _preview() async {
    final rule = _rule();
    if (rule == null) return;
    final found = await widget.recorder.preview(rule);
    if (mounted) setState(() => _found = found);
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
              width: 240,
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
              ],
            ),
            if (_channelId != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Solo su $_channelName'),
                value: _onlyChannel,
                onChanged: (v) => setState(() => _onlyChannel = v!),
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
            OutlinedButton.icon(
              key: const Key('rule-preview'),
              onPressed: _preview,
              icon: const Icon(Icons.search),
              label: const Text('Che cosa registrerebbe?'),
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
