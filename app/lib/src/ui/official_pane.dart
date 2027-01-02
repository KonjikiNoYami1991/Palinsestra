// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../pip.dart';
import '../pip_layout.dart';
import '../playback.dart';
import 'pip_view.dart';
import 'player_pane.dart' show VolumeButton;
import 'tv_scope.dart';

/// Height of the strip with the controls, above the video.
const officialStripHeight = 56.0;

/// YouTube and Twitch channels: their official player and, **above and not in
/// front**, the few controls that make sense. The two services do not allow
/// covering it; what cannot be done (recording, tiles, audio) is not there.
class OfficialPane extends StatelessWidget {
  const OfficialPane({
    super.key,
    required this.playback,
    required this.video,
    required this.fullscreen,
    required this.onToggleFullscreen,
    this.controls,
    this.pip,
    this.onLink,
  });

  final PlaybackController playback;
  final WidgetBuilder video;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  /// Contains the focus of the controls (remote control).
  final FocusNode? controls;
  final PipSession? pip;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final service = playback.official?.service;
        if (service == null) return const SizedBox.expand();
        final wide = box.maxWidth >= 560, tv = TvScope.of(context);
        final tiles = pip?.tiles.length ?? 0;
        final tile = tiles == 0
            ? Size.zero
            : pipTileSize(
                box.maxWidth,
                max(0, box.maxHeight - officialStripHeight),
                tiles,
                pip!.settings.pipSize,
              );
        return ColoredBox(
          color: Colors.black,
          child: Column(
            children: [
              Padding(
                padding: tv
                    ? EdgeInsets.fromLTRB(
                        TvScope.margin.left,
                        TvScope.margin.top,
                        TvScope.margin.right,
                        0,
                      )
                    // In full screen the strip stays clear of the notch.
                    : MediaQuery.paddingOf(context).copyWith(bottom: 0),
                child: SizedBox(
                  height: officialStripHeight,
                  child: Focus(
                    focusNode: controls,
                    skipTraversal: true,
                    child: _strip(context, service, wide: wide, tv: tv),
                  ),
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: video(context)),
                    // Beside, not on top.
                    if (tiles > 0)
                      Padding(
                        padding: const EdgeInsets.all(pipGap),
                        child: Center(
                          child: PipView(
                            session: pip!,
                            tile: tile,
                            area: box.biggest,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _strip(
    BuildContext context,
    OfficialService service, {
    required bool wide,
    required bool tv,
  }) {
    Widget button(String key, String label, IconData icon, VoidCallback run) =>
        IconButton(
          key: Key(key),
          tooltip: label,
          color: Colors.white,
          onPressed: run,
          icon: Icon(icon),
        );
    final text =
        playback.message ??
        tr(
          'Official ${service.label} player${wide ? ': no recording, tiles and processed audio' : ''}',
          'Lettore ufficiale di ${service.label}'
              '${wide ? ': niente registrazione, riquadri e audio elaborato' : ''}',
        );
    void open() => unawaited(openOfficialPage(context, playback));
    return Row(
      children: [
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                playback.channel?.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Semantics(
                liveRegion: true,
                child: Tooltip(
                  message: text,
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!tv)
          button(
            'official-pause',
            playback.paused
                ? tr('Resume (Space)', 'Riprendi (Spazio)')
                : tr('Pause (Space)', 'Pausa (Spazio)'),
            playback.paused ? Icons.play_arrow : Icons.pause,
            () => unawaited(playback.setPaused(!playback.paused)),
          ),
        if (!tv) VolumeButton(playback: playback, slider: wide),
        if (wide)
          TextButton.icon(
            key: const Key('official-open'),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: open,
            icon: const Icon(Icons.open_in_new),
            label: Text(
              tr('Open on ${service.label}', 'Apri su ${service.label}'),
            ),
          )
        else
          button(
            'official-open',
            tr('Open on ${service.label}', 'Apri su ${service.label}'),
            Icons.open_in_new,
            open,
          ),
        if (onLink case final link? when wide)
          button(
            'official-link',
            tr('Show link', 'Mostra link'),
            Icons.link,
            link,
          ),
        if (!tv)
          button(
            'official-stop',
            tr('Stop', 'Ferma'),
            Icons.stop,
            () => unawaited(playback.stop()),
          ),
        if (!tv)
          button(
            'player-fullscreen',
            fullscreen
                ? tr(
                    'Leave full screen (Esc)',
                    'Esci dallo schermo intero (Esc)',
                  )
                : tr('Full screen (F)', 'Schermo intero (F)'),
            fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            onToggleFullscreen,
          ),
      ],
    );
  }
}

/// Opens the channel being watched outside Palinsestra, and says if it fails.
Future<void> openOfficialPage(
  BuildContext context,
  PlaybackController playback,
) async {
  final name = playback.official?.service.label;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await playback.openOfficialPage();
  } on Object {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(tr('Could not open $name', 'Non riesco ad aprire $name')),
      ),
    );
  }
}

/// The first time: whose player it is and what it entails.
Future<bool> confirmOfficial(
  BuildContext context,
  OfficialService service,
) async {
  final name = service.label;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('This channel is on $name', 'Questo canale è su $name')),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'It plays in the official $name player, with its ads. When you '
                    'open it, $name receives your network address and may use its '
                    'cookies, as on its site, and its terms apply.',
                'Si guarda col lettore ufficiale di $name, con la sua '
                    'pubblicità. Aprendolo $name riceve il tuo indirizzo di rete e '
                    'può usare i suoi cookie, come sul suo sito, e valgono le sue '
                    'condizioni.',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'It cannot be recorded nor put into a tile, and it does not go '
                    'through Palinsestra\'s VPN.',
                'Non si può registrare né mettere in un riquadro, e non passa '
                    'dalla VPN di Palinsestra.',
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              tr(
                'Terms: ${service.terms}\nPrivacy: ${service.privacy}',
                'Condizioni: ${service.terms}\nPrivacy: ${service.privacy}',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Cancel', 'Annulla')),
        ),
        FilledButton(
          key: const Key('official-accept'),
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('OK, open', 'Va bene, apri')),
        ),
      ],
    ),
  );
  return ok ?? false;
}
