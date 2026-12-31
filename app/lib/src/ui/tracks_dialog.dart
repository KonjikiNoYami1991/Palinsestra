// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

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
      title: Text(
        tr('Audio, subtitles and picture', 'Audio, sottotitoli e immagine'),
      ),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (video.length > 1) ...[
              heading(tr('Quality', 'Qualità')),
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
                    ? tr(
                        'No audio track declared',
                        'Nessuna traccia audio dichiarata',
                      )
                    : tr(
                        'One track only: ${audio.single.label(0)}',
                        "Una sola traccia: ${audio.single.label(0)}",
                      ),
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
            heading(tr('Subtitles', 'Sottotitoli')),
            if (subtitles.isEmpty)
              Text(
                tr(
                  'This channel has no subtitles',
                  'Questo canale non ha sottotitoli',
                ),
              )
            else
              RadioGroup<String?>(
                groupValue: _subtitle,
                onChanged: (id) => _choose(TrackKind.subtitle, id),
                child: Column(
                  children: [
                    option(TrackKind.subtitle, null, tr('None', 'Nessuno')),
                    for (final (i, s) in subtitles.indexed)
                      option(TrackKind.subtitle, s.id, s.label(i)),
                  ],
                ),
              ),
            heading(tr('Picture', 'Immagine')),
            ValueListenableBuilder(
              valueListenable: widget.playback.aspect,
              builder: (context, aspect, _) => DropdownMenu<VideoAspect>(
                key: const Key('track-aspect'),
                label: Text(tr('Fit (R)', 'Adattamento (R)')),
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
          child: Text(tr('Close', 'Chiudi')),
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
    AudioOutput.auto when Platform.isMacOS => tr(
      'It reduces 5.1 to stereo if fewer speakers are needed. To fill '
          'the surround with stereo channels choose 5.1 or 7.1',
      'Riduce un 5.1 allo stereo se servono meno casse. Per riempire il '
          'surround con i canali stereo scegli 5.1 o 7.1',
    ),
    AudioOutput.auto when !fullAudio => tr(
      'If the channel has more audio than the speakers, it reduces it',
      'Se il canale ha più audio delle casse, lo riduce',
    ),
    AudioOutput.auto => tr(
      'It adapts to the speakers: reduces 5.1 to stereo, and fills the '
          'surround if the channel is stereo',
      'Si adatta alle casse: riduce un 5.1 allo stereo, e riempie il surround '
          'se il canale è stereo',
    ),
    AudioOutput.original => tr(
      'It reduces if fewer speakers are needed, but does not fill the '
          'extra ones',
      'Riduce se servono meno casse, ma non riempie quelle in più',
    ),
    AudioOutput.mono => tr(
      'Everything on a single channel',
      'Tutto su un solo canale',
    ),
    AudioOutput.stereo => tr(
      'Always two speakers, or headphones',
      'Sempre due casse, o le cuffie',
    ),
    _ when !fullAudio => tr(
      'Here the extra speakers stay silent with stereo channels',
      'Qui le casse in più restano mute con i canali stereo',
    ),
    _ => tr(
      'It fills with stereo channels too',
      'Riempie anche con i canali stereo',
    ),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownMenu<AudioOutput>(
          key: const Key('audio-output'),
          label: Text(tr('Audio output', 'Uscita audio')),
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
            title: Text(
              tr(
                'Dolby and DTS to the AV receiver',
                'Dolby e DTS al sintoamplificatore',
              ),
            ),
            subtitle: Text(
              tr(
                'It sends them compressed (HDMI or optical). The volume is set '
                    'on the amplifier, and on Windows and Mac the other apps stay '
                    'silent',
                'Li manda compressi (HDMI o ottico). Il volume si regola '
                    'dall\'amplificatore, e su Windows e Mac le altre app restano mute',
              ),
            ),
            value: settings.audioPassthrough,
            onChanged: (on) => settings.audioPassthrough = on,
          ),
      ],
    ),
  );
}
