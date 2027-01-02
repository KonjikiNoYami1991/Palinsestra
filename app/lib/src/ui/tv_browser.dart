// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math' as math;

import 'package:epg_core/epg_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import '../playback.dart';
import 'channel_numbers.dart';
import 'guide_page.dart' show formatSpan;
import 'home_page.dart' show ChannelLogo;
import 'drm_badge.dart';
import 'tv_scope.dart';
import 'source_badge.dart';

/// List over the video, for the remote control: groups on the left, channels in
/// the middle, and on the right what the highlighted channel is showing.
///
/// It only draws the visible rows, and the highlight is a number and not the
/// focus: it scrolls quickly even with tens of thousands of channels.
class TvBrowser extends StatefulWidget {
  const TvBrowser({
    super.key,
    required this.library,
    required this.playback,
    required this.locked,
    required this.onWatch,
    required this.onChannelMenu,
    required this.onGroupMenu,
    required this.onMenu,
    this.onManage,
    required this.onSearch,
    required this.onClose,
  });

  final LibraryController library;
  final PlaybackController playback;

  /// The channel asks for the PIN: no programme in clear.
  final bool Function(ChannelNode) locked;
  final ValueChanged<ChannelNode> onWatch;

  /// Options, to show near the given point.
  final void Function(ChannelNode channel, Offset at) onChannelMenu;
  final void Function(GroupNode group, Offset at) onGroupMenu;

  /// Quick menu: it is also there as an entry, for remote controls without ☰.
  final VoidCallback onMenu;

  /// Playlists, groups, numbers and VPN (`null` where not possible).
  final VoidCallback? onManage;
  final VoidCallback onSearch;

  /// Back to the video (`null` = nothing is being watched).
  final VoidCallback? onClose;

  @override
  State<TvBrowser> createState() => TvBrowserState();
}

enum _Kind { menu, manage, search, clear, all, favorites, everything, group }

class _Entry {
  const _Entry(
    this.kind,
    this.label, {
    this.icon,
    this.count,
    this.depth = 0,
    this.group,
    this.list,
  });

  final _Kind kind;
  final String label;
  final IconData? icon;
  final int? count;
  final int depth;
  final GroupNode? group;
  final int? list;

  /// Shows channels (the other entries are commands).
  bool get opens =>
      kind == _Kind.all ||
      kind == _Kind.favorites ||
      kind == _Kind.everything ||
      kind == _Kind.group;
}

class TvBrowserState extends State<TvBrowser> {
  static const _rowHeight = 54.0;

  LibraryController get lib => widget.library;

  late List<_Entry> _groups;
  late List<ChannelNode> _channels;
  bool _onGroups = false;
  int _group = 0;
  int _channel = 0;

  /// The highlighted group opens a moment later, not at every step.
  Timer? _open;

  /// Group open on arrival: it goes back there if nothing is chosen.
  late final List<String> _oldPath = lib.groupPath;
  late final int? _oldList = lib.favoriteListId;
  late final bool _oldEverything = lib.showsEverything;
  bool _chosen = false;

  /// Something has already been pressed.
  bool _moved = false;

