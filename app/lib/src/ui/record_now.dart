// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

import '../local_recorder.dart';
import '../server_recorder.dart';
import 'guide_page.dart' show formatTime;
import 'rule_dialog.dart';

/// As for watching: a blocked channel asks for the PIN.
Future<bool> allowedToRecord(LocalRecorder recorder, ChannelNode channel) =>
    recorder.allowed?.call(channel) ?? Future.value(true);

/// Records [channel] right away, asking until when; if it is already recording
/// it, stops.
Future<void> toggleRecording(
  BuildContext context,
  LocalRecorder recorder,
  ChannelNode channel,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The button may be rebuilt or hidden (the player's bar) while the server
  // answers: the questions belong to the page.
  context = Navigator.of(context).context;
  void say(String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  if (recorder.recordingOf(channel) case final running?) {
    await recorder.stop(running);
    say(
      tr(
        'Recording stopped: “${running.title}”',
        'Registrazione fermata: "${running.title}"',
      ),
    );
    return;
  }
  // A server channel is recorded by the server, which never switches off; here
  // only if there is no permission or it does not answer.
  final target = ServerRecorder.channelOf(channel);
  ServerAdmin? server;
  if (target != null) {
    try {
      server = await ServerRecorder(recorder.library.backend).accessTo(target);
      final running = (await server?.recordings())
          ?.where((r) => r.recording && r.channelId == target.channelId)
          .firstOrNull;
      if (running != null) {
        // The button cannot know it: perhaps another device started it.
        if (!context.mounted || !await _stopOnServer(context, running)) return;
        try {
          await server!.cancel(running.id);
        } on ServerLinkException catch (e) {
          // It goes on recording: nothing to ask about this device.
          say(e.message);
          return;
        }
        say(
          tr(
            'Recording stopped on the server: “${running.title}”',
            'Registrazione fermata sul server: "${running.title}"',
          ),
        );
        return;
      }
    } on ServerLinkException {
      server = null;
    }
    if (!context.mounted) return;
  }
  if (server == null && !recorder.canRecord(channel)) {
    say('"${channel.name}": ${recorder.recordingProblem(channel)}');
    return;
  }
  if (!await allowedToRecord(recorder, channel)) return;
  if (!context.mounted) return;
  final now = recorder.library.nowNext(channel.primary)?.now;
  final stop = await showDialog<DateTime>(
    context: context,
    builder: (_) => _UntilDialog(
      channel: channel,
      now: now,
      onServer: target == null ? null : server != null,
    ),
  );
  if (stop == null) return;
  if (server != null) {
    try {
      await server.record(
        channelId: target!.channelId,
        stop: stop,
        title: now != null && now.stop == stop ? now.title : null,
      );
      say(
        tr(
          'The server records “${channel.name}” until ${formatTime(stop)}',
          'Il server registra "${channel.name}" fino alle ${formatTime(stop)}',
        ),
      );
    } on ServerLinkException catch (e) {
      say(e.message);
    }
    return;
  }
  try {
    if (await recorder.spaceProblem() case final problem?) {
      say(problem);
      return;
    }
    // With the guide's title only if that programme is being recorded.
    final r = await recorder.record(
      channel,
      stop: stop,
      title: now != null && now.stop == stop ? AutoRecorder.titleOf(now) : null,
    );
    say(
      tr(
        'Recording “${r.title}” until ${formatTime(r.to)}',
        'Registro "${r.title}" fino alle ${formatTime(r.to)}',
      ),
    );
  } on Object {
    say(
      tr(
        'Cannot write to ${recorder.directory}',
        'Non riesco a scrivere in ${recorder.directory}',
      ),
    );
  }
}

/// The server is already recording this channel: stop it?
Future<bool> _stopOnServer(
  BuildContext context,
  ServerRecording running,
) async {
  final until = formatTime(running.stop.toLocal());
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        tr('The server is already recording', 'Il server sta già registrando'),
      ),
      content: Text(
        tr(
          '“${running.title}”, until $until.',
          '"${running.title}", fino alle $until.',
        ),
      ),
      actions: [
        TextButton(
          key: const Key('record-stop-server'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Stop the recording', 'Ferma la registrazione')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Let it record', 'Lascia registrare')),
        ),
      ],
    ),
  );
  return answer ?? false;
}

class _UntilDialog extends StatelessWidget {
  const _UntilDialog({
    required this.channel,
    required this.now,
    required this.onServer,
  });

  final ChannelNode channel;
  final EpgProgramme? now;

  /// For a channel of a server: recorded by it, or by this device because the
  /// server does not allow it or does not answer. `null` = not of a server.
  final bool? onServer;

  static List<(int, String)> get _lengths => [
    (30, tr('30 minutes', '30 minuti')),
    (60, tr('One hour', "Un'ora")),
    (120, tr('2 hours', '2 ore')),
    (180, tr('3 hours', '3 ore')),
    (360, tr('6 hours', '6 ore')),
  ];

