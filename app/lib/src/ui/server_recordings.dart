// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import '../playback.dart';
import '../server_recorder.dart';
import 'alert_tile.dart';
import 'guide_page.dart' show formatDay, formatSpan;
import 'record_section.dart';
import 'recordings_page.dart' show formatSize;
import 'rule_dialog.dart';
import 'several_dialog.dart';

/// Recordings and rules of the linked Palinsestra servers, in the recordings
/// page. Without servers it shows nothing.
class ServerRecordings extends StatefulWidget {
  const ServerRecordings({
    super.key,
    required this.library,
    required this.playback,
    this.allowed,
  });

  final LibraryController library;
  final PlaybackController playback;

  /// Parental control: `false` = no watching.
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
  List<ServerAlert> _alerts = const [];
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
    unawaited(_readAlerts(admin));
  }

  /// On their own: they do not hold up the rest.
  Future<void> _readAlerts(ServerAdmin admin) async {
    try {
      final alerts = await admin.alerts();
      if (mounted) setState(() => _alerts = alerts);
    } on ServerLinkException {
      // The rest of the page says what is wrong.
    }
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
      error = tr('Operation failed', 'Operazione non riuscita');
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
    // Blocked live, blocked when recorded too.
    final from = widget.library.library?.allChannels
        .where((c) => ServerRecorder.channelOf(c)?.channelId == r.channelId)
        .firstOrNull;
    final film = ServerRecorder.asChannel(r, from: from);
    if (!(await widget.allowed?.call(from ?? film) ?? true) || !mounted) return;
    // First the page, then the player: it may have something to ask.
    await Navigator.of(context).maybePop();
    unawaited(widget.playback.play(film));
  }

  Future<void> _delete(ServerRecording r) async {
    if (!r.scheduled) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Delete “${r.title}”?', 'Eliminare "${r.title}"?')),
          content: Text(
            tr(
              'The file on the server is deleted too, forever and for everyone.',
              'Si elimina anche il file sul server, per sempre e per tutti.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', 'Annulla')),
            ),
            FilledButton(
              key: const Key('server-recording-delete-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Delete', 'Elimina')),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    await _run(() async => _all = await _admin!.delete(r.id));
  }

  Future<void> _several() async {
    final byId = {for (final r in _all) r.id: r};
    bool ended(String id) => !byId[id]!.recording && !byId[id]!.scheduled;
    final chosen = await chooseSeveral(
      context,
      title: tr(
        'Recordings on ${widget.server.name}',
        'Registrazioni su ${widget.server.name}',
      ),
      items: [
        for (final r in byId.values)
          (
            id: r.id,
            name: r.title.isEmpty
                ? tr('(untitled)', '(senza titolo)')
                : r.title,
            note: [
              switch (r.state) {
                'recording' => tr('In progress', 'In corso'),
                'scheduled' => tr('Scheduled', 'In programma'),
                'done' => r.channel,
                _ => tr('Failed', 'Non riuscita'),
              },
              formatDay(r.start),
              if (r.bytes > 0) formatSize(r.bytes),
            ].join(' · '),
            easy: ended(r.id),
          ),
      ],
      actions: recordingActions(
        server: true,
        ended: ended,
        running: (id) => byId[id]!.recording,
        waiting: (id) => byId[id]!.scheduled,
        size: (ids) => formatSize(ids.fold(0, (n, id) => n + byId[id]!.bytes)),
      ),
    );
    if (chosen == null) return;
    await _run(() async {
      final result = await forEach(chosen.ids, (id) async {
        _all = await (chosen.action == 0
            ? _admin!.delete(id)
            : _admin!.cancel(id));
      });
      if (result.why case final why?) throw why;
    });
  }

  Widget _tile(ServerRecording r) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, label, color) = switch (r.state) {
      'scheduled' => (Icons.schedule, tr('Scheduled', 'In programma'), null),
      'recording' => (
        Icons.fiber_manual_record,
        tr('In progress', 'In corso'),
        scheme.error,
      ),
      'done' => (Icons.video_file_outlined, tr('Recorded', 'Registrata'), null),
      _ => (Icons.error_outline, tr('Failed', 'Non riuscita'), scheme.error),
    };
    return ListTile(
      key: Key('server-recording-${r.id}'),
      leading: Icon(icon, semanticLabel: label, color: color),
      title: Text(
        r.title.isEmpty ? tr('(untitled)', '(senza titolo)') : r.title,
      ),
      subtitle: Text(
        [
          '${r.channel} · ${formatDay(r.start)}, '
              '${formatSpan(r.start, r.stop)}',
          if (r.bytes > 0) formatSize(r.bytes),
          if (r.paused) tr('paused', 'in pausa'),
          ?r.error,
        ].join(' · '),
      ),
      onTap: r.url == null ? null : () => _watch(r),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (r.url != null)
            IconButton(
              tooltip: tr('Watch ${r.title}', 'Guarda ${r.title}'),
              onPressed: () => _watch(r),
              icon: const Icon(Icons.play_arrow),
            ),
          if (r.recording) ...[
            IconButton(
              tooltip: r.paused
                  ? tr('Resume ${r.title}', 'Riprendi ${r.title}')
                  : tr('Pause ${r.title}', 'Pausa ${r.title}'),
              onPressed: _busy
                  ? null
                  : () => _run(
                      () async => _all = await _admin!.pause(r.id, !r.paused),
                    ),
              icon: Icon(r.paused ? Icons.play_circle_outline : Icons.pause),
            ),
            IconButton(
              tooltip: tr('Stop ${r.title}', 'Ferma ${r.title}'),
              onPressed: _busy
                  ? null
                  : () => _run(() async => _all = await _admin!.cancel(r.id)),
              icon: const Icon(Icons.stop),
            ),
          ] else
            IconButton(
              tooltip: r.scheduled
                  ? tr('Cancel ${r.title}', 'Annulla ${r.title}')
                  : tr('Delete ${r.title}', 'Elimina ${r.title}'),
              onPressed: _busy ? null : () => _delete(r),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    );
  }

  Future<void> _editRule([ServerRule? rule]) => showServerRuleDialog(
    context,
    _admin!,
    rule: rule,
    onSaved: (rules) {
      if (!mounted) return;
      _rules = rules;
      unawaited(_run(() async => _all = await _admin!.recordings()));
    },
  );

  Widget _ruleTile(ServerRule rule) => ListTile(
    key: Key('server-rule-${rule.id}'),
    leading: const Icon(Icons.repeat),
    title: Text(rule.text),
    onTap: _busy ? null : () => _editRule(rule),
    subtitle: Text(
      tr(
        '${rule.channel ?? 'All channels'} · ${rule.planned} scheduled',
        '${rule.channel ?? 'Tutti i canali'} · in programma ${rule.planned}',
      ),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: tr('Rule ${rule.text}', 'Regola ${rule.text}'),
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
          tooltip: tr('Edit ${rule.text}', 'Modifica ${rule.text}'),
          onPressed: _busy ? null : () => _editRule(rule),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: tr(
            'Delete the rule ${rule.text}',
            'Elimina la regola ${rule.text}',
          ),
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
              tr('On ${widget.server.name}', 'Su ${widget.server.name}'),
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
                child: Text(
                  tr(
                    'Allow recording on the server…',
                    'Permetti di registrare sul server…',
                  ),
                ),
              ),
            ),
          )
        else if (sorted.isEmpty && _rules.isEmpty && _error == null)
          line(
            _busy
                ? tr('One moment…', 'Un momento…')
                : tr(
                    'Nothing yet. The server records from the guide, even with this '
                        'app closed.',
                    'Ancora niente. Il server registra dalla guida, anche con '
                        'questa app chiusa.',
                  ),
          ),
        if (_admin != null)
          for (final a in _alerts)
            AlertTile(
              key: Key('server-alert-${a.id}'),
              title: a.title,
              text: a.text,
              at: a.at,
              urgent: a.urgent,
              onSeen: !a.dismissible || _busy
                  ? null
                  : () => _run(() async => _alerts = await _admin!.seen(a.id)),
            ),
        if (_admin != null && sorted.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('server-recordings-several'),
                onPressed: _busy ? null : _several,
                icon: const Icon(Icons.checklist),
                label: Text(tr('Select several…', 'Scegli più voci…')),
              ),
            ),
          ),
        ...sorted.map(_tile),
        ..._rules.map(_ruleTile),
        if (_admin != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('server-rule-new'),
                onPressed: _busy ? null : _editRule,
                icon: const Icon(Icons.add),
                label: Text(
                  tr('New automatic rule…', 'Nuova regola automatica…'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
