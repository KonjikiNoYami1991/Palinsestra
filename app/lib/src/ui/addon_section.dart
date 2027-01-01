// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

String _date(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}, '
      '${two(l.hour)}:${two(l.minute)}';
}

/// Version and updates of the WorldLiveTV add-on, next to the app's own (same
/// texts as the server's page and the LG TV).
class AddonSection extends StatefulWidget {
  const AddonSection({super.key, required this.addon});

  final WltvAddon addon;

  @override
  State<AddonSection> createState() => _AddonSectionState();
}

class _AddonSectionState extends State<AddonSection> {
  WltvAddonStatus? _status;
  String? _result;
  bool _bad = false;
  bool _busy = true;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    unawaited(_run(widget.addon.addonStatus));
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _run(
    Future<WltvAddonStatus> Function() action, [
    String Function(WltvAddonStatus status)? done,
  ]) async {
    _again?.cancel();
    setState(() {
      _busy = true;
      _result = null;
    });
    String? result;
    var bad = false;
    try {
      final status = await action();
      _status = status;
      result = done?.call(status);
    } on WltvException catch (e) {
      bad = true;
      result = e.message;
      // The failed check is written down: version and time are still shown.
      if (done != null) {
        try {
          _status = await widget.addon.addonStatus();
        } on WltvException {
          // The reason is already in the message.
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bad = bad;
      _result = result;
    });
    // It is downloading by itself (the first time, or the check at start).
    if (!bad && (_status?.updating ?? false)) {
      _again = Timer(
        const Duration(seconds: 2),
        () => _run(widget.addon.addonStatus),
      );
    }
  }

  Future<void> _update() {
    final before = _status?.installed;
    return _run(
      widget.addon.updateAddon,
      (s) => s.installed == before
          ? tr(
              '✓ You already have the latest version.',
              '✓ Hai già l\'ultima versione.',
            )
          : tr('✓ Updated: ${s.installed}.', '✓ Aggiornato: ${s.installed}.'),
    );
  }

  Future<void> _rollback() async {
    final previous = _status?.previous, present = _status?.installed;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('Go back to $previous?', 'Tornare alla versione $previous?'),
        ),
        content: Text(
          tr(
            'Version $present is set aside: the automatic check does not '
                'install it again until a newer one comes out. To have it back '
                'press “Update now”.',
            'La versione $present viene messa da parte: il controllo '
                'automatico non la rimette finché non ne esce una più nuova. '
                'Per riaverla premi «Aggiorna adesso».',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            key: const Key('addon-rollback-yes'),
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Go back', 'Torna indietro')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _run(
      widget.addon.rollbackAddon,
      (s) => tr(
        '✓ You are back to version ${s.installed}.',
        '✓ Sei tornato alla versione ${s.installed}.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final t = Theme.of(context).textTheme;
    final error = Theme.of(context).colorScheme.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (s != null)
          Text(
            s.installed == null
                ? tr('Not downloaded yet', 'Non ancora scaricato')
                : tr(
                    'Installed version: ${s.installed}',
                    'Versione installata: ${s.installed}',
                  ),
            key: const Key('addon-installed'),
            style: t.titleSmall,
          ),
        if (s != null)
          Text(
            switch ((s.checkedAt, s.error)) {
              (null, _) => tr('Not checked yet', 'Non ho ancora controllato'),
              (final at?, null) => tr(
                'Last check: ${_date(at)}, succeeded',
                'Ultimo controllo: ${_date(at)}, riuscito',
              ),
              (final at?, final why?) => tr(
                'Last check: ${_date(at)}, failed ($why). It tries again by '
                    'itself.',
                'Ultimo controllo: ${_date(at)}, non riuscito ($why). Riprova '
                    'da solo.',
              ),
            },
            key: const Key('addon-checked'),
            style: t.bodySmall?.copyWith(color: s.error == null ? null : error),
          ),
        if (s?.skipped case final skipped?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr(
                'You went back from version $skipped: the automatic check '
                    'skips it until a newer one comes out. “Update now” '
                    'installs it again.',
                'Sei tornato indietro dalla versione $skipped: il controllo '
                    'automatico la salta finché non ne esce una più nuova. '
                    '«Aggiorna adesso» la rimette.',
              ),
              key: const Key('addon-skipped'),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          tr(
            'It is the part that opens the WorldLiveTV channels, made by the '
                'WorldLiveTV authors. It updates by itself, on start and every '
                '6 hours.',
            'È la parte che apre i canali WorldLiveTV, fatta dagli autori di '
                'WorldLiveTV. Si aggiorna da solo, all\'avvio e ogni 6 ore.',
          ),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(),
          ),
        if (_result case final result?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                result,
                key: const Key('addon-result'),
                style: TextStyle(color: _bad ? error : null),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('addon-update'),
              onPressed: _busy ? null : _update,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Update now', 'Aggiorna adesso')),
            ),
            if (s?.previous case final previous?)
              OutlinedButton.icon(
                key: const Key('addon-rollback'),
                onPressed: _busy ? null : _rollback,
                icon: const Icon(Icons.undo),
                label: Text(
                  tr(
                    'Go back to the previous version ($previous)',
                    'Torna alla versione precedente ($previous)',
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
