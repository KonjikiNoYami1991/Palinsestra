// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../library_controller.dart';
import '../multiview.dart';
import '../out_of_view.dart';
import '../playback.dart';
import '../settings.dart';
import 'context_menu.dart';
import 'drm_badge.dart';
import 'player_pane.dart' show StopNotices;
import 'source_badge.dart';

/// Opens multiview. The channel being watched goes in the first tile; on exit
/// it goes back to the channel of the tile with the audio.
Future<void> showMultiview(
  BuildContext context, {
  required LibraryController library,
  required PlaybackController playback,
  required MultiviewSupport support,
  AppSettings? settings,
}) async {
  final start = playback.channel;
  // The main player stops: one connection and one decoder less.
  await playback.stop();
  // It starts from the last configuration (layout and channels); the channel
  // being watched takes the first tile.
  final layout = MultiviewLayout.values
      .where((l) => l.name == settings?.multiviewLayout)
      .firstOrNull;
  final session = MultiviewSession(
    support,
    layout: layout ?? MultiviewLayout.four,
    gate: playback.gate,
  );
  final all = library.library?.root.allChannels ?? const <ChannelNode>[];
  final saved = settings?.multiviewChannels ?? const <String?>[];
  for (var i = 0; i < session.tiles.length; i++) {
    final channel = i == 0 && start != null
        ? start
        : (i < saved.length && saved[i] != null
              ? all.where((c) => c.key.value == saved[i]).firstOrNull
              : null);
    if (channel != null) await session.play(i, channel);
  }
  if (!context.mounted) {
    session.dispose();
    return;
  }
  final navigator = Navigator.of(context);
  final page = MaterialPageRoute<void>(
    builder: (_) =>
        MultiviewPage(library: library, session: session, player: playback),
  );
  List<String?> watched() => [
    for (final t in session.tiles) t.channel?.key.value,
  ];
  // While the page is open, whatever stops playback by itself (sleep timer, "Are
  // you still watching?") stops the tiles too, and closes it.
  List<String?>? stopped;
  final others = playback.stopOthers;
  playback
    ..stopOthers = () async {
      stopped ??= watched();
      await others?.call();
      await Future.wait([for (final t in session.tiles) t.stop()]);
      if (!page.isActive) return;
      navigator
        ..popUntil((r) => r == page)
        ..pop();
    }
    ..idleCheck.elsewhere = () => session.tiles.any((t) => t.channel != null);
  final away = AppFolders.mobile ? OutOfView(() => session.tiles) : null;
  await navigator.push(page);
  away?.dispose();
  playback
    ..stopOthers = others
    ..idleCheck.elsewhere = null;
  final back = stopped == null ? session.audioChannel : null;
  settings?.saveMultiview(session.layout.name, stopped ?? watched());
  session.dispose();
  if (back != null) await playback.play(back);
}

/// Several channels together. Keys: 1…4 choose the tile (and its audio),
/// PgUp/PgDn or CH± change channel in the chosen tile, Enter/OK opens the
/// channel list, F enlarges, Esc goes back to the grid or exits.
class MultiviewPage extends StatelessWidget {
  const MultiviewPage({
    super.key,
    required this.library,
    required this.session,
    this.player,
  });

  final LibraryController library;
  final MultiviewSession session;

