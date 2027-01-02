// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';
import 'dart:math' show max;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../local_recorder.dart';
import '../playback.dart';
import 'alert_tile.dart';
import 'context_menu.dart';
import 'guide_page.dart' show formatDay, formatSpan, formatTime, shortDays;
import 'page_scaffold.dart';
import 'pick_file.dart' show NoPlaceToSave, askReplace, saveTextFile;
import 'recording_health_view.dart';
import 'rule_dialog.dart';
import 'server_recordings.dart';
import 'several_dialog.dart';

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
    ? tr(
        '${(bytes / 1e9).toStringAsFixed(1)} GB',
        '${(bytes / 1e9).toStringAsFixed(1).replaceAll('.', ',')} GB',
      )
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
    _onChange();
    _recorder.addListener(_onChange);
    // Sizes and space change while recording.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_recorder.active) _onChange();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _recorder.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    unawaited(_readFree());
    unawaited(_readSizes());
  }

  /// Size of each recorded file: [_gone] if it is no longer there, `null` if
  /// its folder does not answer. Read in the background: a NAS that is off can
  /// hold whoever asks for minutes, and the window with it.
  final _sizes = <String, int?>{};
  static const _gone = -1;
  int _sizeOf(Recording r) => max(_sizes[r.id] ?? 0, 0);
  bool _reading = false;
  bool _readAgain = false;

  Future<void> _readSizes() async {
    if (_reading) {
      _readAgain = true;
      return;
    }
    _reading = true;
    do {
      _readAgain = false;
      String? silent;
      Future<void>? waiting;
      for (final r in [..._recorder.all]) {
        final file = _recorder.fileOf(r);
        if (file == null) continue;
        final folder = file.parent.path;
        if (folder == silent) {
          _sizes[r.id] = null;
          continue;
        }
        final asked = file.stat();
        final stat = await asked
            .then<FileStat?>((s) => s)
            .timeout(const Duration(seconds: 5), onTimeout: () => null);
        if (!mounted) return;
        if (stat == null) {
          silent = folder;
          waiting = asked;
        }
        _sizes[r.id] = stat?.type == FileSystemEntityType.notFound
            ? _gone
            : stat?.size;
      }
      setState(() {});
      if (waiting != null) {
        // One question at a time: those without an answer take up the threads
        // that read every other file.
        await waiting;
        if (!mounted) return;
        _readAgain = true;
      }
    } while (_readAgain);
    _reading = false;
  }

  List<Alert> _alerts = const [];

  Future<void> _readFree() async {
    final free = await _recorder.freeBytes();
    final alerts = await _recorder.alerts();
    if (!mounted) return;
    setState(() {
      _free = free;
      _alerts = alerts;
    });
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
    final film = _recorder.asChannel(r);
    final channel = _recorder.nodeOf(r) ?? film;
    if (!(await _recorder.allowed?.call(channel) ?? true) || !mounted) return;
    // First the page, then the player: it may have something to ask.
    await Navigator.of(context).maybePop();
    unawaited(widget.playback.play(film));
  }

  Future<void> _remove(Recording r) async {
    if (r.state != RecordingState.scheduled) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Delete “${r.title}”?', 'Eliminare "${r.title}"?')),
          content: Text(
            tr(
              'The file is deleted too, forever.',
              'Si elimina anche il file, per sempre.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', 'Annulla')),
            ),
            FilledButton(
              key: const Key('recording-delete-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Delete', 'Elimina')),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    try {
      await _erase(r);
    } on FileSystemException {
      if (mounted) {
        _say(
          tr(
            'The file is in use by another program: try again',
            'Il file è in uso da un altro programma: riprova',
          ),
        );
      }
    }
  }

  Future<void> _erase(Recording r) async {
    // If it is the very one on screen, the file must be let go first.
    final path = _recorder.fileOf(r)?.path;
    if (path != null && widget.playback.variant?.entry.streamUrl == path) {
      await widget.playback.stop();
    }
    await _recorder.remove(r);
  }

  Future<void> _several() async {
    final byId = {for (final r in _recorder.all) r.id: r};
    bool isIn(String id, List<RecordingState> states) =>
        states.contains(byId[id]!.state);
    const ended = [RecordingState.done, RecordingState.failed];
    final states = {for (final r in byId.values) r.id: r.state};
    final chosen = await chooseSeveral(
      context,
      title: tr('Select recordings', 'Scegli le registrazioni'),
      items: [
        for (final r in byId.values)
          (
            id: r.id,
            name: r.title.isEmpty
                ? tr('(untitled)', '(senza titolo)')
                : r.title,
            note: [
              switch (r.state) {
                RecordingState.recording => tr('In progress', 'In corso'),
                RecordingState.scheduled => tr('Scheduled', 'In programma'),
                RecordingState.failed => tr('Failed', 'Non riuscita'),
                RecordingState.done => r.channel,
              },
              formatDay(r.start),
              if (_sizeOf(r) case final n when n > 0) formatSize(n),
            ].join(' · '),
            easy: ended.contains(r.state),
          ),
      ],
      actions: recordingActions(
        server: false,
        ended: (id) => isIn(id, ended),
        running: (id) => isIn(id, const [RecordingState.recording]),
        waiting: (id) => isIn(id, const [RecordingState.scheduled]),
        size: (ids) =>
            formatSize(ids.fold(0, (n, id) => n + _sizeOf(byId[id]!))),
      ),
    );
    if (chosen == null) return;
    final result = await forEach(chosen.ids, (id) async {
      // It may have begun or ended while you were choosing.
      final r = _recorder.all.where((r) => r.id == id).firstOrNull;
      if (r == null || r.state != states[id]) return;
      await (chosen.action == 1 ? _recorder.stop(r) : _erase(r));
    });
    if (mounted && result.failed > 0) {
      _say(
        tr(
          '${result.failed} not done: the file is in use by another program',
          '${result.failed} non riuscite: il file è in uso da un altro '
              'programma',
        ),
      );
    }
    unawaited(_readFree());
  }

  Future<void> _openFolder() async {
    final dir = _recorder.directory;
    try {
      await Directory(dir).create(recursive: true);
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
      if (mounted) {
        _say(tr('The recordings are in $dir', 'Le registrazioni sono in $dir'));
      }
    }
  }

  Widget _tile(Recording r) {
    final scheme = Theme.of(context).colorScheme;
    final read = _recorder.fileOf(r) != null && _sizes.containsKey(r.id);
    final answer = _sizes[r.id];
    final size = _sizeOf(r);
    final running = r.state == RecordingState.recording;
    final from = r.playlist == null
        ? ''
        : tr(' (from “${r.playlist}”)', ' (da "${r.playlist}")');
    return ContextArea(
      longPress: true,
      items: () => [
        if (size > 0) contextItem(tr('Watch', 'Guarda'), () => _watch(r)),
        if (running) ...[
          contextItem(
            r.paused ? tr('Resume', 'Riprendi') : tr('Pause', 'Pausa'),
            () => _recorder.setPaused(r, !r.paused),
          ),
          contextItem(tr('Stop', 'Ferma'), () => _recorder.stop(r)),
        ],
        contextItem(tr('Open the folder', 'Apri la cartella'), _openFolder),
        if (!running)
          contextItem(
            r.state == RecordingState.scheduled
                ? tr('Cancel', 'Annulla')
                : tr('Delete…', 'Elimina…'),
            () => _remove(r),
          ),
      ],
      child: ListTile(
        key: Key('recording-${r.id}'),
        leading: switch (r.state) {
          RecordingState.scheduled => Icon(
            Icons.schedule,
            semanticLabel: tr('Scheduled', 'In programma'),
          ),
          RecordingState.recording => Icon(
            Icons.fiber_manual_record,
            color: scheme.error,
            semanticLabel: tr('In progress', 'In corso'),
          ),
          RecordingState.done => Icon(
            Icons.video_file_outlined,
            semanticLabel: tr('Recorded', 'Registrata'),
          ),
          RecordingState.failed => Icon(
            Icons.error_outline,
            color: scheme.error,
            semanticLabel: tr('Failed', 'Non riuscita'),
          ),
        },
        title: Text(
          r.title.isEmpty ? tr('(untitled)', '(senza titolo)') : r.title,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: [
                      '${r.channel}$from · ${formatDay(r.start)}, '
                          '${formatSpan(r.start, r.stop)}',
                      if (running)
                        tr(
                          'until ${formatTime(r.to)}',
                          'fino alle ${formatTime(r.to)}',
                        ),
                      if (size > 0) formatSize(size),
                      if (r.rule != null) tr('from a rule', 'da una regola'),
                      if (r.state == RecordingState.done &&
                          (answer == _gone || _recorder.fileOf(r) == null))
                        tr(
                          'the file is no longer there',
                          'il file non c\'è più',
                        ),
                      if (read && answer == null)
                        tr(
                          'its folder does not answer',
                          'la sua cartella non risponde',
                        ),
                    ].join(' · '),
                  ),
                  if (r.notice case final e?)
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
        onTap: size > 0 ? () => _watch(r) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (size > 0)
              IconButton(
                tooltip: tr('Watch ${r.title}', 'Guarda ${r.title}'),
                onPressed: () => _watch(r),
                icon: const Icon(Icons.play_arrow),
              ),
            if (running)
              IconButton(
                tooltip: r.paused
                    ? tr('Resume ${r.title}', 'Riprendi ${r.title}')
                    : tr('Pause ${r.title}', 'Pausa ${r.title}'),
                onPressed: () => _recorder.setPaused(r, !r.paused),
                icon: Icon(r.paused ? Icons.play_circle_outline : Icons.pause),
              ),
            if (running)
              IconButton(
                tooltip: tr('Stop ${r.title}', 'Ferma ${r.title}'),
                onPressed: () => _recorder.stop(r),
                icon: const Icon(Icons.stop),
              )
            else
              IconButton(
                tooltip: r.state == RecordingState.scheduled
                    ? tr('Cancel ${r.title}', 'Annulla ${r.title}')
                    : tr('Delete ${r.title}', 'Elimina ${r.title}'),
                onPressed: () => _remove(r),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
    );
  }

  void _tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _exportRules() async {
    try {
      final to = await saveTextFile(
        'palinsestra-rules',
        'json',
        _recorder.exportRules(),
        replace: askReplace(context),
        own: _recorder.library.ownFiles,
      );
      if (to == null) return;
      _tell(tr('Rules saved in $to', 'Regole salvate in $to'));
    } on NoPlaceToSave {
      _tell(
        tr(
          'There is no app here to choose where to save.',
          'Qui non c\'è un\'app per scegliere dove salvare.',
        ),
      );
    } on Object catch (e) {
      _tell(tr('Save failed: $e', 'Salvataggio non riuscito: $e'));
    }
  }

  Future<void> _importRules() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          // Phones filter by type and not by extension: everything is shown.
          if (!AppFolders.mobile)
            const XTypeGroup(label: 'JSON', extensions: ['json']),
        ],
      );
      if (file == null) return;
      final n = await _recorder.importRules(await file.readAsString());
      _tell(
        n == 1
            ? tr('One rule imported', 'Una regola importata')
            : tr('$n rules imported', '$n regole importate'),
      );
    } on FormatException catch (e) {
      _tell(e.message);
    } on Object {
      _tell(tr('Unreadable file', 'File illeggibile'));
    }
  }

  Widget _ruleTile(RecordRule rule) {
    String hm(int? m, String none) => m == null
        ? none
        : '${(m ~/ 60).toString().padLeft(2, '0')}:'
              '${(m % 60).toString().padLeft(2, '0')}';
    return ContextArea(
      longPress: true,
      items: () => [
        contextItem(
          tr('Edit…', 'Modifica…'),
          () => showRuleDialog(context, _recorder, rule: rule),
        ),
        contextItem(
          rule.enabled ? tr('Turn off', 'Spegni') : tr('Turn on', 'Accendi'),
          () => _recorder.saveRule(rule.copyWith(enabled: !rule.enabled)),
        ),
        contextItem(
          tr('Delete', 'Elimina'),
          () => _recorder.removeRule(rule.id),
        ),
      ],
      child: ListTile(
        key: Key('rule-${rule.id}'),
        leading: const Icon(Icons.repeat),
        title: Text(rule.name),
        subtitle: Text(
          [
            rule.channel ?? tr('All channels', 'Tutti i canali'),
            if (rule.days.isNotEmpty)
              [for (final d in rule.days.toList()..sort()) shortDays[d - 1]]
                  .join(' '),
            if (rule.fromMinute != null || rule.toMinute != null)
              tr(
                'between ${hm(rule.fromMinute, '00:00')} and ${hm(rule.toMinute, '24:00')}',
                'tra ${hm(rule.fromMinute, '00:00')} e ${hm(rule.toMinute, '24:00')}',
              ),
            if (rule.folder != null)
              tr('folder ${rule.folder}', 'cartella ${rule.folder}'),
            if (rule.limit > 0)
              tr(
                '${_recorder.madeBy(rule.id)} of ${rule.limit} made',
                'fatte ${_recorder.madeBy(rule.id)} di ${rule.limit}',
              ),
            for (final MapEntry(:key, :value)
                in _recorder.blockedBy(rule.id).entries)
              tr(
                'does not record on $key: $value',
                'non registra su $key: $value',
              ),
            if (_recorder.skippedBy(rule.id) > 0)
              tr(
                '${_recorder.skippedBy(rule.id)} skipped: connections busy',
                '${_recorder.skippedBy(rule.id)} saltate: collegamenti occupati',
              ),
            if (rule.keep > 0)
              rule.keep == 1
                  ? tr('keeps the last one', "tiene l'ultima")
                  : tr(
                      'keeps the last ${rule.keep}',
                      'tiene le ultime ${rule.keep}',
                    ),
            if (!rule.enabled) tr('off', 'spenta'),
          ].join(' · '),
        ),
        onTap: () => showRuleDialog(context, _recorder, rule: rule),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: tr('Rule ${rule.name}', 'Regola ${rule.name}'),
              child: Switch(
                value: rule.enabled,
                onChanged: (on) =>
                    _recorder.saveRule(rule.copyWith(enabled: on)),
              ),
            ),
            IconButton(
              tooltip: tr(
                'Delete the rule ${rule.name}',
                'Elimina la regola ${rule.name}',
              ),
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
      child: PageScaffold(
        appBar: AppBar(
          title: Text(tr('Recordings', 'Registrazioni')),
          actions: [
            IconButton(
              key: const Key('new-rule'),
              tooltip: tr('New automatic rule', 'Nuova regola automatica'),
              onPressed: () => showRuleDialog(context, _recorder),
              icon: const Icon(Icons.add),
            ),
            PopupMenuButton<bool>(
              key: const Key('rules-file-menu'),
              tooltip: tr('Rules on file', 'Regole su file'),
              icon: const Icon(Icons.import_export),
              onSelected: (save) => save ? _exportRules() : _importRules(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: true,
                  enabled: _recorder.rules.isNotEmpty,
                  child: Text(
                    tr(
                      'Export the rules to a file…',
                      'Esporta le regole su un file…',
                    ),
                  ),
                ),
                PopupMenuItem(
                  value: false,
                  child: Text(
                    tr(
                      'Import the rules from a file…',
                      'Importa le regole da un file…',
                    ),
                  ),
                ),
              ],
            ),
            ListenableBuilder(
              listenable: _recorder,
              builder: (_, _) => IconButton(
                key: const Key('recordings-several'),
                tooltip: tr('Select several…', 'Scegli più voci…'),
                onPressed: _recorder.all.length > 1 ? _several : null,
                icon: const Icon(Icons.checklist),
              ),
            ),
            if (!AppFolders.mobile)
              IconButton(
                tooltip: tr('Open the folder', 'Apri la cartella'),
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
            final done = [...all.where((r) => r.state == RecordingState.done)];
            final failed = [
              ...all.where((r) => r.state == RecordingState.failed),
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
                      tr(
                        'They are saved in ${_recorder.directory}',
                        'Si salvano in ${_recorder.directory}',
                      ),
                      if (_free case final f?)
                        tr('${formatSize(f)} free', 'liberi ${formatSize(f)}'),
                    ].join(' · '),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    AppFolders.mobile
                        ? tr(
                            'To record, Palinsestra must stay open and in the foreground.',
                            'Per registrare, Palinsestra deve restare aperta e '
                                'in primo piano.',
                          )
                        : tr(
                            'To record, the computer must stay on with Palinsestra open.',
                            'Per registrare, il computer deve restare acceso '
                                'con Palinsestra aperta.',
                          ),
                  ),
                ),
                if (all.isEmpty && _recorder.rules.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      tr(
                        'Nothing yet. You can record from the guide, from the menu of '
                            'a channel or, while you watch, with the “Record” button.',
                        'Ancora niente. Si registra dalla guida, dal menù di un '
                            'canale o, mentre guardi, con il pulsante "Registra".',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (_alerts.isNotEmpty) ...[
                  heading(tr('To know', 'Da sapere')),
                  for (final a in _alerts)
                    AlertTile(
                      key: Key('alert-${a.id}'),
                      title: a.title,
                      text: a.text,
                      at: a.at,
                      urgent: a.urgent,
                      onSeen: !a.dismissible
                          ? null
                          : () {
                              _recorder.alertSeen(a.id);
                              unawaited(_readFree());
                            },
                    ),
                ],
                if (running.isNotEmpty) ...[
                  heading(tr('In progress', 'In corso')),
                  ...running.map(_tile),
                ],
                if (waiting.isNotEmpty) ...[
                  heading(tr('Scheduled', 'In programma')),
                  ...waiting.map(_tile),
                ],
                if (_recorder.rules.isNotEmpty) ...[
                  heading(tr('Automatic rules', 'Regole automatiche')),
                  ..._recorder.rules.map(_ruleTile),
                ],
                if (done.isNotEmpty) ...[
                  heading(tr('Recorded', 'Registrate')),
                  ...done.map(_tile),
                ],
                if (failed.isNotEmpty) ...[
                  heading(tr('Failed', 'Non riuscite')),
                  ...failed.map(_tile),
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
