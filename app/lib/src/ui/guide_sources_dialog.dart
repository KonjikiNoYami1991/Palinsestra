// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart' show RemoteRefused;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart' show DeviceException;
import 'device_lists_page.dart' show ListsCall;

typedef _Json = Map<String, Object?>;

/// The guides of EPGImport by country, for this device or another ([call]
/// answers `guideSources` and `guideCheck`). Returns those to add.
Future<List<String>?> chooseGuideSources(
  BuildContext context,
  ListsCall call,
) => showDialog<List<String>>(
  context: context,
  builder: (_) => _GuideSourcesDialog(call: call),
);

class _GuideSourcesDialog extends StatefulWidget {
  const _GuideSourcesDialog({required this.call});

  final ListsCall call;

  @override
  State<_GuideSourcesDialog> createState() => _GuideSourcesDialogState();
}

class _GuideSourcesDialogState extends State<_GuideSourcesDialog> {
  List<_Json>? _countries;
  _Json? _country;
  final _states = <String, _Json>{};
  final _picked = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(
      _ask('guideSources', const {}, (answer) {
        _countries = _all(answer['countries']);
      }),
    );
  }

  static List<_Json> _all(Object? list) =>
      list is List ? list.whereType<_Json>().toList() : const [];

  Future<void> _ask(
    String path,
    _Json data,
    void Function(_Json answer) take,
  ) async {
    String? error;
    _Json? answer;
    try {
      answer = await widget.call(path, data);
    } on DeviceException catch (e) {
      error = e.message;
    } on RemoteRefused catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (answer != null) take(answer);
    });
  }

  void _show(_Json? country) {
    setState(() => _country = country);
    final ids = [
      for (final c in _all(country?['choices']))
        if (_states[c['id']]?['ok'] != true) c['id']! as String,
    ];
    if (ids.isEmpty) return;
    unawaited(
      _ask('guideCheck', {'ids': ids}, (answer) {
        if (answer['states'] case final _Json states) {
          for (final MapEntry(:key, :value) in states.entries) {
            if (value is _Json) _states[key] = value;
          }
        }
      }),
    );
  }

  Widget _row(_Json choice) {
    final id = choice['id']! as String;
    final added = choice['added'] == true;
    final now = _states[id];
    final about = added
        ? tr('Already added', 'Già aggiunta')
        : now == null
        ? tr('Checking whether it answers…', 'Controllo se risponde…')
        : now['ok'] == true
        ? [
            '${now['host']}',
            if (now['bytes'] case final int b)
              '${(b / 1e6).toStringAsFixed(1)} MB',
          ].join(' · ')
        : tr(
            'Not usable now: ${now['why']}',
            'Ora non si può usare: ${now['why']}',
          );
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: added || _picked.contains(id),
      enabled: !added && now?['ok'] == true,
      onChanged: (on) =>
          setState(() => on == true ? _picked.add(id) : _picked.remove(id)),
      title: Text('${choice['name']}'),
      subtitle: Text(about),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final countries = _countries;
    return AlertDialog(
      title: Text(tr('TV guides by country', 'Guide TV per Paese')),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              tr(
                'Lists of EPGImport, read now from GitHub: the guides are made '
                    'by others, not by Palinsestra. Those that do not answer '
                    'cannot be chosen.',
                'Elenchi di EPGImport, letti adesso da GitHub: le guide le fanno '
                    'altri, non Palinsestra. Quelle che non rispondono non si '
                    'possono scegliere.',
              ),
              style: theme.textTheme.bodySmall,
            ),
            if (countries == null && _error == null)
              const LinearProgressIndicator(),
            if (countries != null)
              DropdownButtonFormField<_Json>(
                key: const Key('guide-country'),
                isExpanded: true,
                initialValue: _country,
                decoration: InputDecoration(labelText: tr('Country', 'Paese')),
                items: [
                  for (final c in countries)
                    DropdownMenuItem(value: c, child: Text('${c['name']}')),
                ],
                onChanged: _show,
              ),
            for (final c in _all(_country?['choices'])) _row(c),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        FilledButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.of(context).pop(_picked.toList()),
          child: Text(
            _picked.length < 2
                ? tr('Add', 'Aggiungi')
                : tr('Add ${_picked.length}', 'Aggiungi ${_picked.length}'),
          ),
        ),
      ],
    );
  }
}
