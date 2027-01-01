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

import '../key_bindings.dart';
import '../library_controller.dart';
import '../playback.dart';
import 'app_menu.dart';
import 'channel_numbers.dart';
import 'drm_badge.dart';
import 'guide_page.dart';
import 'home_page.dart' show ChannelLogo;
import 'tv_browser.dart' show TvProgress;
import 'tv_menu.dart';
import 'tv_scope.dart';
import 'source_badge.dart';

/// The guide seen from the couch: at the top the highlighted programme (and the
/// channel being watched, which goes on), below the grid.
///
/// ↑ ↓ change channel staying at the same time, ← → move to the adjacent
/// programme, OK watches what is on air or opens the card of anything else; OK
/// held down or ☰ opens the options. CH+/CH− jump a page, ⏪ ⏩ three hours,
/// digits go to the channel.
class TvGuide extends StatefulWidget {
  const TvGuide({
    super.key,
    required this.library,
    required this.playback,
    required this.title,
    required this.programmes,
    required this.onWatch,
    required this.onProgramme,
    required this.onSearch,
    required this.onGuides,
    this.video,
    this.clock = DateTime.now,
  });

  final LibraryController library;
  final PlaybackController playback;
  final String title;

  /// `null` = on its way; empty list = no guide.
  final List<EpgProgramme>? Function(ChannelNode c, DateTime from, DateTime to)
  programmes;
  final ValueChanged<ChannelNode> onWatch;

  /// Programme card.
  final void Function(ChannelNode c, EpgProgramme p) onProgramme;
  final VoidCallback onSearch;
  final VoidCallback onGuides;
  final WidgetBuilder? video;
  final DateTime Function() clock;

  /// How much time is visible across the width.
  static const span = Duration(minutes: 150);

  @override
  State<TvGuide> createState() => _TvGuideState();
}

class _TvGuideState extends State<TvGuide> {
  static const _rowHeight = 46.0;
  static const _channelWidth = 190.0;

  LibraryController get lib => widget.library;

  late List<ChannelNode> _channels = lib.visibleChannels;
  int _row = 0;

  /// Highlighted time: it stays the same when the channel changes.
  late DateTime _at = widget.clock();

  /// First visible time.
  late DateTime _from = _slot(_at);
  int _page = 6;
  Timer? _tick;

  String _typed = '';
  Timer? _numberTimer;

  @override
  void initState() {
    super.initState();
    final key = widget.playback.channel?.key;
    _row = math.max(0, _channels.indexWhere((c) => c.key == key));
    lib.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    lib.removeListener(_changed);
    _tick?.cancel();
    _numberTimer?.cancel();
    super.dispose();
  }

  void _changed() {
    final key = _channels.elementAtOrNull(_row)?.key;
    setState(() {
      _channels = lib.visibleChannels;
      _row = math.max(0, _channels.indexWhere((c) => c.key == key));
    });
  }

  /// Full half hour before [t].
  static DateTime _slot(DateTime t) {
    final l = t.toLocal();
    return DateTime(l.year, l.month, l.day, l.hour, l.minute >= 30 ? 30 : 0);
  }

  DateTime get _first => _slot(widget.clock().subtract(GuidePage.past));
  DateTime get _last => widget.clock().add(GuidePage.future);
  DateTime get _to => _from.add(TvGuide.span);

  ChannelNode? get _channel => _channels.elementAtOrNull(_row);

  static DateTime _stop(EpgProgramme p) =>
      p.stop ?? p.start.add(const Duration(minutes: 30));

  /// Highlighted programme.
  EpgProgramme? get _programme {
    final c = _channel;
    if (c == null) return null;
    return widget
        .programmes(c, _at, _at.add(const Duration(seconds: 1)))
        ?.firstOrNull;
  }

  bool _live(EpgProgramme p) {
    final now = widget.clock();
    return !p.start.isAfter(now) && _stop(p).isAfter(now);
  }

  /// Goes to time [t], and the grid follows.
  void _goTo(DateTime t) => setState(() {
    if (t.isBefore(_first)) t = _first;
    if (t.isAfter(_last)) t = _last;
    _at = t;
    if (_at.isBefore(_from)) _from = _slot(_at);
    // A little space on the right: it shows how long the selected item is.
    if (!_at.isBefore(_to.subtract(const Duration(minutes: 30)))) {
      _from = _slot(_at).subtract(const Duration(minutes: 30));
    }
  });

