// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:storage_core/language.dart';

import 'recorder.dart';
import 'recording_health.dart';

/// Something that calls for the user's attention, in words for them.
final class Alert {
  const Alert({
    required this.id,
    required this.kind,
    required this.title,
    required this.text,
    this.at,
    this.urgent = false,
    this.dismissible = false,
  });

  /// The same for as long as the same thing lasts.
  final String id;

  /// What it is about: `space`, `recording`, `source`, `guide`.
  final String kind;
  final String title;
  final String text;

  /// The instant it concerns, for whoever shows it in their own time zone.
  final DateTime? at;

  /// Something is being lost, or already was.
  final bool urgent;

  /// It tells of something that is over: it goes away once it has been seen.
  /// The others go away by themselves when they are solved.
  final bool dismissible;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'text': text,
    'at': ?at?.toUtc().toIso8601String(),
    'urgent': urgent,
    'dismissible': dismissible,
  };
}

/// What is wrong, or soon will be, with the recordings of [recorder]: space,
/// failures, holes. Nothing is sent anywhere: whoever opens a page reads it.
final class RecordingAlerts {
  RecordingAlerts(this.recorder, this.file) {
    try {
      if (jsonDecode(file.readAsStringSync())
          case final Map<String, Object?> m) {
        for (final MapEntry(:key, :value) in m.entries) {
          if (value case final List<Object?> ids) {
            _seen[key] = {...ids.whereType<String>()};
          }
        }
      }
    } on Object {
      // Missing or damaged: at most an alert comes back.
    }
  }

  final Recorder recorder;

  /// Alerts already seen, by reader.
  final File file;
  final _seen = <String, Set<String>>{};

  /// How long a recording that went wrong is talked about.
  static const memory = Duration(days: 7);

  /// How far ahead the space is reckoned.
  static const horizon = Duration(days: 2);

  /// Without anything better: an HD channel, 8 Mbit/s.
  static const _bytesPerSecond = 1000 * 1000;

  /// Alerts for [reader] (`null` = who sees everything), the urgent ones
  /// first; [sees]: the recordings they can see.
  Future<List<Alert>> read({
    String? reader,
    bool Function(Recording r)? sees,
  }) async {
    final all = recorder.all.where(sees ?? (_) => true).toList();
    final seen = _seen[reader ?? ''] ?? const {};
    final out = [
      ?await _space(all),
      for (final r in all) ?_of(r),
    ].where((a) => !a.dismissible || !seen.contains(a.id)).toList();
    return [...out.where((a) => a.urgent), ...out.where((a) => !a.urgent)];
  }