  /// The main player, whose sleep timer and "Are you still watching?" hold here
  /// too.
  final PlaybackController? player;

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
  ];
  static const _numpad = [
    LogicalKeyboardKey.numpad1,
    LogicalKeyboardKey.numpad2,
    LogicalKeyboardKey.numpad3,
    LogicalKeyboardKey.numpad4,
  ];

  void _zap(int delta) {
    final list = library.visibleChannels;
    if (list.isEmpty) return;
    final tile = session.tiles[session.selected];
    final i = tile.channel == null
        ? -1
        : list.indexWhere((c) => c.key == tile.channel!.key);
    session.play(session.selected, list[(i + delta) % list.length]);
  }

  Future<void> _pick(BuildContext context) async {
    final channel = await showDialog<ChannelNode>(
      context: context,
      builder: (_) => _ChannelPicker(library: library),
    );
    if (channel != null) await session.play(session.selected, channel);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => CallbackShortcuts(
      bindings: {
        for (var i = 0; i < session.tiles.length; i++) ...{
          SingleActivator(_digits[i]): () => session.select(i),
          SingleActivator(_numpad[i]): () => session.select(i),
        },
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _zap(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _zap(-1),
        const SingleActivator(LogicalKeyboardKey.channelUp): () => _zap(1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () => _zap(-1),
        const SingleActivator(LogicalKeyboardKey.enter): () => _pick(context),
        const SingleActivator(LogicalKeyboardKey.select): () => _pick(context),
        const SingleActivator(LogicalKeyboardKey.keyF): session.toggleMaximized,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (session.maximized != null) {
            session.toggleMaximized();
          } else {
            Navigator.of(context).maybePop();
          }
        },
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: const Text('Multiview'),
            actions: [
              IconButton(
                key: const Key('multiview-pick'),
                tooltip: tr(
                  'Channel of tile ${session.selected + 1} (Enter)',
                  'Canale del riquadro ${session.selected + 1} (Invio)',
                ),
                onPressed: () => _pick(context),
                icon: const Icon(Icons.list),
              ),
              PopupMenuButton<MultiviewLayout>(
                key: const Key('multiview-layout'),
                tooltip: tr(
                  'Layout: ${session.layout.label}',
                  'Disposizione: ${session.layout.label}',
                ),
                icon: const Icon(Icons.dashboard_outlined),
                onSelected: (l) => session.layout = l,
                itemBuilder: (_) => [
                  for (final l in MultiviewLayout.values)
                    CheckedPopupMenuItem(
                      value: l,
                      checked: l == session.layout,
                      child: Text(l.label),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem<MultiviewLayout>(
                    enabled: false,
                    child: Text(
                      tr(
                        'Every tile uses a decoder and a connection:\nsome providers allow '
                            'only one.',
                        'Ogni riquadro usa un decoder e una connessione:\n'
                            'alcuni provider ne permettono una sola.',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Column(
            children: [
              Expanded(child: _grid(context)),
              if (player case final p?) StopNotices(playback: p),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _grid(BuildContext context) {
    Widget tile(int i) => _Tile(
      session: session,
      index: i,
      onPick: () {
        session.select(i);
        _pick(context);
      },
    );
    if (session.maximized case final m?) return tile(m);
    Widget col(List<int> ids) =>
        Column(children: [for (final i in ids) Expanded(child: tile(i))]);
    return switch (session.layout) {
      MultiviewLayout.two => Row(
        children: [
          Expanded(child: tile(0)),
          Expanded(child: tile(1)),
        ],
      ),
      MultiviewLayout.three => Row(
        children: [
          Expanded(flex: 2, child: tile(0)),
          Expanded(child: col([1, 2])),
        ],
      ),
      MultiviewLayout.four => Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: tile(0)),
                Expanded(child: tile(1)),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(child: tile(2)),
                Expanded(child: tile(3)),
              ],
            ),
          ),
        ],
      ),
      MultiviewLayout.onePlusThree => Row(
        children: [
          Expanded(flex: 3, child: tile(0)),
          Expanded(child: col([1, 2, 3])),
        ],
      ),
    };
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.session,
    required this.index,
    required this.onPick,
  });

  final MultiviewSession session;
  final int index;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    // Session already closed while the page leaves with its animation.
    if (index >= session.tiles.length) {
      return const ColoredBox(color: Colors.black);
    }
    final p = session.tiles[index];
    final channel = p.channel;
    final selected = session.selected == index;
    final audio = session.audioTile == index;
    final scheme = Theme.of(context).colorScheme;
    final label = channel == null
        ? tr('Tile ${index + 1}: empty', 'Riquadro ${index + 1}: vuoto')
        : tr(
            'Tile ${index + 1}: ${channel.name}${audio ? ', with audio' : ''}',
            'Riquadro ${index + 1}: ${channel.name}'
                '${audio ? ', con audio' : ''}',
          );
    return Semantics(
      key: Key('multiview-tile-$index'),
      button: true,
      selected: selected,
      label: label,
      onTap: () => session.select(index),
      child: ContextArea(
        items: () => [
          contextItem(
            channel == null
                ? tr('Choose a channel…', 'Scegli un canale…')
                : tr('Change channel…', 'Cambia canale…'),
            onPick,
          ),
          if (channel != null) ...[
            contextItem(
              tr('Listen to this one', 'Ascolta questo'),
              () => session.select(index),
            ),
            contextItem(
              tr('Enlarge or shrink', 'Ingrandisci o rimpicciolisci'),
              () {
                session.select(index);
                session.toggleMaximized();
              },
            ),
            contextItem(
              tr('Empty the tile', 'Svuota il riquadro'),
              () => unawaited(p.stop()),
            ),
          ],
        ],
        child: GestureDetector(
          onTap: () => session.select(index),
          onDoubleTap: () {
            session.select(index);
            session.toggleMaximized();
          },
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Colors.black,
              // Chosen: thick border, not just a different colour.
              border: Border.all(
                color: selected ? scheme.primary : Colors.white24,
                width: selected ? 3 : 1,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (channel != null)
                  ExcludeSemantics(
                    child: session.support.video(context, p.engine),
                  )
                else
                  Center(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: onPick,
                      icon: const Icon(Icons.add),
                      label: Text(tr('Choose a channel', 'Scegli un canale')),
                    ),
                  ),
                if (p.state == PlaybackState.opening)
                  const Center(child: CircularProgressIndicator()),
                if (channel != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ExcludeSemantics(
                      child: Container(
                        color: Colors.black54,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${index + 1}',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                p.message ?? channel.name,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.state == PlaybackState.failed
                                      ? Colors.redAccent
                                      : Colors.white,
                                ),
                              ),
                            ),
                            Icon(
                              audio ? Icons.volume_up : Icons.volume_off,
                              size: 18,
                              color: audio ? Colors.white : Colors.white54,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// List of the view's channels with tolerant search.
class _ChannelPicker extends StatefulWidget {
  const _ChannelPicker({required this.library});

  final LibraryController library;

  @override
  State<_ChannelPicker> createState() => _ChannelPickerState();
}

class _ChannelPickerState extends State<_ChannelPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final lib = widget.library;
    final all = lib.visibleChannels;
    final normalizer = lib.library?.normalizer ?? const NameNormalizer();
    final shown = _query.trim().isEmpty
        ? all
        : ChannelSearch(_query, normalizer: normalizer).rank(all);
    return AlertDialog(
      title: Text(tr('Choose the channel', 'Scegli il canale')),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(
          children: [
            TextField(
              key: const Key('multiview-search'),
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr(
                  'Search channel, group or number',
                  'Cerca canale, gruppo o numero',
                ),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
              onSubmitted: (_) {
                if (shown.isNotEmpty) Navigator.pop(context, shown.first);
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) => ListTile(
                  title: Row(
                    children: [
                      Flexible(child: Text(shown[i].name)),
                      DrmBadge(shown[i].protection),
                      SourceBadge.service(shown[i].primary),
                      SourceBadge.playlist(shown[i].primary, widget.library),
                    ],
                  ),
                  onTap: () => Navigator.pop(context, shown[i]),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'Annulla')),
        ),
      ],
    );
  }
}
