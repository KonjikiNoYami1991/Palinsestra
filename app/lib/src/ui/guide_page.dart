// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:math' as math;

import 'package:epg_core/epg_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart' show ChannelIndex;
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import '../local_recorder.dart';
import '../playback.dart';
import '../reminders.dart';
import '../server_recorder.dart';
import 'context_menu.dart';
import 'drm_badge.dart';
import 'guide_search_page.dart';
import 'guides_dialog.dart';
import 'home_page.dart' show ChannelLogo;
import 'page_scaffold.dart';
import 'record_now.dart';
import 'record_section.dart';
import 'touch_scope.dart';
import 'tv_guide.dart';
import 'tv_scope.dart';
import 'source_badge.dart';

/// Opens the grid guide on the channels of the current view (group, favourites
/// list or search).
Future<void> showGuide(
  BuildContext context, {
  required LibraryController library,
  required PlaybackController playback,
  Reminders? reminders,
  WidgetBuilder? video,
  LocalRecorder? recorder,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => GuidePage(
      library: library,
      playback: playback,
      reminders: reminders,
      video: video,
      recorder: recorder,
    ),
  ),
);

/// EPG grid guide: one channel per row, time horizontally.
///
/// It scrolls vertically like a list and horizontally by dragging, Shift+wheel,
/// trackpad, ←/→ arrows or the buttons; `Home` goes back to now, `Esc` or `G`
/// close it. Click on a programme: details and "Watch"; click on the channel:
/// tunes to it.
class GuidePage extends StatefulWidget {
  const GuidePage({
    super.key,
    required this.library,
    required this.playback,
    this.reminders,
    this.video,
    this.recorder,
    this.clock = DateTime.now,
  });

  /// Video of the channel being watched, shown in a frame while browsing the
  /// guide (without it: no frame).
  final WidgetBuilder? video;

  final LibraryController library;
  final PlaybackController playback;

  /// Recording on this computer (without it: only from servers).
  final LocalRecorder? recorder;

  /// Programme reminders (without them: no "Reminder" button).
  final Reminders? reminders;
  final DateTime Function() clock;

  /// Time scale: pixels per minute.
  static const pxPerMinute = 5.0;
  static const rowHeight = 56.0;
  static const touchRowHeight = 72.0;
  static const channelWidth = 210.0;

  /// How far back and forward one can go from now.
  static const past = Duration(hours: 6);
  static const future = Duration(days: 7);

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> with TouchRows {
  late final DateTime _origin;
  late double _offset;
  double _gridWidth = 0;
  Timer? _tick;
  late final ScrollController _vertical;

  @override
  double get mouseRow =>
      _phone ? GuidePage.touchRowHeight : GuidePage.rowHeight;
  @override
  double get touchRow => GuidePage.touchRowHeight;
  @override
  ScrollController get rows => _vertical;

  LibraryController get lib => widget.library;

  @override
  void initState() {
    super.initState();
    final now = widget.clock();
    _origin = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
    ).subtract(GuidePage.past);
    _offset = _x(now.subtract(const Duration(minutes: 30)));
    // The "now" line moves by itself.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  bool _placed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_placed) return;
    _placed = true;
    final playing = widget.playback.channel?.key;
    final index = playing == null
        ? -1
        : lib.visibleChannels.indexWhere((c) => c.key == playing);
    // The height of the rows is only known now.
    _vertical = ScrollController(
      initialScrollOffset: math.max(0, (index - 2) * row),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    _vertical.dispose();
    super.dispose();
  }

  double _x(DateTime t) =>
      t.difference(_origin).inSeconds / 60 * GuidePage.pxPerMinute;

  DateTime _timeAt(double x) =>
      _origin.add(Duration(seconds: (x / GuidePage.pxPerMinute * 60).round()));

  double get _maxOffset => math.max(
    0,
    (GuidePage.past + GuidePage.future).inMinutes * GuidePage.pxPerMinute -
        _gridWidth,
  );

  void _scrollBy(double dx) =>
      setState(() => _offset = (_offset + dx).clamp(0, _maxOffset));

  void _scrollTime(Duration d) =>
      _scrollBy(d.inMinutes * GuidePage.pxPerMinute);

  void _goNow() => setState(
    () =>
        _offset = _x(widget.clock().subtract(const Duration(minutes: 30)))
            .clamp(0, _maxOffset),
  );

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final horizontal =
        e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs() ||
        HardwareKeyboard.instance.isShiftPressed;
    if (!horizontal) return; // the wheel alone scrolls the channels
    GestureBinding.instance.pointerSignalResolver.register(e, (event) {
      final s = (event as PointerScrollEvent).scrollDelta;
      _scrollBy(s.dx.abs() > s.dy.abs() ? s.dx : s.dy);
    });
  }

