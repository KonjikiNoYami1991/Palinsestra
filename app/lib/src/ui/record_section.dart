// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../server_recorder.dart';

/// Registrazione di un programma sul server, nella sua scheda della guida:
/// un pulsante e, accanto, che cosa sta succedendo.
class RecordSection extends StatefulWidget {
  const RecordSection({
    super.key,
    required this.recorder,
    required this.target,
    required this.programme,
    required this.allowed,
    this.clock = DateTime.now,
  });

  final ServerRecorder recorder;
  final ServerChannel target;
  final EpgProgramme programme;

  /// Controllo parentale: `false` = non si registra.
  final Future<bool> Function() allowed;
  final DateTime Function() clock;

  @override
  State<RecordSection> createState() => _RecordSectionState();
}

class _RecordSectionState extends State<RecordSection> {
  ServerAdmin? _admin;
  ServerRecording? _current;
  bool _busy = true;
  String? _message;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      _run(() async {
        final admin = _admin = await widget.recorder.accessTo(widget.target);
        if (admin != null) _show(await admin.recordings());
      }),
    );
  }

  void _show(List<ServerRecording> all) =>
      _current = ServerRecorder.find(all, widget.target, widget.programme);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _failed = false;
      _message = null;
    });
    try {
      await action();
    } on ServerLinkException catch (e) {
      if (e.unauthorized) _admin = null; // La prossima volta si richiede.
      _failed = true;
      _message = e.message;
    } on Object {
      _failed = true;
      _message = 'Operazione non riuscita';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _record() async {
    if (!await widget.allowed() || !mounted) return;
    final admin = _admin ??= await askServerAccess(
      context,
      widget.recorder,
      widget.target,
    );
    if (admin == null || !mounted) return;
    await _run(() async {
      // Magari è già in programma: da un altro schermo o prima del token.
      _show(await admin.recordings());
      if (_current != null) return;
      _show(
        await ServerRecorder.record(
          admin,
          widget.target,
          widget.programme,
          now: widget.clock(),
        ),
      );
      if (_current == null) _message = 'Registrazione aggiunta sul server';
    });
  }

  Future<void> _always() async {
    if (!await widget.allowed() || !mounted) return;
    final admin = _admin ??= await askServerAccess(
      context,
      widget.recorder,
      widget.target,
    );
    if (admin == null || !mounted) return;
    await _run(() async {
      await admin.always(widget.programme.title, widget.target.channelId);
      _show(await admin.recordings());
      _message =
          'Il server registrerà ogni nuova puntata: la regola è nella '
          'pagina Registrazioni';
    });
  }

  Future<void> _cancel(ServerRecording r) => _run(() async {
    final all = await _admin!.cancel(r.id);
    _show(all);
    final kept = all.any((x) => x.id == r.id);
    _message = kept
        ? 'Fermata: la parte registrata resta sul server'
        : 'Registrazione annullata';
  });

  /// Minuti in più decisi nelle impostazioni del server.
  static String _margins(ServerRecording r) {
    final before = (r.before.inSeconds / 60).round();
    final after = (r.after.inSeconds / 60).round();
    final parts = [
      if (before > 0) '$before min prima',
      if (after > 0) '$after min dopo',
    ];
    return parts.isEmpty ? '' : ', più ${parts.join(' e ')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _current;
    final status =
        _message ??
        (r == null
            ? null
            : r.error ??
                  (r.recording
                      ? 'Il server sta registrando${_margins(r)}'
                      : 'In programma sul server${_margins(r)}'));
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            key: const Key('guide-record'),
            onPressed: _busy
                ? null
                : r == null
                ? _record
                : () => _cancel(r),
            icon: Icon(
              r == null ? Icons.fiber_manual_record : Icons.stop,
              color: _busy ? null : theme.colorScheme.error,
            ),
            label: Text(
              r == null
                  ? 'Registra'
                  : r.recording
                  ? 'Ferma la registrazione'
                  : 'Annulla la registrazione',
            ),
          ),
          if (widget.programme.title.trim().isNotEmpty)
            OutlinedButton.icon(
              key: const Key('guide-record-server-always'),
              onPressed: _busy ? null : _always,
              icon: const Icon(Icons.repeat),
              label: const Text('Registra sempre'),
            ),
          if (status != null)
            Semantics(
              liveRegion: true,
              child: Text(
                status,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _failed ? theme.colorScheme.error : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Chiede il token di amministrazione per poter registrare sul server.
Future<ServerAdmin?> askServerAccess(
  BuildContext context,
  ServerRecorder recorder,
  ServerChannel target,
) => showDialog<ServerAdmin>(
  context: context,
  builder: (_) => _AdminTokenDialog(recorder: recorder, target: target),
);

/// Chiede il token di amministrazione e lo prova; restituisce l'accesso.
class _AdminTokenDialog extends StatefulWidget {
  const _AdminTokenDialog({required this.recorder, required this.target});

  final ServerRecorder recorder;
  final ServerChannel target;

  @override
  State<_AdminTokenDialog> createState() => _AdminTokenDialogState();
}

class _AdminTokenDialogState extends State<_AdminTokenDialog> {
  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String error;
    try {
      final admin = await widget.recorder.authorize(widget.target, _token.text);
      if (mounted) Navigator.of(context).pop(admin);
      return;
    } on ServerLinkException catch (e) {
      error = e.message;
    } on Object {
      error = 'Collegamento non riuscito';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Registrare sul server'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              'Serve il token di amministrazione di '
              '${widget.target.base.authority}, lo stesso della pagina web '
              'del server.',
            ),
            TextField(
              controller: _token,
              autofocus: true,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Token di amministrazione',
              ),
              onSubmitted: (_) => _confirm(),
            ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Text(
              'Si chiede una volta sola: qui resta solo il permesso di '
              'registrare, nel portachiavi del sistema. '
              'Chi usa questa app potrà registrare sul server.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          child: Text(_busy ? 'Controllo…' : 'Continua'),
        ),
      ],
    );
  }
}
