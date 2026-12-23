// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';

import '../playback.dart';
import '../tracks.dart';

/// Scelta di audio, sottotitoli e adattamento dell'immagine per il canale
/// in visione. Le tracce si leggono all'apertura: cambiano da un flusso
/// all'altro.
Future<void> showTracksDialog(
  BuildContext context,
  PlaybackController playback,
) async {
  final tracks = await playback.engine.tracks();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => _TracksDialog(playback: playback, tracks: tracks),
  );
}

class _TracksDialog extends StatefulWidget {
  const _TracksDialog({required this.playback, required this.tracks});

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
