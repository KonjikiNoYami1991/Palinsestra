// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../playback.dart';
import '../server_recorder.dart';
import 'guide_page.dart' show formatDay, formatSpan;
import 'record_section.dart';
import 'recordings_page.dart' show formatSize;

/// Registrazioni e regole dei server Palinsestra collegati, nella pagina
/// delle registrazioni. Senza server non mostra nulla.
class ServerRecordings extends StatefulWidget {
  const ServerRecordings({
    super.key,
    required this.library,
    required this.playback,
    this.allowed,
  });

  final LibraryController library;
  final PlaybackController playback;

  /// Controllo parentale: `false` = non si guarda.
  final Future<bool> Function(ChannelNode channel)? allowed;

  @override
  State<ServerRecordings> createState() => _ServerRecordingsState();
}

class _ServerRecordingsState extends State<ServerRecordings> {
  List<ConnectedServer> _servers = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  Future<void> _find() async {
    final servers = await ServerRecorder(widget.library.backend).servers();
    if (mounted) setState(() => _servers = servers);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final s in _servers)
        _ServerPanel(
          key: ValueKey(s.target.base),
          server: s,
          library: widget.library,
          playback: widget.playback,
          allowed: widget.allowed,
        ),
    ],
  );
}

class _ServerPanel extends StatefulWidget {
  const _ServerPanel({
    super.key,
    required this.server,
    required this.library,
    required this.playback,
    required this.allowed,
  });

  final ConnectedServer server;
  final LibraryController library;
  final PlaybackController playback;
  final Future<bool> Function(ChannelNode channel)? allowed;

  @override
  State<_ServerPanel> createState() => _ServerPanelState();
}

class _ServerPanelState extends State<_ServerPanel> {
  ServerAdmin? _admin;
  List<ServerRecording> _all = const [];
  List<ServerRule> _rules = const [];
  bool _busy = true;
  String? _error;
  Timer? _tick;

  ServerRecorder get _recorder => ServerRecorder(widget.library.backend);

  @override
  void initState() {
    super.initState();
    unawaited(
      _run(() async {
        _admin = await _recorder.accessTo(widget.server.target);
        await _read();
      }),
    );
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_busy && _all.any((r) => r.recording)) unawaited(_run(_read));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final admin = _admin;
    if (admin == null) return;
    _all = await admin.recordings();
    _rules = await admin.rules();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (mounted) setState(() => _busy = true);
    String? error;
    try {
      await action();
    } on ServerLinkException catch (e) {
      if (e.unauthorized) _admin = null;
      error = e.message;
    } on Object {
      error = 'Operazione non riuscita';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _connect() async {
    final admin = await askServerAccess(
      context,
      _recorder,
      widget.server.target,
    );
    if (admin == null || !mounted) return;
    _admin = admin;
    await _run(_read);
  }

  Future<void> _watch(ServerRecording r) async {
    // Bloccato in diretta, bloccato anche registrato.
    for (final c in widget.library.library?.allChannels ?? <ChannelNode>[]) {
      if (ServerRecorder.channelOf(c)?.channelId != r.channelId) continue;
      if (!(await widget.allowed?.call(c) ?? true)) return;
      break;
    }
    if (!mounted) return;
    unawaited(widget.playback.play(ServerRecorder.asChannel(r)));
    await Navigator.of(context).maybePop();
  }

  Future<void> _delete(ServerRecording r) async {
    if (!r.scheduled) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Eliminare "${r.title}"?'),
          content: const Text(
            'Si elimina anche il file sul server, per sempre e per tutti.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              key: const Key('server-recording-delete-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Elimina'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    await _run(() async => _all = await _admin!.delete(r.id));
  }

  Widget _tile(ServerRecording r) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, label, color) = switch (r.state) {
      'scheduled' => (Icons.schedule, 'In programma', null),
      'recording' => (Icons.fiber_manual_record, 'In corso', scheme.error),
      'done' => (Icons.video_file_outlined, 'Registrata', null),
      _ => (Icons.error_outline, 'Non riuscita', scheme.error),
    };
    return ListTile(
      key: Key('server-recording-${r.id}'),
      leading: Icon(icon, semanticLabel: label, color: color),
      title: Text(r.title.isEmpty ? '(senza titolo)' : r.title),
      subtitle: Text(
        [
          '${r.channel} · ${formatDay(r.start)}, '
              '${formatSpan(r.start, r.stop)}',
          if (r.bytes > 0) formatSize(r.bytes),
          if (r.paused) 'in pausa',
          ?r.error,
        ].join(' · '),
      ),
      onTap: r.url == null ? null : () => _watch(r),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (r.url != null)
            IconButton(
              tooltip: 'Guarda ${r.title}',
              onPressed: () => _watch(r),
              icon: const Icon(Icons.play_arrow),
            ),
          if (r.recording) ...[
            IconButton(
              tooltip: r.paused ? 'Riprendi ${r.title}' : 'Pausa ${r.title}',
              onPressed: _busy
                  ? null
                  : () => _run(
                      () async => _all = await _admin!.pause(r.id, !r.paused),
                    ),
              icon: Icon(r.paused ? Icons.play_circle_outline : Icons.pause),
            ),
            IconButton(
              tooltip: 'Ferma ${r.title}',
              onPressed: _busy
                  ? null
                  : () => _run(() async => _all = await _admin!.cancel(r.id)),
              icon: const Icon(Icons.stop),
            ),
          ] else
            IconButton(
              tooltip: r.scheduled
                  ? 'Annulla ${r.title}'
                  : 'Elimina ${r.title}',
              onPressed: _busy ? null : () => _delete(r),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    );
  }

  Widget _ruleTile(ServerRule rule) => ListTile(
    key: Key('server-rule-${rule.id}'),
    leading: const Icon(Icons.repeat),
    title: Text(rule.text),
    subtitle: Text(
      '${rule.channel ?? 'Tutti i canali'} · in programma ${rule.planned}',
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: 'Regola ${rule.text}',
          child: Switch(
            value: rule.enabled,
            onChanged: _busy
                ? null
                : (on) => _run(() async {
                    _rules = await _admin!.enableRule(rule, on);
                    _all = await _admin!.recordings();
                  }),
          ),
        ),
        IconButton(
          tooltip: 'Elimina la regola ${rule.text}',
          onPressed: _busy
              ? null
              : () => _run(() async {
                  _rules = await _admin!.deleteRule(rule.id);
                  _all = await _admin!.recordings();
                }),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const order = ['recording', 'scheduled', 'done', 'failed'];
    final sorted = [..._all]
      ..sort((a, b) {
        final s = order.indexOf(a.state) - order.indexOf(b.state);
        if (s != 0) return s;
        return a.scheduled
            ? a.start.compareTo(b.start)
            : b.start.compareTo(a.start);
      });
    Widget line(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Text(text, style: TextStyle(color: color)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              'Su ${widget.server.name}',
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        if (_error case final e?)
          Semantics(
            liveRegion: true,
            child: line(e, color: theme.colorScheme.error),
          ),
        if (_admin == null && !_busy)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const Key('server-recordings-connect'),
                onPressed: _connect,
                child: const Text('Permetti di registrare sul server…'),
              ),
            ),
          )
        else if (sorted.isEmpty && _rules.isEmpty && _error == null)
          line(
            _busy
                ? 'Un momento…'
                : 'Ancora niente. Il server registra dalla guida, anche con '
                      'questa app chiusa.',
          ),
        ...sorted.map(_tile),
        ..._rules.map(_ruleTile),
      ],
    );
  }
}