  /// [reader] has seen the alerts [ids].
  void dismiss(Iterable<String> ids, {String? reader}) {
    final known = {for (final r in recorder.all) 'recording-${r.id}'};
    // Of the recordings no longer in the list nothing is remembered.
    _seen[reader ?? ''] = {...?_seen[reader ?? ''], ...ids}.intersection(known);
    try {
      File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({
            for (final MapEntry(:key, :value) in _seen.entries)
              if (value.isNotEmpty) key: [...value],
          }),
          flush: true,
        )
        ..renameSync(file.path);
    } on FileSystemException {
      // Full disk: they stay seen until the program closes.
    }
  }

  /// [named]: the recordings whose title can be said.
  Future<Alert?> _space(List<Recording> named) async {
    final now = DateTime.now();
    final due = [
      for (final r in recorder.all)
        if (r.state.index < RecordingState.done.index &&
            r.to.isAfter(now) &&
            r.from.isBefore(now.add(horizon)))
          r,
    ]..sort((a, b) => a.from.compareTo(b.from));
    // Who never records does not need to hear about it.
    if (recorder.all.isEmpty) return null;
    final free = await recorder.free(recorder.directory);
    Alert alert(
      String title,
      String text, {
      DateTime? at,
      bool urgent = true,
    }) => Alert(
      id: 'space',
      kind: 'space',
      title: title,
      text: text,
      at: at,
      urgent: urgent,
    );
    if (free == null) {
      return alert(
        tr(
          'The free space cannot be read: recordings are suspended',
          'Lo spazio libero non si legge: le registrazioni sono sospese',
        ),
        tr(
          'The disk of the recordings may be disconnected, or the folder gone.',
          'Forse il disco delle registrazioni è scollegato, o la cartella non '
              'c\'è più.',
        ),
      );
    }
    final spare = free - recorder.minFree;
    if (spare < 0) {
      return alert(
        tr(
          'Space almost full: recordings are suspended',
          'Spazio quasi finito: le registrazioni sono sospese',
        ),
        tr(
          '${_size(free)} are left. Free some space, or change folder in the '
              'settings.',
          'Restano ${_size(free)}. Libera spazio, o cambia cartella nelle '
              'impostazioni.',
        ),
      );
    }
    var need = 0;
    for (final r in due) {
      final from = r.from.isAfter(now) ? r.from : now;
      need += r.to.difference(from).inSeconds * _speedOf(r.channelId);
      if (need <= spare) continue;
      return alert(
        named.contains(r)
            ? tr(
                'There will not be enough space for “${r.title}”',
                'Lo spazio non basterà per «${r.title}»',
              )
            : tr(
                'There will not be enough space for the next recordings',
                'Lo spazio non basterà per le prossime registrazioni',
              ),
        tr(
          'The recordings up to there need about ${_size(need)}, and '
              '${_size(spare)} can be used. Free some space before then.',
          'Le registrazioni fino a lì chiedono circa ${_size(need)}, e se ne '
              'possono usare ${_size(spare)}. Libera spazio prima di allora.',
        ),
        at: r.from,
      );
    }
    if (spare < 2 * 3600 * _bytesPerSecond) {
      return alert(
        tr('Space is running out', 'Lo spazio sta finendo'),
        tr(
          'There is room for less than two hours in HD. Delete some recordings '
              'you have already watched.',
          'Ci stanno meno di due ore in HD. Elimina qualche registrazione già '
              'vista.',
        ),
        urgent: false,
      );
    }
    return null;
  }

  /// Bytes per second of a channel, from its latest recordings.
  int _speedOf(String channelId) {
    for (final r in recorder.all) {
      if (r.channelId != channelId) continue;
      if (r.health.averageRate case final bits?) return bits ~/ 8;
    }
    return _bytesPerSecond;
  }

  Alert? _of(Recording r) {
    final now = DateTime.now();
    Alert alert(
      String title,
      String text, {
      bool urgent = true,
      bool dismissible = true,
    }) => Alert(
      id: 'recording-${r.id}',
      kind: 'recording',
      title: title,
      text: '${r.channel}: $text',
      at: r.start,
      urgent: urgent,
      dismissible: dismissible,
    );
    String lost() {
      final s = r.health.lost.inSeconds, n = r.health.errors;
      return [
        if (s > 0)
          tr(
            'about ${_length(r.health.lost)} missing',
            'mancano circa ${_length(r.health.lost)}',
          ),
        if (n > 0) tr('$n errors in the stream', '$n errori nel flusso'),
      ].join(', ');
    }

    switch (r.state) {
      case RecordingState.scheduled:
        if (r.notice case final why?) {
          return alert(
            tr('“${r.title}” is at risk', '«${r.title}» è a rischio'),
            why,
            dismissible: false,
          );
        }
      case RecordingState.recording:
        // While it is going well the last problem is already over.
        // Just after a restart nothing is known yet.
        final started = recorder.startedAt;
        final last =
            r.health.last ??
            (r.health.bytes > 0 && started != null && started.isAfter(r.from)
                ? started
                : r.from);
        if (!r.paused && now.difference(last) > const Duration(minutes: 1)) {
          return alert(
            tr(
              '“${r.title}”: nothing is arriving',
              '«${r.title}»: non arriva nulla',
            ),
            r.error ?? Recorder.unavailable,
            dismissible: false,
          );
        }
      case RecordingState.failed when now.difference(r.to) < memory:
        return alert(
          tr(
            '“${r.title}” was not recorded',
            '«${r.title}» non è stata registrata',
          ),
          r.error ?? Recorder.unavailable,
        );
      case RecordingState.done when now.difference(r.to) < memory:
        if (r.error == Recorder.stoppedForSpace) {
          return alert(
            tr('“${r.title}” is incomplete', '«${r.title}» è incompleta'),
            r.error!,
          );
        }
        if (r.health.missing > 0.25) {
          return alert(
            tr('“${r.title}” is incomplete', '«${r.title}» è incompleta'),
            lost(),
          );
        }
        if (r.health.quality == RecordingQuality.poor) {
          return alert(
            tr('“${r.title}” came out badly', '«${r.title}» è venuta male'),
            lost(),
            urgent: false,
          );
        }
      case RecordingState.done || RecordingState.failed:
        break;
    }
    return null;
  }

  static String _size(int bytes) => tr(
    '${(bytes / 1e9).toStringAsFixed(1)} GB',
    '${(bytes / 1e9).toStringAsFixed(1).replaceAll('.', ',')} GB',
  );

  static String _length(Duration d) => d.inSeconds < 90
      ? tr('${d.inSeconds} seconds', '${d.inSeconds} secondi')
      : tr('${d.inMinutes} minutes', '${d.inMinutes} minuti');
}