  @override
  Widget build(BuildContext context) {
    final at = DateTime.now();
    final end = now?.stop;
    return SimpleDialog(
      title: Text(tr('Record ${channel.name}', 'Registra ${channel.name}')),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(switch (onServer) {
            true => tr(
              'The server records it: you can also close the app.',
              "Lo registra il server: puoi anche chiudere l'app.",
            ),
            false => tr(
              'This device records it, not the server, which does '
                  'not allow you to or does not answer: keep the '
                  'app open.',
              'Lo registra questo dispositivo, non il server, che non '
                  "te lo permette o non risponde: tieni aperta l'app.",
            ),
            null => tr(
              'This device records it, and only while the app is open.',
              "Lo registra questo dispositivo, e solo finché l'app è aperta.",
            ),
          }),
        ),
        if (end != null && end.isAfter(at))
          SimpleDialogOption(
            key: const Key('record-programme'),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () => Navigator.pop(context, end),
            child: Text(
              tr(
                'Until the end of “${now!.title}” (${formatTime(end)})',
                'Fino alla fine di "${now!.title}" (${formatTime(end)})',
              ),
            ),
          ),
        for (final (minutes, label) in _lengths)
          SimpleDialogOption(
            key: Key('record-$minutes'),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () =>
                Navigator.pop(context, at.add(Duration(minutes: minutes))),
            child: Text(label),
          ),
        SimpleDialogOption(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'Annulla')),
        ),
      ],
    );
  }
}

/// Recording of a programme on this computer, in its guide card.
class LocalRecordSection extends StatefulWidget {
  const LocalRecordSection({
    super.key,
    required this.recorder,
    required this.channel,
    required this.programme,
    this.clock = DateTime.now,
  });

  final LocalRecorder recorder;
  final ChannelNode channel;
  final EpgProgramme programme;
  final DateTime Function() clock;

  @override
  State<LocalRecordSection> createState() => _LocalRecordSectionState();
}

class _LocalRecordSectionState extends State<LocalRecordSection> {
  String? _problem;
  bool _busy = false;

  LocalRecorder get _recorder => widget.recorder;

  Future<void> _toggle(Recording? current) async {
    if (current == null && !await allowedToRecord(_recorder, widget.channel)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      if (current == null) {
        final problem = await _recorder.spaceProblem();
        if (problem == null) {
          await _recorder.recordProgramme(
            widget.channel,
            widget.programme,
            now: widget.clock(),
          );
        }
        _problem = problem;
      } else if (current.state == RecordingState.recording) {
        await _recorder.stop(current);
      } else {
        await _recorder.remove(current);
      }
    } on Object {
      _problem = tr(
        'Cannot write to ${_recorder.directory}',
        'Non riesco a scrivere in ${_recorder.directory}',
      );
    }
    if (mounted) setState(() => _busy = false);
  }

  static String _margins(Recording r) {
    final parts = [
      if (r.before.inMinutes > 0)
        tr(
          '${r.before.inMinutes} min before',
          '${r.before.inMinutes} min prima',
        ),
      if (r.after.inMinutes > 0)
        tr('${r.after.inMinutes} min after', '${r.after.inMinutes} min dopo'),
    ];
    return parts.isEmpty
        ? ''
        : tr(', plus ${parts.join(' and ')}', ', più ${parts.join(' e ')}');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _recorder,
    builder: (context, _) {
      final theme = Theme.of(context);
      final r = _recorder.find(widget.channel, widget.programme);
      final running = r?.state == RecordingState.recording;
      final conflict = _recorder.conflict(
        widget.channel,
        widget.programme.start,
        programmeEnd(widget.programme),
      );
      final status =
          _problem ??
          r?.notice ??
          (r == null
              ? null
              : running
              ? tr(
                  'Recording now${_margins(r)}',
                  'Sto registrando${_margins(r)}',
                )
              : tr(
                  'Scheduled${_margins(r)}. Palinsestra must stay open',
                  'In programma${_margins(r)}. Palinsestra deve restare aperta',
                ));
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const Key('guide-record-local'),
              onPressed: _busy ? null : () => _toggle(r),
              icon: Icon(
                r == null ? Icons.fiber_manual_record : Icons.stop,
                color: _busy ? null : theme.colorScheme.error,
              ),
              label: Text(
                r == null
                    ? tr('Record', 'Registra')
                    : running
                    ? tr('Stop the recording', 'Ferma la registrazione')
                    : tr('Cancel the recording', 'Annulla la registrazione'),
              ),
            ),
            OutlinedButton.icon(
              key: const Key('guide-record-always'),
              onPressed: () => showRuleDialog(
                context,
                _recorder,
                title: widget.programme.title,
                channel: widget.channel,
              ),
              icon: const Icon(Icons.repeat),
              label: Text(tr('Always record…', 'Registra sempre…')),
            ),
            if (status != null || conflict != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  [?status, ?conflict].join('. '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _problem != null || r?.notice != null
                        ? theme.colorScheme.error
                        : null,
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
