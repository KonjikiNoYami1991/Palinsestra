// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';

import '../folders.dart';
import '../local_recorder.dart';
import '../playback.dart';
import 'context_menu.dart';
import 'guide_page.dart' show formatDay, formatSpan, formatTime;
import 'recording_health_view.dart';
import 'rule_dialog.dart';
import 'server_recordings.dart';

Future<void> showRecordings(
  BuildContext context, {
  required LocalRecorder recorder,
  required PlaybackController playback,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => RecordingsPage(recorder: recorder, playback: playback),
  ),
);

/// `1.2 GB`, `340 MB`.
String formatSize(int bytes) => bytes >= 1000 * 1000 * 1000
    ? '${(bytes / 1e9).toStringAsFixed(1).replaceAll('.', ',')} GB'
    : '${(bytes / 1e6).round()} MB';

/// Recordings made on this computer and automatic rules.
class RecordingsPage extends StatefulWidget {
  const RecordingsPage({
    super.key,
    required this.recorder,
    required this.playback,
  });

  final LocalRecorder recorder;
  final PlaybackController playback;

  @override
  State<RecordingsPage> createState() => _RecordingsPageState();
}

class _RecordingsPageState extends State<RecordingsPage> {
  Timer? _tick;
  int? _free;

  LocalRecorder get _recorder => widget.recorder;

  @override
  void initState() {
    super.initState();
    unawaited(_readFree());
    // Sizes and space change while recording.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_recorder.active) unawaited(_readFree());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _readFree() async {
    final free = await _recorder.freeBytes();
    if (mounted) setState(() => _free = free);
  }

  /// Bytes that can still be written without touching the reserve.
  int? get _spare => switch (_free) {
    final f? => f - _recorder.settings.minFreeGb * 1000000000,
    _ => null,
  };

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _watch(Recording r) async {
    // Blocked live, blocked when recorded too.
    if (_recorder.nodeOf(r) case final node?
        when !(await _recorder.allowed?.call(node) ?? true)) {
      return;
    }
    if (!mounted) return;
    unawaited(widget.playback.play(_recorder.asChannel(r)));
    await Navigator.of(context).maybePop();
  }