  void _watch(ChannelNode channel) => unawaited(_leave(_playing(channel)));

  VoidCallback _playing(ChannelNode channel) =>
      () => unawaited(widget.playback.play(channel));

  /// The guide closes first: [watch] may open the PIN question, and that must
  /// not be what gets closed.
  Future<void> _leave(VoidCallback watch) async {
    await Navigator.of(context).maybePop();
    watch();
  }

  String get _title {
    if (lib.favoriteListId case final id?) {
      final list = lib.favoriteLists.where((l) => l.id == id).firstOrNull;
      return list?.name ?? tr('Favourites', 'Preferiti');
    }
    final path = lib.groupPath;
    final base = path.isEmpty
        ? tr('All channels', 'Tutti i canali')
        : [...path, if (lib.showsEverything) tr('All', 'Tutti')].join(' › ');
    return lib.query.isEmpty ? base : '$base · "${lib.query}"';
  }

  /// Searches the whole guide; the result's card is the usual one.
  Future<void> _search() async {
    final watch = await Navigator.of(context).push<VoidCallback>(
      MaterialPageRoute(
        builder: (_) => GuideSearchPage(
          library: lib,
          clock: widget.clock,
          index: () =>
              widget.recorder?.index ??
              switch (lib.library) {
                final l? => ChannelIndex.of(l),
                null => ChannelIndex.empty,
              },
          onProgramme: (f) => _showProgramme(
            f.channel.node,
            // With the channel's times (`tvg-shift`).
            EpgProgramme(
              channelId: f.programme.channelId,
              start: f.start,
              stop: f.stop,
              titles: f.programme.titles,
              subTitles: f.programme.subTitles,
              descriptions: f.programme.descriptions,
              categories: f.programme.categories,
              episodeNums: f.programme.episodeNums,
              icons: f.programme.icons,
              ratings: f.programme.ratings,
              extra: f.programme.extra,
            ),
          ),
        ),
      ),
    );
    if (watch != null && mounted) await _leave(watch);
  }

  /// From the grid: watching was chosen, the guide closes.
  Future<void> _openProgramme(ChannelNode channel, EpgProgramme p) async {
    final watch = await _showProgramme(channel, p);
    if (watch != null && mounted) await _leave(watch);
  }