  void _side(int direction) {
    final c = _channel;
    if (c == null) return;
    final here = _programme;
    if (direction > 0) {
      _goTo(here == null ? _at.add(const Duration(minutes: 30)) : _stop(here));
      return;
    }
    final before = here?.start ?? _at;
    final list = widget.programmes(
      c,
      before.subtract(const Duration(hours: 6)),
      before,
    );
    final previous = list?.where((p) => p.start.isBefore(before)).lastOrNull;
    _goTo(
      previous != null && !_stop(previous).isBefore(before)
          ? previous.start
          : before.subtract(const Duration(minutes: 30)),
    );
  }

  void _move(int delta) {
    if (_channels.isEmpty) return;
    setState(
      () => _row = delta.abs() == 1
          ? (_row + delta) % _channels.length
          : (_row + delta).clamp(0, _channels.length - 1),
    );
  }

  bool _onKey(LogicalKeyboardKey k) {
    if (_digitOf(k) case final d?) {
      _digit(d);
      return true;
    }
    switch (k) {
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowLeft:
        _side(-1);
      case LogicalKeyboardKey.arrowRight:
        _side(1);
      case LogicalKeyboardKey.channelUp || LogicalKeyboardKey.pageUp:
        _move(-_page);
      case LogicalKeyboardKey.channelDown || LogicalKeyboardKey.pageDown:
        _move(_page);
      case LogicalKeyboardKey.mediaRewind ||
          LogicalKeyboardKey.mediaSkipBackward:
        _goTo(_at.subtract(const Duration(hours: 3)));
      case LogicalKeyboardKey.mediaFastForward ||
          LogicalKeyboardKey.mediaSkipForward:
        _goTo(_at.add(const Duration(hours: 3)));
      case LogicalKeyboardKey.home:
        _goNow();
      case LogicalKeyboardKey.mediaPlay || LogicalKeyboardKey.mediaPlayPause:
        if (_channel case final c?) widget.onWatch(c);
      case LogicalKeyboardKey.info || LogicalKeyboardKey.mediaRecord:
        _sheet();
      default:
        return false;
    }
    return true;
  }

  static int? _digitOf(LogicalKeyboardKey k) {
    for (final zero in [
      LogicalKeyboardKey.digit0.keyId,
      LogicalKeyboardKey.numpad0.keyId,
    ]) {
      final d = k.keyId - zero;
      if (d >= 0 && d <= 9) return d;
    }
    return null;
  }

  void _digit(int d) {
    _numberTimer?.cancel();
    setState(() => _typed = '$_typed$d');
    if (_typed.length > 5) _typed = _typed.substring(_typed.length - 5);
    _numberTimer = Timer(const Duration(milliseconds: 1500), _goToNumber);
  }

  void _goToNumber() {
    _numberTimer?.cancel();
    final channel = lib.channelByNumber(int.parse(_typed));
    final i = _channels.indexWhere((c) => c.key == channel?.key);
    setState(() {
      _typed = '';
      if (i >= 0) _row = i;
    });
  }

  void _goNow() {
    _from = _slot(widget.clock());
    _goTo(widget.clock());
  }

  /// The evening at 9 pm of the day being viewed.
  void _tonight() {
    final l = _at.toLocal();
    _goTo(DateTime(l.year, l.month, l.day, 21));
  }

  void _day(int days) {
    final l = _at.toLocal();
    _goTo(DateTime(l.year, l.month, l.day + days, l.hour, l.minute));
  }

  void _sheet() {
    if ((_channel, _programme) case (final c?, final p?)) {
      widget.onProgramme(c, p);
    }
  }

  void _ok() {
    if (_typed.isNotEmpty) {
      _goToNumber();
      return;
    }
    final c = _channel;
    if (c == null) return;
    final p = _programme;
    p == null || _live(p) ? widget.onWatch(c) : widget.onProgramme(c, p);
  }

