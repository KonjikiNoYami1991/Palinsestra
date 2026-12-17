// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../playback.dart';
import 'about.dart';
import 'player_pane.dart';
import 'sources_dialog.dart';

/// Pagina principale (desktop): gruppi · canali · player.
///
/// Scorciatoie: `F` o doppio clic sul video = solo video, `Esc` = esci,
/// `PagSu`/`PagGiù` = canale precedente/successivo nell'elenco.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.library,
    required this.playback,
    required this.video,
  });

  final LibraryController library;
  final PlaybackController playback;
  final WidgetBuilder video;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _videoOnly = false;

  LibraryController get lib => widget.library;
  PlaybackController get player => widget.playback;

  void _toggleVideoOnly() => setState(() => _videoOnly = !_videoOnly);

  void _zap(int delta) {
    final list = lib.visibleChannels;
    if (list.isEmpty) return;
    final current = player.channel;
    final i = current == null
        ? -1
        : list.indexWhere((c) => c.key == current.key);
    final next = list[(i + delta) % list.length];
    player.play(next);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyF): _toggleVideoOnly,
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (_videoOnly) _toggleVideoOnly();
      },
      const SingleActivator(LogicalKeyboardKey.pageDown): () => _zap(1),
      const SingleActivator(LogicalKeyboardKey.pageUp): () => _zap(-1),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([lib, player]),
          builder: (context, _) {
            final pane = PlayerPane(
              library: lib,
              playback: player,
              video: widget.video,
              onToggleVideoOnly: _toggleVideoOnly,
            );
            if (_videoOnly) return pane;
            if (lib.isEmpty) return _EmptyState(library: lib);
            return Row(
              children: [
                SizedBox(width: 230, child: _GroupPanel(library: lib)),
                const VerticalDivider(width: 1),
                SizedBox(
                  width: 340,
                  child: _ChannelPanel(library: lib, playback: player),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: pane),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.live_tv_outlined, size: 72),
          const SizedBox(height: 16),
          Text('Nessuna playlist', style: t.headlineSmall),
          const SizedBox(height: 8),
          const Text('Aggiungi un file M3U o un link alla tua playlist.'),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => showAddSourceDialog(context, library),
            icon: const Icon(Icons.add),
            label: const Text('Aggiungi playlist'),
          ),
        ],
      ),
    );
  }
}

class _GroupPanel extends StatelessWidget {
  const _GroupPanel({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final selected = library.groupPath.join(GroupNode.pathKeySeparator);
    Widget tile(GroupNode g, int depth) {
      final key = g.path.join(GroupNode.pathKeySeparator);
      final item = ListTile(
        dense: true,
        contentPadding: EdgeInsets.only(left: 16.0 + depth * 14, right: 8),
        selected: key == selected,
        title: Text(g.name, overflow: TextOverflow.ellipsis),
        trailing: Text('${g.allChannels.length}'),
        onTap: () => library.selectGroup(g.path),
      );
      if (g.groups.isEmpty) return item;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [item, for (final s in g.groups) tile(s, depth + 1)],
      );
    }

    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.apps),
          title: const Text('Tutti i canali'),
          selected: library.groupPath.isEmpty,
          onTap: () => library.selectGroup(const []),
        ),
        const Divider(height: 1),
        for (final g in library.topGroups) tile(g, 0),
      ],
    );
  }
}

class _ChannelPanel extends StatelessWidget {
  const _ChannelPanel({required this.library, required this.playback});

  final LibraryController library;
  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    final channels = library.visibleChannels;
    final current = playback.channel?.key;
    final problem = library.credentialProblem;
    return Column(
      children: [
        if (problem != null)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.errorContainer,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                const Icon(Icons.key_off, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    problem,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Cerca canale',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: library.search,
                ),
              ),
              IconButton(
                tooltip: 'Aggiorna playlist',
                onPressed: library.loading ? null : library.refreshNow,
                icon: library.loading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Informazioni',
                onPressed: () => showPalinsestraAbout(context),
                icon: const Icon(Icons.info_outline),
              ),
              IconButton(
                tooltip: 'Playlist',
                onPressed: () => showSourcesDialog(context, library),
                icon: Badge(
                  isLabelVisible: library.errors.isNotEmpty,
                  child: const Icon(Icons.playlist_play),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: channels.isEmpty
              ? Center(
                  child: Text(
                    library.loading ? 'Caricamento…' : 'Nessun canale',
                  ),
                )
              : ListView.builder(
                  itemCount: channels.length,
                  itemExtent: 60,
                  itemBuilder: (context, i) => _ChannelTile(
                    channel: channels[i],
                    library: library,
                    selected: channels[i].key == current,
                    onTap: () => playback.play(channels[i]),
                  ),
                ),
        ),
      ],
    );
  }
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile({
    required this.channel,
    required this.library,
    required this.selected,
    required this.onTap,
  });

  final ChannelNode channel;
  final LibraryController library;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = library.nowNext(channel.primary)?.now;
    final logo = channel.primary.entry.attribute('tvg-logo');
    return ListTile(
      selected: selected,
      onTap: onTap,
      leading: ChannelLogo(url: logo, name: channel.name),
      title: Text(channel.name, overflow: TextOverflow.ellipsis),
      subtitle: now == null
          ? null
          : Text(now.title, overflow: TextOverflow.ellipsis),
      trailing: channel.isFlat
          ? null
          : Tooltip(
              message: '${channel.variants.length} varianti',
              child: Chip(
                label: Text('${channel.variants.length}'),
                visualDensity: VisualDensity.compact,
              ),
            ),
    );
  }
}

/// Logo del canale (`tvg-logo`) o, se manca o non si carica, le iniziali.
class ChannelLogo extends StatelessWidget {
  const ChannelLogo({super.key, required this.url, required this.name});

  final String? url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    final fallback = CircleAvatar(child: Text(initials));
    final u = url;
    if (u == null || !u.startsWith('http')) return fallback;
    return SizedBox.square(
      dimension: 40,
      child: Image.network(
        u,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