  Future<void> _remove(Recording r) async {
    if (r.state != RecordingState.scheduled) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Eliminare "${r.title}"?'),
          content: const Text('Si elimina anche il file, per sempre.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              key: const Key('recording-delete-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Elimina'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    // If it is the very one on screen, the file must be let go first.
    final path = _recorder.fileOf(r)?.path;
    if (path != null && widget.playback.variant?.entry.streamUrl == path) {
      await widget.playback.stop();
    }
    try {
      await _recorder.remove(r);
    } on FileSystemException {
      if (mounted) _say('Il file è in uso da un altro programma: riprova');
    }
  }

  Future<void> _openFolder() async {
    final dir = _recorder.directory;
    try {
      Directory(dir).createSync(recursive: true);
      await Process.start(
        Platform.isWindows
            ? 'explorer.exe'
            : Platform.isMacOS
            ? 'open'
            : 'xdg-open',
        [dir],
        mode: ProcessStartMode.detached,
      );
    } on Object {
      if (mounted) _say('Le registrazioni sono in $dir');
    }
  }

  Widget _tile(Recording r) {
    final scheme = Theme.of(context).colorScheme;
    final file = _recorder.fileOf(r);
    final size = _recorder.sizeOf(r);
    final exists = file != null && file.existsSync();
    final running = r.state == RecordingState.recording;
    return ContextArea(
      longPress: true,
      items: () => [
        if (exists && size > 0) contextItem('Guarda', () => _watch(r)),
        if (running) ...[
          contextItem(
            r.paused ? 'Riprendi' : 'Pausa',
            () => _recorder.setPaused(r, !r.paused),
          ),
          contextItem('Ferma', () => _recorder.stop(r)),
        ],
        contextItem('Apri la cartella', _openFolder),
        if (!running)
          contextItem(
            r.state == RecordingState.scheduled ? 'Annulla' : 'Elimina…',
            () => _remove(r),
          ),
      ],
      child: ListTile(
        key: Key('recording-${r.id}'),
        leading: switch (r.state) {
          RecordingState.scheduled => const Icon(
            Icons.schedule,
            semanticLabel: 'In programma',
          ),
          RecordingState.recording => Icon(
            Icons.fiber_manual_record,
            color: scheme.error,
            semanticLabel: 'In corso',
          ),
          RecordingState.done => const Icon(
            Icons.video_file_outlined,
            semanticLabel: 'Registrata',
          ),
          RecordingState.failed => Icon(
            Icons.error_outline,
            color: scheme.error,
            semanticLabel: 'Non riuscita',
          ),
        },
        title: Text(r.title.isEmpty ? '(senza titolo)' : r.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: [
                      '${r.channel} · ${formatDay(r.start)}, '
                          '${formatSpan(r.start, r.stop)}',
                      if (running) 'fino alle ${formatTime(r.to)}',
                      if (size > 0) formatSize(size),
                      if (r.rule != null) 'da una regola',
                      if (r.state == RecordingState.done && !exists)
                        'il file non c\'è più',
                    ].join(' · '),
                  ),
                  if (r.error case final e?)
                    TextSpan(
                      text: '\n$e',
                      style: TextStyle(color: scheme.error),
                    ),
                ],
              ),
            ),
            if (r.health.bytes > 0)
              RecordingHealthView(recording: r, free: running ? _spare : null),
          ],
        ),
        isThreeLine: r.health.bytes > 0,
        onTap: exists && size > 0 ? () => _watch(r) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (exists && size > 0)
              IconButton(
                tooltip: 'Guarda ${r.title}',
                onPressed: () => _watch(r),
                icon: const Icon(Icons.play_arrow),
              ),
            if (running)
              IconButton(
                tooltip: r.paused ? 'Riprendi ${r.title}' : 'Pausa ${r.title}',
                onPressed: () => _recorder.setPaused(r, !r.paused),
                icon: Icon(r.paused ? Icons.play_circle_outline : Icons.pause),
              ),
            if (running)
              IconButton(
                tooltip: 'Ferma ${r.title}',
                onPressed: () => _recorder.stop(r),
                icon: const Icon(Icons.stop),
              )
            else
              IconButton(
                tooltip: r.state == RecordingState.scheduled
                    ? 'Annulla ${r.title}'
                    : 'Elimina ${r.title}',
                onPressed: () => _remove(r),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
    );
  }

  static const _jsonType = XTypeGroup(label: 'JSON', extensions: ['json']);

  void _tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _exportRules() async {
    final loc = await getSaveLocation(
      suggestedName: 'palinsestra-rules.json',
      acceptedTypeGroups: const [_jsonType],
    );
    if (loc == null) return;
    try {
      await File(loc.path).writeAsString(_recorder.exportRules(), flush: true);
      _tell('Regole salvate in ${loc.path}');
    } on FileSystemException catch (e) {
      _tell('Salvataggio non riuscito: ${e.message}');
    }
  }

  Future<void> _importRules() async {
    final file = await openFile(acceptedTypeGroups: const [_jsonType]);
    if (file == null) return;
    try {
      final n = await _recorder.importRules(await file.readAsString());
      _tell(n == 1 ? 'Una regola importata' : '$n regole importate');
    } on FormatException catch (e) {
      _tell(e.message);
    } on Object {
      _tell('File illeggibile');
    }
  }

  Widget _ruleTile(RecordRule rule) {
    const days = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
    String hm(int? m, String none) => m == null
        ? none
        : '${(m ~/ 60).toString().padLeft(2, '0')}:'
              '${(m % 60).toString().padLeft(2, '0')}';
    return ContextArea(
      longPress: true,
      items: () => [
        contextItem(
          'Modifica…',
          () => showRuleDialog(context, _recorder, rule: rule),
        ),
        contextItem(
          rule.enabled ? 'Spegni' : 'Accendi',
          () => _recorder.saveRule(rule.copyWith(enabled: !rule.enabled)),
        ),
        contextItem('Elimina', () => _recorder.removeRule(rule.id)),
      ],
      child: ListTile(
        key: Key('rule-${rule.id}'),
        leading: const Icon(Icons.repeat),
        title: Text(rule.name),
        subtitle: Text(
          [
            rule.channel ?? 'Tutti i canali',
            if (rule.days.isNotEmpty)
              [for (final d in rule.days.toList()..sort()) days[d - 1]]
                  .join(' '),
            if (rule.fromMinute != null || rule.toMinute != null)
              'tra ${hm(rule.fromMinute, '00:00')} e ${hm(rule.toMinute, '24:00')}',
            if (rule.folder != null) 'cartella ${rule.folder}',
            if (rule.limit > 0)
              'fatte ${_recorder.madeBy(rule.id)} di ${rule.limit}',
            for (final MapEntry(:key, :value)
                in _recorder.blockedBy(rule.id).entries)
              'non registra su $key: $value',
            if (_recorder.skippedBy(rule.id) > 0)
              '${_recorder.skippedBy(rule.id)} saltate: collegamenti occupati',
            if (rule.keep > 0)
              rule.keep == 1
                  ? "tiene l'ultima"
                  : 'tiene le ultime ${rule.keep}',
            if (!rule.enabled) 'spenta',
          ].join(' · '),
        ),
        onTap: () => showRuleDialog(context, _recorder, rule: rule),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: 'Regola ${rule.name}',
              child: Switch(
                value: rule.enabled,
                onChanged: (on) =>
                    _recorder.saveRule(rule.copyWith(enabled: on)),
              ),
            ),
            IconButton(
              tooltip: 'Elimina la regola ${rule.name}',
              onPressed: () => _recorder.removeRule(rule.id),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
    },
    child: Focus(
      autofocus: true,
      skipTraversal: true,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Registrazioni'),
          actions: [
            IconButton(
              key: const Key('new-rule'),
              tooltip: 'Nuova regola automatica',
              onPressed: () => showRuleDialog(context, _recorder),
              icon: const Icon(Icons.add),
            ),
            PopupMenuButton<bool>(
              key: const Key('rules-file-menu'),
              tooltip: 'Regole su file',
              icon: const Icon(Icons.import_export),
              onSelected: (save) => save ? _exportRules() : _importRules(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: true,
                  enabled: _recorder.rules.isNotEmpty,
                  child: const Text('Esporta le regole su un file…'),
                ),
                const PopupMenuItem(
                  value: false,
                  child: Text('Importa le regole da un file…'),
                ),
              ],
            ),
            if (!AppFolders.mobile)
              IconButton(
                tooltip: 'Apri la cartella',
                onPressed: _openFolder,
                icon: const Icon(Icons.folder_open),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: ListenableBuilder(
          listenable: _recorder,
          builder: (context, _) {
            final all = _recorder.all;
            final waiting = [
              ...all.where((r) => r.state == RecordingState.scheduled),
            ]..sort((a, b) => a.start.compareTo(b.start));
            final running = [
              ...all.where((r) => r.state == RecordingState.recording),
            ];
            final done = [
              ...all.where((r) => r.state.index >= RecordingState.done.index),
            ];
            Widget heading(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            );
            return ListView(
              children: [
                ServerRecordings(
                  library: _recorder.library,
                  playback: widget.playback,
                  allowed: _recorder.allowed,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    [
                      'Si salvano in ${_recorder.directory}',
                      if (_free case final f?) 'liberi ${formatSize(f)}',
                    ].join(' · '),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    AppFolders.mobile
                        ? 'Per registrare, Palinsestra deve restare aperta e '
                              'in primo piano.'
                        : 'Per registrare, il computer deve restare acceso '
                              'con Palinsestra aperta.',
                  ),
                ),
                if (all.isEmpty && _recorder.rules.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Ancora niente. Si registra dalla guida, dal menù di un '
                      'canale o, mentre guardi, con il pulsante "Registra".',
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (running.isNotEmpty) ...[
                  heading('In corso'),
                  ...running.map(_tile),
                ],
                if (waiting.isNotEmpty) ...[
                  heading('In programma'),
                  ...waiting.map(_tile),
                ],
                if (_recorder.rules.isNotEmpty) ...[
                  heading('Regole automatiche'),
                  ..._recorder.rules.map(_ruleTile),
                ],
                if (done.isNotEmpty) ...[
                  heading('Registrate'),
                  ...done.map(_tile),
                ],
                const SizedBox(height: 24),
              ],
            );
          },
        ),
      ),
    ),
  );
}