  /// ←/→ arrows: with the focus on a grid cell they move to the adjacent
  /// programme (shifting the time if it is out of view, as with the remote
  /// control); otherwise they scroll the time by half an hour.
  void _arrow(TraversalDirection direction, Duration step) {
    final focus = FocusManager.instance.primaryFocus;
    final inGrid =
        focus?.context?.findAncestorWidgetOfExactType<_GuideRow>() != null;
    if (focus == null || !inGrid) {
      _scrollTime(step);
      return;
    }
    if (focus.focusInDirection(direction)) return;
    _scrollTime(step);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focus.context?.mounted ?? false) focus.focusInDirection(direction);
    });
  }

  /// Phone: narrow channel column and buttons gathered in a menu.
  bool get _phone => MediaQuery.sizeOf(context).width < 600;

  double get _channelWidth => _phone ? 104 : GuidePage.channelWidth;

  void _openGuides() => showGuidesDialog(context, lib);

  List<Widget> _phoneActions() => [
    TextButton(onPressed: _goNow, child: Text(tr('Now', 'Adesso'))),
    IconButton(
      key: const Key('open-guide-search'),
      tooltip: tr('Search a programme', 'Cerca una trasmissione'),
      onPressed: _search,
      icon: const Icon(Icons.search),
    ),
    PopupMenuButton<VoidCallback>(
      key: const Key('guide-more'),
      tooltip: tr('More', 'Altro'),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _tonight,
          child: Text(tr('In the evening, at 21:00', 'La sera, alle 21')),
        ),
        PopupMenuItem(
          value: () => _scrollTime(const Duration(days: 1)),
          child: Text(tr('Next day', 'Giorno dopo')),
        ),
        PopupMenuItem(
          value: () => _scrollTime(const Duration(days: -1)),
          child: Text(tr('Previous day', 'Giorno prima')),
        ),
        PopupMenuItem(
          value: _openGuides,
          child: Text(
            tr('TV guides: add or remove', 'Guide TV: aggiungi o togli'),
          ),
        ),
      ],
    ),
  ];

  /// 9 pm of the day being viewed.
  void _tonight() {
    final day = _timeAt(_offset).toLocal();
    setState(
      () =>
          _offset = _x(DateTime(day.year, day.month, day.day, 21))
              .clamp(0, _maxOffset),
    );
  }

  @override
  Widget build(BuildContext context) => TvScope.of(context)
      ? TvGuide(
          library: lib,
          playback: widget.playback,
          title: _title,
          programmes: _programmesOf,
          onWatch: _watch,
          onProgramme: _openProgramme,
          onSearch: _search,
          onGuides: _openGuides,
          video: widget.video,
          clock: widget.clock,
        )
      : _page(context);

  Widget _page(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          _arrow(TraversalDirection.left, const Duration(minutes: -30)),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          _arrow(TraversalDirection.right, const Duration(minutes: 30)),
      const SingleActivator(LogicalKeyboardKey.home): _goNow,
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): _search,
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
      const SingleActivator(LogicalKeyboardKey.keyG): () =>
          Navigator.of(context).maybePop(),
    },
    child: Focus(
      autofocus: true,
      // Only to receive the keys: the arrows must not end up here.
      skipTraversal: true,
      child: PageScaffold(
        appBar: AppBar(
          title: Text(
            tr('Guide · $_title', 'Guida · $_title'),
            overflow: TextOverflow.ellipsis,
          ),
          actions: _phone
              ? _phoneActions()
              : [
                  IconButton(
                    tooltip: tr('Back 2 hours', 'Indietro di 2 ore'),
                    onPressed: () => _scrollTime(const Duration(hours: -2)),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  TextButton(
                    onPressed: _goNow,
                    child: Text(tr('Now', 'Adesso')),
                  ),
                  IconButton(
                    tooltip: tr('Forward 2 hours', 'Avanti di 2 ore'),
                    onPressed: () => _scrollTime(const Duration(hours: 2)),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  IconButton(
                    tooltip: tr('Next day', 'Giorno dopo'),
                    onPressed: () => _scrollTime(const Duration(days: 1)),
                    icon: const Icon(Icons.keyboard_double_arrow_right),
                  ),
                  IconButton(
                    key: const Key('open-guide-search'),
                    tooltip: tr(
                      'Search a programme (Ctrl+F)',
                      'Cerca una trasmissione (Ctrl+F)',
                    ),
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                  ),
                  IconButton(
                    tooltip: tr(
                      'TV guides: add or remove',
                      'Guide TV: aggiungi o togli',
                    ),
                    onPressed: _openGuides,
                    icon: const Icon(Icons.playlist_add),
                  ),
                  const SizedBox(width: 8),
                ],
        ),
        body: LayoutBuilder(
          builder: (context, box) {
            _gridWidth = math.max(0, box.maxWidth - _channelWidth);
            _offset = _offset.clamp(0, _maxOffset);
            return Stack(
              children: [
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([lib, lib.guide]),
                    builder: (context, _) => _grid(context),
                  ),
                ),
                if (widget.video case final video?)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: _PictureInGuide(
                      playback: widget.playback,
                      video: video,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _grid(BuildContext context) {
    final channels = lib.visibleChannels;
    final from = _timeAt(_offset), to = _timeAt(_offset + _gridWidth);
    final nowX = _x(widget.clock()) - _offset;
    return Column(
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              SizedBox(
                width: _channelWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    formatDay(from),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ),
              Expanded(
                child: _Ruler(
                  from: from,
                  to: to,
                  x: (t) => _x(t) - _offset,
                  nowX: nowX,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: channels.isEmpty
              ? Center(child: Text(tr('No channels', 'Nessun canale')))
              : Listener(
                  onPointerSignal: _onPointerSignal,
                  onPointerPanZoomUpdate: (e) {
                    if (e.localPanDelta.dx.abs() > e.localPanDelta.dy.abs()) {
                      _scrollBy(-e.localPanDelta.dx);
                    }
                  },
                  child: GestureDetector(
                    onHorizontalDragUpdate: (d) => _scrollBy(-d.delta.dx),
                    child: ListView.builder(
                      controller: _vertical,
                      itemCount: channels.length,
                      itemExtent: row,
                      itemBuilder: (context, i) => _GuideRow(
                        channel: channels[i],
                        programmes: _programmesOf(channels[i], from, to),
                        playing:
                            channels[i].key == widget.playback.channel?.key,
                        now: widget.clock(),
                        x: (t) => _x(t) - _offset,
                        nowX: nowX,
                        width: _gridWidth,
                        channelWidth: _channelWidth,
                        onChannel: () => _watch(channels[i]),
                        onProgramme: (p) => _openProgramme(channels[i], p),
                        channelMenu: () => _channelMenu(channels[i]),
                        programmeMenu: (p) => _programmeMenu(channels[i], p),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  /// `null` = on its way; empty list = no guide for the channel.
  List<EpgProgramme>? _programmesOf(ChannelNode c, DateTime from, DateTime to) {
    final key = epgKeyOf(c.primary);
    if (key == null) return const [];
    return lib.guide.programmes(key, from, to);
  }

  /// The channel's programmes in the next 7 days (for series).
  List<EpgProgramme>? _upcomingOf(ChannelNode c, DateTime now) =>
      _programmesOf(c, now, now.add(const Duration(days: 7)));

  ContextItems _channelMenu(ChannelNode c) => [
    contextItem(tr('Watch ${c.name}', 'Guarda ${c.name}'), () => _watch(c)),
    contextItem(
      lib.listsContaining(c.key).isEmpty
          ? tr('Add to the favourites', 'Aggiungi ai preferiti')
          : tr('Remove from the favourites', 'Togli dai preferiti'),
      () => unawaited(lib.toggleFavorite(c)),
    ),
  ];

  /// The card's choices, without opening it.
  ContextItems _programmeMenu(ChannelNode channel, EpgProgramme p) {
    final now = widget.clock();
    final stop = p.stop;
    final live = !p.start.isAfter(now) && (stop == null || stop.isAfter(now));
    final archive = PlaybackController.replayVariant(channel);
    final reminders = widget.reminders;
    return [
      contextItem(
        live
            ? tr('Watch now', 'Guarda ora')
            : tr('Watch the channel', 'Guarda il canale'),
        () => _watch(channel),
      ),
      if (stop != null &&
          archive != null &&
          canReplay(archive.$2, p.start, now: now))
        contextItem(
          live
              ? tr('Watch from the start', 'Guarda dall\'inizio')
              : tr('Watch again', 'Rivedi'),
          () async {
            final on = await widget.playback.playReplay(
              channel,
              title: p.title,
              start: p.start,
              end: stop,
              now: now,
            );
            if (on && mounted) await Navigator.of(context).maybePop();
          },
        ),
      if (reminders != null && p.start.isAfter(now))
        contextItem(
          reminders.has(channel.key.value, p.start)
              ? tr('Remove reminder', 'Togli promemoria')
              : tr('Reminder', 'Promemoria'),
          () {
            final reminder = Reminder(
              channelKey: channel.key.value,
              channelName: channel.name,
              title: p.title,
              start: p.start,
              stop: p.stop,
            );
            reminders.has(channel.key.value, p.start)
                ? reminders.remove(reminder)
                : reminders.add(reminder);
          },
        ),
      contextItem(
        programmeEnd(p).isAfter(now) &&
                (ServerRecorder.channelOf(channel) != null ||
                    (widget.recorder?.canRecord(channel) ?? false))
            ? tr('Details and recording…', 'Dettagli e registrazione…')
            : tr('Details…', 'Dettagli…'),
        () => unawaited(_openProgramme(channel, p)),
      ),
    ];
  }

  /// A programme's card. If watching was chosen: what to do once the guide is
  /// closed.
  Future<VoidCallback?> _showProgramme(
    ChannelNode channel,
    EpgProgramme p,
  ) async {
    final now = widget.clock();
    final stop = p.stop;
    final live = !p.start.isAfter(now) && (stop == null || stop.isAfter(now));
    final recordable = programmeEnd(p).isAfter(now);
    final archive = PlaybackController.replayVariant(channel);
    final replay =
        stop != null &&
        archive != null &&
        canReplay(archive.$2, p.start, now: now);
    final watch = await showDialog<_GuideChoice>(
      context: context,
      builder: (context) {
        final t = Theme.of(context).textTheme;
        final sub = p.subTitles.firstOrNull?.value;
        final desc = p.descriptions.firstOrNull?.value;
        final cats = [for (final c in p.categories) c.value];
        return AlertDialog(
          title: Text(
            p.title.isEmpty ? tr('(untitled)', '(senza titolo)') : p.title,
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${channel.name} · ${formatDay(p.start)}, '
                    '${formatSpan(p.start, stop)}',
                    style: t.bodySmall,
                  ),
                  if (sub != null && sub.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(sub, style: t.titleSmall),
                  ],
                  if (desc != null && desc.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(desc),
                  ],
                  if (cats.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in cats)
                          Chip(
                            label: Text(c),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                  if (ServerRecorder.channelOf(channel) case final target?
                      when recordable)
                    RecordSection(
                      recorder: ServerRecorder(lib.backend),
                      target: target,
                      programme: p,
                      clock: widget.clock,
                      // As for watching: a blocked channel asks for the PIN.
                      allowed: () async =>
                          widget.playback.channel?.key == channel.key ||
                          (await widget.playback.gate?.call(channel) ?? true),
                    )
                  else if (widget.recorder case final r?
                      when recordable && r.canRecord(channel))
                    LocalRecordSection(
                      recorder: r,
                      channel: channel,
                      programme: p,
                      clock: widget.clock,
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Close', 'Chiudi')),
            ),
            if (widget.reminders case final r?
                when p.title.trim().isNotEmpty &&
                    (stop == null || stop.isAfter(now)))
              ListenableBuilder(
                listenable: r,
                builder: (context, _) {
                  final on = r.hasSeries(channel.key.value, p.title);
                  final series = ReminderSeries(
                    channelKey: channel.key.value,
                    channelName: channel.name,
                    title: p.title,
                  );
                  return OutlinedButton.icon(
                    key: const Key('guide-series'),
                    onPressed: () {
                      if (on) {
                        r.removeSeries(series);
                        return;
                      }
                      r.addSeries(series);
                      final list = _upcomingOf(channel, now);
                      r.fillSeries(series, [
                        for (final x in list ?? const <EpgProgramme>[])
                          (title: x.title, start: x.start, stop: x.stop),
                      ]);
                    },
                    icon: Icon(on ? Icons.event_busy : Icons.event_repeat),
                    label: Text(
                      on
                          ? tr('Remove the episodes', 'Togli le puntate')
                          : tr('All episodes', 'Tutte le puntate'),
                    ),
                  );
                },
              ),
            if (widget.reminders case final r? when p.start.isAfter(now))
              ListenableBuilder(
                listenable: r,
                builder: (context, _) {
                  final on = r.has(channel.key.value, p.start);
                  final reminder = Reminder(
                    channelKey: channel.key.value,
                    channelName: channel.name,
                    title: p.title,
                    start: p.start,
                    stop: p.stop,
                  );
                  return OutlinedButton.icon(
                    key: const Key('guide-reminder'),
                    onPressed: () => on ? r.remove(reminder) : r.add(reminder),
                    icon: Icon(
                      on
                          ? Icons.notifications_active
                          : Icons.notifications_none,
                    ),
                    label: Text(
                      on
                          ? tr('Remove reminder', 'Togli promemoria')
                          : tr('Reminder', 'Promemoria'),
                    ),
                  );
                },
              ),
            if (replay)
              OutlinedButton.icon(
                key: const Key('guide-replay'),
                onPressed: () => Navigator.pop(context, _GuideChoice.replay),
                icon: const Icon(Icons.replay),
                label: Text(
                  live
                      ? tr('From the start', 'Dall\'inizio')
                      : tr('Watch again', 'Rivedi'),
                ),
              ),
            FilledButton.icon(
              autofocus: TvScope.of(context),
              onPressed: () => Navigator.pop(context, _GuideChoice.live),
              icon: const Icon(Icons.play_arrow),
              label: Text(
                live
                    ? tr('Watch now', 'Guarda ora')
                    : tr('Watch the channel', 'Guarda il canale'),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted) return null;
    switch (watch) {
      case _GuideChoice.live:
        return _playing(channel);
      case _GuideChoice.replay:
        final on = await widget.playback.playReplay(
          channel,
          title: p.title,
          start: p.start,
          end: stop!,
          now: now,
        );
        return on ? () {} : null; // already being watched
      case null:
        return null;
    }
  }
}

/// Row of the guide: channel on the left, programmes on the right.
class _GuideRow extends StatelessWidget {
  const _GuideRow({
    required this.channel,
    required this.programmes,
    required this.playing,
    required this.now,
    required this.x,
    required this.nowX,
    required this.width,
    required this.channelWidth,
    required this.onChannel,
    required this.onProgramme,
    required this.channelMenu,
    required this.programmeMenu,
  });

  /// Right-click entries (and long press).
  final ContextItems Function() channelMenu;
  final ContextItems Function(EpgProgramme) programmeMenu;

  final ChannelNode channel;
  final List<EpgProgramme>? programmes;
  final bool playing;
  final DateTime now;
  final double Function(DateTime) x;
  final double nowX;
  final double width;
  final double channelWidth;
  final VoidCallback onChannel;
  final void Function(EpgProgramme) onProgramme;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = programmes;
    final narrow = channelWidth < GuidePage.channelWidth;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: channelWidth,
            child: ContextArea(
              longPress: true,
              items: channelMenu,
              child: Material(
                color: playing ? scheme.secondaryContainer : Colors.transparent,
                child: InkWell(
                  onTap: onChannel,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    // On phones the name goes under the logo: beside it, it
                    // would break.
                    child: Flex(
                      direction: narrow ? Axis.vertical : Axis.horizontal,
                      mainAxisAlignment: narrow
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        ChannelLogo(
                          urls: logosOf(channel.primary),
                          name: channel.name,
                        ),
                        if (narrow)
                          Flexible(
                            child: Text(
                              channel.name,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        if (narrow)
                          DrmBadge(channel.protection)
                        else ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              channel.name,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                          ),
                          DrmBadge(channel.protection),
                          SourceBadge.service(channel.primary),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ClipRect(
              child: Stack(
                children: [
                  if (list != null && list.isEmpty)
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text(
                            tr('No guide', 'Nessuna guida'),
                            style: TextStyle(color: scheme.outline),
                          ),
                        ),
                      ),
                    ),
                  for (final p in list ?? const <EpgProgramme>[])
                    ..._cell(context, p),
                  if (nowX >= 0 && nowX <= width)
                    Positioned(
                      left: nowX,
                      top: 0,
                      bottom: 0,
                      width: 2,
                      child: ColoredBox(color: scheme.error),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Iterable<Widget> _cell(BuildContext context, EpgProgramme p) sync* {
    final stop = p.stop ?? p.start.add(const Duration(minutes: 30));
    final x0 = x(p.start), x1 = x(stop);
    if (x1 <= 0 || x0 >= width) return;
    // The title stays readable even if the programme started before the left
    // edge.
    final left = math.max(x0, -1.0);
    final w = x1 - left;
    if (w < 2) return;
    final scheme = Theme.of(context).colorScheme;
    final live = !p.start.isAfter(now) && stop.isAfter(now);
    final past = !stop.isAfter(now);
    final t = Theme.of(context).textTheme;
    yield Positioned(
      key: ValueKey(p.start),
      left: left,
      width: w,
      top: 3,
      bottom: 3,
      child: Padding(
        padding: const EdgeInsets.only(right: 2),
        // The programme's state is not conveyed by colour alone.
        child: Semantics(
          hint: live
              ? tr('On air', 'In onda')
              : past
              ? tr('Already broadcast', 'Già trasmesso')
              : null,
          child: ContextArea(
            longPress: true,
            items: () => programmeMenu(p),
            child: Material(
              color: live
                  ? scheme.primaryContainer
                  : past
                  ? scheme.surfaceContainerLow
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(6),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => onProgramme(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: w < 28
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyMedium?.copyWith(
                                fontWeight: live ? FontWeight.w600 : null,
                                color: past ? scheme.outline : null,
                              ),
                            ),
                            // With enlarged text only the title remains: the time
                            // is in the ruler and in the card.
                            if (w > 70 &&
                                MediaQuery.textScalerOf(context).scale(36) <=
                                    42)
                              Text(
                                formatSpan(p.start, p.stop),
                                maxLines: 1,
                                style: t.bodySmall?.copyWith(
                                  color: scheme.outline,
                                ),
                              ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Time ruler (every half hour) with the "now" line.
class _Ruler extends StatelessWidget {
  const _Ruler({
    required this.from,
    required this.to,
    required this.x,
    required this.nowX,
  });

  final DateTime from;
  final DateTime to;
  final double Function(DateTime) x;
  final double nowX;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final local = from.toLocal();
    var t = DateTime(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute >= 30 ? 30 : 0,
    );
    final ticks = <DateTime>[];
    while (t.isBefore(to)) {
      ticks.add(t);
      t = t.add(const Duration(minutes: 30));
    }
    return ClipRect(
      child: Stack(
        children: [
          for (final tick in ticks)
            Positioned(
              left: x(tick),
              top: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.only(left: 4),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
                alignment: Alignment.centerLeft,
                child: Text(formatTime(tick)),
              ),
            ),
          if (nowX >= 0)
            Positioned(
              left: nowX,
              top: 0,
              bottom: 0,
              width: 2,
              child: ColoredBox(color: scheme.error),
            ),
        ],
      ),
    );
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "20:30" (local time).
String formatTime(DateTime t) {
  final l = t.toLocal();
  return '${_two(l.hour)}:${_two(l.minute)}';
}

/// "20:30–21:00" (or only the start if the end is missing).
String formatSpan(DateTime start, DateTime? stop) => stop == null
    ? formatTime(start)
    : '${formatTime(start)}–${formatTime(stop)}';

final _months = tr(
  'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec',
  'gen feb mar apr mag giu lug ago set ott nov dic',
).split(' ');

/// Short names of the days, from Monday.
final shortDays = tr(
  'Mon Tue Wed Thu Fri Sat Sun',
  'lun mar mer gio ven sab dom',
).split(' ');

/// "Fri 19 Dec" (local time).
String formatDay(DateTime t) {
  final l = t.toLocal();
  return '${shortDays[l.weekday - 1]} ${l.day} ${_months[l.month - 1]}';
}

/// Frame with the channel being watched above the guide: the video goes on
/// while browsing. It can be reduced to a button and reopened.
class _PictureInGuide extends StatefulWidget {
  const _PictureInGuide({required this.playback, required this.video});

  final PlaybackController playback;
  final WidgetBuilder video;

  @override
  State<_PictureInGuide> createState() => _PictureInGuideState();
}

class _PictureInGuideState extends State<_PictureInGuide> {
  bool _open = true;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.playback,
    builder: (context, _) {
      final channel = widget.playback.channel;
      if (channel == null) return const SizedBox.shrink();
      if (!_open) {
        return FloatingActionButton.small(
          key: const Key('pip-open'),
          tooltip: tr(
            'Show the video (${channel.name})',
            'Mostra il video (${channel.name})',
          ),
          onPressed: () => setState(() => _open = true),
          child: const Icon(Icons.picture_in_picture_alt),
        );
      }
      return Material(
        key: const Key('pip'),
        elevation: 8,
        color: Colors.black,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          // On a phone it would cover half the guide.
          width: MediaQuery.sizeOf(context).width < 600 ? 180 : 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ExcludeSemantics(child: widget.video(context)),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        channel.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Shrink the video', 'Riduci il video'),
                      color: Colors.white,
                      onPressed: () => setState(() => _open = false),
                      icon: const Icon(Icons.close_fullscreen),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Choice in a programme's card.
enum _GuideChoice { live, replay }
