// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

import '../audio_output.dart';
import '../playback.dart';
import '../settings.dart';
import '../tracks.dart';

/// Choice of audio, subtitles and picture fit for the channel being watched.
/// The tracks are read on opening: they change from one stream to another.
Future<void> showTracksDialog(
  BuildContext context,
  PlaybackController playback, {
  AppSettings? settings,
}) async {
  final tracks = await playback.engine.tracks();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) =>
        _TracksDialog(playback: playback, tracks: tracks, settings: settings),
  );
}

class _TracksDialog extends StatefulWidget {
  const _TracksDialog({
    required this.playback,
    required this.tracks,
    required this.settings,
  });

  final AppSettings? settings;

  final PlaybackController playback;
  final List<MediaTrack> tracks;

  @override
  State<_TracksDialog> createState() => _TracksDialogState();
}

class _TracksDialogState extends State<_TracksDialog> {
  late String? _video = _selected(TrackKind.video);
  late String? _audio = _selected(TrackKind.audio);
  late String? _subtitle = _selected(TrackKind.subtitle);

  String? _selected(TrackKind kind) =>
      widget.tracks.where((t) => t.kind == kind && t.selected).firstOrNull?.id;

  List<MediaTrack> _of(TrackKind kind) =>
      widget.tracks.where((t) => t.kind == kind).toList();

  Future<void> _choose(TrackKind kind, String? id) async {
    setState(() {
      switch (kind) {
        case TrackKind.video:
          _video = id;
        case TrackKind.audio:
          _audio = id;
        case TrackKind.subtitle:
          _subtitle = id;
      }
    });
    await widget.playback.engine.selectTrack(kind, id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final video = _of(TrackKind.video)
      ..sort(
        (a, b) => (b.bitrate ?? b.height ?? 0) - (a.bitrate ?? a.height ?? 0),
      );
    final audio = _of(TrackKind.audio);
    final subtitles = _of(TrackKind.subtitle);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Semantics(header: true, child: Text(text, style: t.titleSmall)),
    );
    Widget option(TrackKind kind, String? id, String label) => RadioListTile(
      key: Key('track-${kind.name}-${id ?? 'none'}'),
      contentPadding: EdgeInsets.zero,
      value: id,
      title: Text(label),
    );
    return AlertDialog(
      title: const Text('Audio, sottotitoli e immagine'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (video.length > 1) ...[
              heading('Qualità'),
              RadioGroup<String?>(
                groupValue: _video,
                onChanged: (id) => _choose(TrackKind.video, id),
                child: Column(
                  children: [
                    for (final (i, v) in video.indexed)
                      option(TrackKind.video, v.id, v.qualityLabel(i)),
                  ],
                ),
              ),
            ],
            heading('Audio'),
            if (audio.length < 2)
              Text(
                audio.isEmpty
                    ? 'Nessuna traccia audio dichiarata'
                    : "Una sola traccia: ${audio.single.label(0)}",
              )
            else
              RadioGroup<String?>(
                groupValue: _audio,
                onChanged: (id) => _choose(TrackKind.audio, id),
                child: Column(
                  children: [
                    for (final (i, a) in audio.indexed)
                      option(TrackKind.audio, a.id, a.label(i)),
                  ],
                ),
              ),
            if (widget.settings case final s?) ...[
              const SizedBox(height: 12),
              AudioOutputMenu(settings: s),
            ],
            heading('Sottotitoli'),
            if (subtitles.isEmpty)
              const Text('Questo canale non ha sottotitoli')
            else
              RadioGroup<String?>(
                groupValue: _subtitle,
                onChanged: (id) => _choose(TrackKind.subtitle, id),
                child: Column(
                  children: [
                    option(TrackKind.subtitle, null, 'Nessuno'),
                    for (final (i, s) in subtitles.indexed)
                      option(TrackKind.subtitle, s.id, s.label(i)),
                  ],
                ),
              ),
            heading('Immagine'),
            ValueListenableBuilder(
              valueListenable: widget.playback.aspect,
              builder: (context, aspect, _) => DropdownMenu<VideoAspect>(
                key: const Key('track-aspect'),
                label: const Text('Adattamento (R)'),
                expandedInsets: EdgeInsets.zero,
                initialSelection: aspect,
                onSelected: (v) {
                  if (v != null) widget.playback.aspect.value = v;
                },
                dropdownMenuEntries: [
                  for (final a in VideoAspect.values)
                    DropdownMenuEntry(value: a, label: a.label),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
      ],
    );
  }
}

/// How many speakers to send the audio to, and whether to leave it compressed.
class AudioOutputMenu extends StatelessWidget {
  const AudioOutputMenu({super.key, required this.settings});

  final AppSettings settings;

  static String _about(AudioOutput o) => switch (o) {
    AudioOutput.auto when Platform.isMacOS =>
      'Riduce un 5.1 allo stereo se servono meno casse. Per riempire il '
          'surround con i canali stereo scegli 5.1 o 7.1',
    AudioOutput.auto when !fullAudio =>
      'Se il canale ha più audio delle casse, lo riduce',
    AudioOutput.auto =>
      'Si adatta alle casse: riduce un 5.1 allo stereo, e riempie il surround '
          'se il canale è stereo',
    AudioOutput.original =>
      'Riduce se servono meno casse, ma non riempie quelle in più',
    AudioOutput.mono => 'Tutto su un solo canale',
    AudioOutput.stereo => 'Sempre due casse, o le cuffie',
    _ when !fullAudio => 'Qui le casse in più restano mute con i canali stereo',
    _ => 'Riempie anche con i canali stereo',
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownMenu<AudioOutput>(
          key: const Key('audio-output'),
          label: const Text('Uscita audio'),
          expandedInsets: EdgeInsets.zero,
          initialSelection: settings.audioOutput,
          onSelected: (v) {
            if (v != null) settings.audioOutput = v;
          },
          dropdownMenuEntries: [
            for (final o in AudioOutput.values)
              DropdownMenuEntry(value: o, label: o.label),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _about(settings.audioOutput),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (fullAudio)
          SwitchListTile(
            key: const Key('audio-passthrough'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Dolby e DTS al sintoamplificatore'),
            subtitle: const Text(
              'Li manda compressi (HDMI o ottico). Il volume si regola '
              'dall\'amplificatore, e su Windows e Mac le altre app restano mute',
            ),
            value: settings.audioPassthrough,
            onChanged: (on) => settings.audioPassthrough = on,
          ),
      ],
    ),
  );
}