  @override
  void initState() {
    super.initState();
    _oldPath;
    _oldList;
    _oldEverything;
    _read();
    _channel = _playingIndex();
    if (_channels.isEmpty) _onGroups = true;
    lib.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) focus();
    });
  }

  @override
  void dispose() {
    _open?.cancel();
    lib.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  int _playingIndex() {
    final key = widget.playback.channel?.key ?? widget.playback.previous?.key;
    final i = _channels.indexWhere((c) => c.key == key);
    return i < 0 ? 0 : i;
  }

  void _read() {
    _channels = lib.visibleChannels;
    Iterable<_Entry> tree(GroupNode g, int depth) sync* {
      yield _Entry(
        _Kind.group,
        g.name,
        depth: depth,
        // Collapsed or expanded: changed from the options (OK held down).
        icon: lib.subgroups(g).isEmpty
            ? null
            : lib.isClosed(g)
            ? Icons.chevron_right
            : Icons.expand_more,
        count: g.allChannels.length,
        group: g,
      );
      final subs = lib.subgroups(g);
      final closed = lib.isClosed(g);
      if (closed) return;
      if (g.unit != null) {
        yield _Entry(
          _Kind.everything,
          tr('All', 'Tutti'),
          depth: depth + 1,
          icon: Icons.format_list_numbered,
          count: lib.everythingOf(g).length,
          group: g,
        );
      }
      for (final s in subs) {
        yield* tree(s, depth + 1);
      }
    }

    _groups = [
      _Entry(_Kind.menu, tr('Menu', 'Menù'), icon: Icons.menu),
      if (widget.onManage != null)
        _Entry(_Kind.manage, tr('Manage', 'Gestisci'), icon: Icons.tune),
      _Entry(
        _Kind.search,
        lib.query.isEmpty
            ? tr('Search a channel', 'Cerca un canale')
            : tr('Search: ${lib.query}', 'Cerca: ${lib.query}'),
        icon: Icons.search,
      ),
      if (lib.query.isNotEmpty)
        _Entry(
          _Kind.clear,
          tr('Clear the search', 'Togli la ricerca'),
          icon: Icons.close,
        ),
      _Entry(_Kind.all, tr('All channels', 'Tutti i canali'), icon: Icons.apps),
      for (final l in lib.favoriteLists)
        _Entry(
          _Kind.favorites,
          l.name,
          icon: Icons.star,
          count: lib.favoritesOf(l.id).length,
          list: l.id,
        ),
      for (final g in lib.topGroups) ...tree(g, 0),
    ];
    final open = _groups.indexWhere(
      (e) => switch (e.kind) {
        _Kind.all => lib.favoriteListId == null && lib.groupPath.isEmpty,
        _Kind.favorites => e.list == lib.favoriteListId,
        _Kind.everything => lib.isEverythingOf(e.group!),
        _Kind.group => lib.isShownAsSelected(e.group!),
        _ => false,
      },
    );
    // On a command (Menu, Search) it stays where it is.
    if (_group >= _groups.length || !_onGroups || _groups[_group].opens) {
      _group = open < 0 ? 0 : open;
    }
  }

  void _changed() {
    if (!mounted) return;
    final key = _channels.elementAtOrNull(_channel)?.key;
    final wasEmpty = _channels.isEmpty;
    setState(() {
      _read();
      // The lists have just arrived: start from the channels.
      if (wasEmpty && _channels.isNotEmpty && !_moved) _onGroups = false;
      final i = _channels.indexWhere((c) => c.key == key);
      _channel = i < 0 ? _playingIndex() : i;
    });
  }

  void _openGroup() {
    _open?.cancel();
    final e = _groups[_group];
    switch (e.kind) {
      case _Kind.all:
        lib.selectGroup(const []);
      case _Kind.favorites:
        lib.selectFavorites(e.list!);
      case _Kind.everything:
        lib.selectEverything(e.group!);
      case _Kind.group:
        lib.selectGroup(e.group!.path);
      default:
    }
  }

  /// Repeats of the arrow held down: it goes faster and faster, because lists
  /// can have tens of thousands of rows (same steps as the LG TV).
  int _held = 0;
  int _faster(int count) => _held < 12
      ? 1
      : _held < 40
      ? 3
      : math.max(8, (count / 300).round());

  void _move(int delta) => setState(() {
    delta *= _faster(_onGroups ? _groups.length : _channels.length);
    if (!_onGroups) {
      if (_channels.isEmpty) return;
      // One step at a time it goes round; by pages or held down it stops at the
      // end.
      _channel = delta.abs() == 1 && _held == 0
          ? (_channel + delta) % _channels.length
          : (_channel + delta).clamp(0, _channels.length - 1);
      return;
    }
    _group = (_group + delta).clamp(0, _groups.length - 1);
    _open?.cancel();
    if (_groups[_group].opens) {
      _open = Timer(const Duration(milliseconds: 250), _openGroup);
    }
  });

  bool _onKey(LogicalKeyboardKey k) {
    _held = 0;
    return _key(k);
  }

  bool _onKeyRepeat(LogicalKeyboardKey k) {
    _held++;
    return _key(k);
  }

  bool _key(LogicalKeyboardKey k) {
    _moved = true;
    switch (k) {
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.channelUp || LogicalKeyboardKey.pageUp:
        _move(-_page);
      case LogicalKeyboardKey.channelDown || LogicalKeyboardKey.pageDown:
        _move(_page);
      case LogicalKeyboardKey.arrowLeft:
        setState(() => _onGroups = true);
      case LogicalKeyboardKey.arrowRight:
        if (_onGroups) {
          _enterChannels();
        } else {
          _options();
        }
      case LogicalKeyboardKey.mediaPlay || LogicalKeyboardKey.mediaPlayPause:
        if (_onGroups || _channels.isEmpty) return false;
        _ok();
      default:
        return false;
    }
    return true;
  }

  void _enterChannels() {
    if (!_groups[_group].opens) return;
    if (_open?.isActive ?? false) _openGroup();
    if (_channels.isNotEmpty) setState(() => _onGroups = false);
  }

  void _ok() {
    if (!_onGroups) {
      if (_channels.elementAtOrNull(_channel) case final c?) {
        _chosen = true;
        widget.onWatch(c);
      }
      return;
    }
    switch (_groups[_group].kind) {
      case _Kind.menu:
        widget.onMenu();
      case _Kind.manage:
        widget.onManage!();
      case _Kind.search:
        widget.onSearch();
      case _Kind.clear:
        lib.search('');
      default:
        _openGroup();
        _enterChannels();
    }
  }

  /// OK held down, ☰ or →: what can be done with the entry.
  void _options() {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(
      Offset(_onGroups ? 200 : 480, box.size.height / 3),
    );
    if (!_onGroups) {
      if (_channels.elementAtOrNull(_channel) case final c?) {
        widget.onChannelMenu(c, at);
      }
    } else if (_groups[_group].group case final g?) {
      widget.onGroupMenu(g, at);
    } else {
      widget.onMenu();
    }
  }

  /// Back: true if there was something to close.
  bool back() {
    final close = widget.onClose;
    if (close == null) return false;
    _open?.cancel();
    // Just a look: the channels beside stay those from before.
    if (!_chosen) {
      switch (_oldList) {
        case final id?:
          lib.selectFavorites(id);
        case null:
          final old = _oldPath.isEmpty ? null : lib.library?.group(_oldPath);
          if (_oldEverything && old != null) {
            lib.selectEverything(old);
          } else {
            lib.selectGroup(_oldPath);
          }
      }
    }
    close();
    return true;
  }

  /// After a search: straight to the results.
  void showChannels() {
    if (_channels.isNotEmpty) setState(() => _onGroups = false);
  }

  final _focus = FocusNode(
    debugLabel: tr('List of channels', 'Elenco dei canali'),
  );
  void focus() => _focus.requestFocus();

  int _page = 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final channel = _channels.elementAtOrNull(_channel);
    // On a narrow screen there is only room for the list.
    final size = MediaQuery.sizeOf(context).width;
    final wide = size >= 800;
    return RemoteTarget(
      key: const Key('tv-browser'),
      focusNode: _focus,
      autofocus: true,
      onKey: _onKey,
      onKeyRepeat: _onKeyRepeat,
      onTap: _ok,
      onLongPress: _options,
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              // Almost opaque: readable over any video.
              color: scheme.surface.withValues(alpha: 0.95),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  TvScope.margin.left,
                  TvScope.margin.top,
                  12,
                  TvScope.margin.bottom,
                ),
                child: SizedBox(
                  width: wide ? 580 : size - TvScope.margin.left - 12,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: wide ? 200 : size * 0.32,
                        child: _rows(
                          count: _groups.length,
                          selected: _group,
                          active: _onGroups,
                          onWheel: (d) {
                            _held = 0;
                            _onGroups = true;
                            _move(d);
                          },
                          onTap: (i) {
                            setState(() {
                              _onGroups = true;
                              _group = i;
                            });
                            _ok();
                          },
                          row: (i, color) => _groupRow(t, _groups[i], color),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _channels.isEmpty
                            ? Center(
                                child: Text(
                                  lib.loading
                                      ? tr('Loading…', 'Caricamento…')
                                      : lib.failures.isNotEmpty
                                      ? [
                                          for (final (s, why) in lib.failures)
                                            '${s.name}: $why',
                                        ].join('\n')
                                      : lib.query.isEmpty
                                      ? tr(
                                          'No channels here',
                                          'Nessun canale qui',
                                        )
                                      : tr(
                                          'No channels found',
                                          'Nessun canale trovato',
                                        ),
                                ),
                              )
                            : _rows(
                                count: _channels.length,
                                selected: _channel,
                                active: !_onGroups,
                                onWheel: (d) {
                                  _held = 0;
                                  _onGroups = false;
                                  _move(d);
                                },
                                onTap: (i) {
                                  setState(() {
                                    _onGroups = false;
                                    _channel = i;
                                  });
                                  _ok();
                                },
                                row: (i, color) =>
                                    _channelRow(t, _channels[i], color),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (wide)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    TvScope.margin.top,
                    TvScope.margin.right,
                    TvScope.margin.bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const _Plate(child: TvClock()),
                      const Spacer(),
                      if (channel != null && !widget.locked(channel))
                        _Plate(child: _details(t, channel)),
                      if (widget.onManage != null &&
                          lib.query.isEmpty &&
                          lib.everythingOrder != null &&
                          lib.everythingOrder != AllOrder.lcn) ...[
                        const SizedBox(height: 8),
                        _Plate(
                          child: Text(
                            tr(
                              'For the TV order (LCN): Manage, the playlist, then Country and region',
                              'Per l\'ordine della TV (LCN): Gestisci, la '
                                  'playlist, poi Paese e regione',
                            ),
                            style: t.bodySmall,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      _Plate(
                        child: Text(
                          _onGroups
                              ? tr(
                                  'OK or →  channels${widget.onClose == null ? '' : '  ·  Indietro  video'}',
                                  'OK o →  canali'
                                      '${widget.onClose == null ? '' : '  ·  Indietro  video'}',
                                )
                              : tr(
                                  'OK  watch  ·  hold OK  options  ·  ←  groups',
                                  'OK  guarda  ·  tieni premuto OK  opzioni  ·  '
                                      '←  gruppi',
                                ),
                          style: t.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rows({
    required int count,
    required int selected,
    required bool active,
    required ValueChanged<int> onWheel,
    required ValueChanged<int> onTap,
    required Widget Function(int i, Color color) row,
  }) => Listener(
    onPointerSignal: (e) {
      if (e is PointerScrollEvent) onWheel(e.scrollDelta.dy > 0 ? 3 : -3);
    },
    child: LayoutBuilder(
      builder: (context, box) {
        final rows = (box.maxHeight / _rowHeight).floor().clamp(1, 100);
        _page = rows - 1 < 1 ? 1 : rows - 1;
        final first = firstRow(selected: selected, count: count, rows: rows);
        final scheme = Theme.of(context).colorScheme;
        return Column(
          children: [
            for (var i = first; i < count && i < first + rows; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  child: Material(
                    key: i == selected && active
                        ? const Key('tv-selected')
                        : null,
                    color: i != selected
                        ? Colors.transparent
                        : active
                        ? scheme.primary
                        : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      canRequestFocus: false,
                      onTap: () => onTap(i),
                      child: SizedBox(
                        height: _rowHeight - 4,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: row(
                            i,
                            i != selected
                                ? scheme.onSurface
                                : active
                                ? scheme.onPrimary
                                : scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _groupRow(TextTheme t, _Entry e, Color color) => Row(
    children: [
      SizedBox(width: e.depth * 12),
      if (e.icon case final icon?) ...[
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: Text(
          e.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodyLarge?.copyWith(color: color),
        ),
      ),
      if (e.count case final n?)
        Text('$n', style: t.bodySmall?.copyWith(color: color)),
    ],
  );

  Widget _channelRow(TextTheme t, ChannelNode c, Color color) {
    final locked = widget.locked(c);
    final now = locked ? null : lib.nowNext(c.primary)?.now;
    final number = lib.numberOf(c);
    return Row(
      children: [
        SizedBox(
          width: 38,
          child: number == null
              ? null
              : Text(
                  formatChannelNumber(number),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  style: t.bodySmall?.copyWith(color: color),
                ),
        ),
        const SizedBox(width: 8),
        ChannelLogo(urls: logosOf(c.primary), name: c.name),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyLarge?.copyWith(color: color, height: 1.2),
                    ),
                  ),
                  DrmBadge(c.protection, color: color),
                  SourceBadge.service(c.primary, color: color),
                  // Beside the video it is with the details: here it would take
                  // the room of the name.
                  if (MediaQuery.sizeOf(context).width < 800)
                    SourceBadge.playlist(c.primary, lib, color: color),
                ],
              ),
              if (now != null)
                Text(
                  now.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(color: color, height: 1.2),
                ),
              // With very large texts there is no room for it in the row.
              if (now != null &&
                  MediaQuery.textScalerOf(context).scale(1) < 1.3)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: TvProgress(now, height: 2, color: color),
                ),
            ],
          ),
        ),
        if (locked)
          Icon(
            Icons.lock,
            size: 18,
            color: color,
            semanticLabel: tr('Blocked', 'Bloccato'),
          ),
        if (c.geoBlocked)
          Icon(
            Icons.public_off,
            size: 18,
            color: color,
            semanticLabel: tr('Blocked by country', 'Bloccato per Paese'),
          ),
        if (lib.isFavorite(c.key))
          Icon(
            Icons.star,
            size: 18,
            color: color,
            semanticLabel: tr('In the favourites', 'Tra i preferiti'),
          ),
        if (widget.playback.channel?.key == c.key)
          Icon(
            Icons.play_arrow,
            size: 20,
            color: color,
            semanticLabel: tr('Now watching', 'In visione'),
          ),
      ],
    );
  }

  Widget _details(TextTheme t, ChannelNode c) {
    final epg = lib.nowNext(c.primary);
    final now = epg?.now, next = epg?.next;
    return Column(
      key: const Key('tv-details'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(c.name, style: t.titleMedium, maxLines: 1),
        if (c.protection.explanation case final why?)
          Text(why, style: t.bodySmall, maxLines: 2),
        if (SourceBadge.playlistOf(c.primary, lib) case final from?)
          Text(
            tr('From the playlist $from', 'Dalla playlist $from'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodySmall,
          ),
        if (now == null)
          Text(tr('No guide', 'Nessuna guida'), style: t.bodySmall)
        else ...[
          const SizedBox(height: 4),
          Text(
            '${formatSpan(now.start, now.stop)}  ${now.title}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium,
          ),
          const SizedBox(height: 6),
          TvProgress(now),
          if (now.descriptions.firstOrNull?.value case final d?
              when d.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                d,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall,
              ),
            ),
        ],
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr(
                'Next: ${formatSpan(next.start, next.stop)}  ${next.title}',
                'Dopo: ${formatSpan(next.start, next.stop)}  ${next.title}',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// How much of the programme on air has passed.
class TvProgress extends StatelessWidget {
  const TvProgress(
    this.programme, {
    super.key,
    this.now = DateTime.now,
    this.height = 4,
    this.color,
  });

  final EpgProgramme programme;
  final double height;

  /// Colour of the text beside it (`null` = the theme's).
  final Color? color;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final stop = programme.stop;
    if (stop == null) return const SizedBox.shrink();
    final total = stop.difference(programme.start).inSeconds;
    if (total <= 0) return const SizedBox.shrink();
    return LinearProgressIndicator(
      value: (now().difference(programme.start).inSeconds / total)
          .clamp(0, 1)
          .toDouble(),
      minHeight: height,
      color: color,
      backgroundColor: color?.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(2),
      semanticsLabel: tr(
        'Progress of the programme',
        'Avanzamento del programma',
      ),
    );
  }
}

/// Background for the text over the video.
class _Plate extends StatelessWidget {
  const _Plate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: child,
    ),
  );
}