  void _options() {
    final c = _channel, p = _programme;
    unawaited(
      showTvMenu(
        context,
        title: p?.title ?? c?.name ?? tr('Guide', 'Guida'),
        entries: () => [
          if (p != null)
            MenuCommand(
              tr(
                'Details, reminder and recording',
                'Scheda, promemoria e registrazione',
              ),
              _sheet,
            ),
          if (c != null)
            MenuCommand(
              tr('Watch ${c.name}', 'Guarda ${c.name}'),
              () => widget.onWatch(c),
            ),
          MenuCommand(tr('Now', 'Adesso'), _goNow),
          MenuCommand(
            tr('In the evening, at 21:00', 'La sera, alle 21'),
            _tonight,
          ),
          MenuCommand(tr('Next day', 'Giorno dopo'), () => _day(1)),
          MenuCommand(tr('Previous day', 'Giorno prima'), () => _day(-1)),
          MenuGroup(tr('Group', 'Gruppo'), [
            MenuCommand(
              tr('All channels', 'Tutti i canali'),
              () => lib.selectGroup(const []),
            ),
            for (final l in lib.favoriteLists)
              MenuCommand('★ ${l.name}', () => lib.selectFavorites(l.id)),
            for (final g in lib.topGroups) ...[
              if (g.unit != null)
                MenuCommand(
                  tr('All · ${g.name}', 'Tutti · ${g.name}'),
                  () => lib.selectEverything(g),
                ),
              MenuCommand(g.name, () => lib.selectGroup(g.path)),
            ],
          ]),
          MenuCommand(
            tr('Search a programme…', 'Cerca una trasmissione…'),
            widget.onSearch,
          ),
          MenuCommand(
            tr('TV guides: add or remove…', 'Guide TV: aggiungi o togli…'),
            widget.onGuides,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final k in [
        LogicalKeyboardKey.escape,
        ...defaultKeyBindings[AppAction.guide]!,
      ])
        SingleActivator(k): () => Navigator.of(context).maybePop(),
    },
    child: Scaffold(
      body: RemoteTarget(
        key: const Key('tv-guide'),
        autofocus: true,
        onKey: _onKey,
        onTap: _ok,
        onLongPress: _options,
        child: Padding(
          padding: TvScope.margin,
          child: ListenableBuilder(
            listenable: lib.guide,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 158, child: _top(context)),
                const SizedBox(height: 8),
                _hours(context),
                const Divider(height: 1),
                Expanded(child: _grid(context)),
                Text(
                  tr(
                    'OK  watch or open the details  ·  hold OK  options, days and '
                        'groups  ·  Back  close',
                    'OK  guarda o apri la scheda  ·  tieni premuto OK  opzioni, '
                        'giorni e gruppi  ·  Indietro  chiudi',
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _top(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = _channel, p = _programme;
    final text = p?.descriptions.firstOrNull?.value;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _typed.isEmpty
                          ? tr(
                              'Guide · ${widget.title}',
                              'Guida · ${widget.title}',
                            )
                          : tr('Channel $_typed…', 'Canale $_typed…'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.labelLarge,
                    ),
                  ),
                  TvClock(now: widget.clock),
                ],
              ),
              Text(
                p == null
                    ? tr('No guide', 'Nessuna guida')
                    : p.title.isEmpty
                    ? tr('(untitled)', '(senza titolo)')
                    : p.title,
                key: const Key('tv-guide-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.headlineSmall,
              ),
              Text(
                [
                  ?c?.name,
                  if (p != null)
                    '${formatDay(p.start)}, ${formatSpan(p.start, p.stop)}',
                  ?p?.subTitles.firstOrNull?.value,
                  if (p == null)
                    tr(
                      'To add one: hold OK, then “TV guides”',
                      'Per aggiungerne una: OK tenuto premuto, poi «Guide TV»',
                    ),
                ].join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyMedium,
              ),
              if (p != null && _live(p))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: SizedBox(
                    width: 260,
                    child: TvProgress(p, now: widget.clock),
                  ),
                ),
              if (text != null)
                Expanded(
                  child: Text(
                    text,
                    overflow: TextOverflow.fade,
                    style: t.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        if (widget.video case final video? when widget.playback.channel != null)
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ColoredBox(
                color: Colors.black,
                child: ExcludeSemantics(child: video(context)),
              ),
            ),
          ),
      ],
    );
  }

  /// Position of [t] in the grid's [width].
  double _x(DateTime t, double width) =>
      t.difference(_from).inSeconds / TvGuide.span.inSeconds * width;

  Widget _hours(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      height: 24,
      child: Row(
        children: [
          SizedBox(
            width: _channelWidth,
            child: Text(formatDay(_at), style: t.labelLarge),
          ),
          for (
            var h = _from;
            h.isBefore(_to);
            h = h.add(const Duration(minutes: 30))
          )
            Expanded(child: Text(formatTime(h), style: t.bodySmall)),
        ],
      ),
    );
  }

  Widget _grid(BuildContext context) {
    if (_channels.isEmpty) {
      return Center(child: Text(tr('No channels', 'Nessun canale')));
    }
    return Listener(
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) _move(e.scrollDelta.dy > 0 ? 3 : -3);
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final rows = math.max(1, (box.maxHeight / _rowHeight).floor());
          _page = math.max(1, rows - 1);
          final first = firstRow(
            selected: _row,
            count: _channels.length,
            rows: rows,
          );
          final width = box.maxWidth - _channelWidth;
          final now = _x(widget.clock(), width);
          return Stack(
            children: [
              Column(
                children: [
                  for (
                    var i = first;
                    i < _channels.length && i < first + rows;
                    i++
                  )
                    SizedBox(
                      height: _rowHeight,
                      child: Row(
                        children: [
                          SizedBox(
                            width: _channelWidth,
                            child: _channelCell(context, i),
                          ),
                          Expanded(
                            child: ClipRect(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [..._cells(context, i, width)],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (now >= 0 && now <= width)
                Positioned(
                  left: _channelWidth + now,
                  top: 0,
                  bottom: 0,
                  width: 2,
                  child: ColoredBox(color: Theme.of(context).colorScheme.error),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _channelCell(BuildContext context, int i) {
    final c = _channels[i];
    final t = Theme.of(context).textTheme;
    final number = lib.numberOf(c);
    return InkWell(
      canRequestFocus: false,
      onTap: () => widget.onWatch(c),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: number == null
                ? null
                : Text(
                    formatChannelNumber(number),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    style: t.bodySmall,
                  ),
          ),
          const SizedBox(width: 6),
          ChannelLogo(urls: logosOf(c.primary), name: c.name),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              c.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyMedium?.copyWith(
                fontWeight: i == _row ? FontWeight.w700 : null,
              ),
            ),
          ),
          DrmBadge(c.protection),
          SourceBadge.service(c.primary),
          if (widget.playback.channel?.key == c.key)
            Icon(
              Icons.play_arrow,
              size: 18,
              semanticLabel: tr('Now watching', 'In visione'),
            ),
        ],
      ),
    );
  }

  Iterable<Widget> _cells(BuildContext context, int i, double width) sync* {
    final c = _channels[i];
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final list = widget.programmes(c, _from, _to);
    final on = i == _row ? _programme : null;
    if (list == null || list.isEmpty) {
      yield _cell(
        left: 0,
        width: width,
        color: i == _row ? scheme.primary : scheme.surfaceContainerLow,
        onTap: () => widget.onWatch(c),
        child: Text(
          list == null
              ? tr('Loading the guide…', 'Carico la guida…')
              : tr('No guide', 'Nessuna guida'),
          style: t.bodySmall?.copyWith(
            color: i == _row ? scheme.onPrimary : scheme.onSurfaceVariant,
          ),
        ),
      );
      return;
    }
    for (final p in list) {
      final left = math.max(0.0, _x(p.start, width));
      final right = math.min(width, _x(_stop(p), width));
      if (right - left < 2) continue;
      final selected = on?.start == p.start;
      final live = _live(p);
      yield _cell(
        left: left,
        width: right - left,
        color: selected
            ? scheme.primary
            : live
            ? scheme.primaryContainer
            : scheme.surfaceContainerHigh,
        selected: selected,
        hint: live ? tr('On air', 'In onda') : null,
        onTap: () {
          setState(() {
            _row = i;
            _at = p.start.isBefore(_from) ? _from : p.start;
          });
          widget.onProgramme(c, p);
        },
        child: right - left < 30
            ? const SizedBox.shrink()
            : Text(
                p.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodyMedium?.copyWith(
                  height: 1.15,
                  color: selected
                      ? scheme.onPrimary
                      : live
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface,
                ),
              ),
      );
    }
  }

  Widget _cell({
    required double left,
    required double width,
    required Color color,
    required VoidCallback onTap,
    required Widget child,
    bool selected = false,
    String? hint,
  }) => Positioned(
    left: left,
    width: width,
    top: 2,
    bottom: 2,
    child: Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Semantics(
        selected: selected,
        hint: hint,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            canRequestFocus: false,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: width < 30 ? 0 : 8),
              child: Align(alignment: Alignment.centerLeft, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}
