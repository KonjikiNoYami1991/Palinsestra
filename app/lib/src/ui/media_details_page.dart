// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../media_library.dart';
import 'context_menu.dart';
import 'page_scaffold.dart';
import 'media_page.dart' show Poster, formatRating, watchMedia;
import 'transport_bar.dart' show formatClock;

/// `1 h 32 min`, `45 min`.
String formatLength(Duration d) {
  final m = (d.inSeconds / 60).round();
  if (m < 60) return '$m min';
  return m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min';
}

/// The card of a film or series, with the seasons and episodes.
class MediaDetailsPage extends StatefulWidget {
  const MediaDetailsPage({super.key, required this.media, required this.title});

  final MediaLibrary media;
  final MediaTitle title;

  @override
  State<MediaDetailsPage> createState() => _MediaDetailsPageState();
}

class _MediaDetailsPageState extends State<MediaDetailsPage> {
  MediaDetails? _details;
  String? _error;
  int _season = 0;

  MediaLibrary get _media => widget.media;
  MediaTitle get _title => widget.title;
  bool get _series => _title.kind == MediaKind.series;

  final _pageFocus = FocusNode(skipTraversal: true);
  final _playFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _pageFocus.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  /// With keyboard and remote control Enter is enough to watch. The button for
  /// series arrives after the card: if the focus has moved meanwhile, it stays
  /// there.
  void _focusPlay() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _pageFocus.hasPrimaryFocus && _playFocus.context != null) {
      _playFocus.requestFocus();
    }
  });

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await _media.details(_title);
      if (!mounted) return;
      final last = _media.lastOf(_title)?.season;
      final at = d.seasons.indexWhere((s) => s.number == last);
      // Specials (season 0) are not the beginning.
      final first = d.seasons.indexWhere((s) => s.number > 0);
      setState(() {
        _details = d;
        _season = at >= 0
            ? at
            : first < 0
            ? 0
            : first;
      });
    } on XtreamException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) {
        setState(
          () => _error = tr('Details not available', 'Scheda non disponibile'),
        );
      }
    }
  }

  void _watch(Future<void> Function() open) =>
      unawaited(watchMedia(context, open));

  /// The episode to (re)start from.
  MediaEpisode? get _next {
    final all = [
      for (final s in _details?.seasons ?? const <MediaSeason>[]) ...s.episodes,
    ];
    final last = _media.lastOf(_title);
    final i = last == null ? -1 : all.indexWhere((e) => e.id == last.id);
    if (i >= 0) {
      return last!.watched ? all.elementAtOrNull(i + 1) ?? all[i] : all[i];
    }
    return all.where((e) => e.season > 0).firstOrNull ?? all.firstOrNull;
  }

  List<Widget> _actions() {
    final d = _details;
    final mine = _media.inMyList(_title);
    final list = OutlinedButton.icon(
      key: const Key('media-my-list'),
      onPressed: () => _media.toggleMyList(_title),
      icon: Icon(mine ? Icons.check : Icons.add),
      label: Text(
        mine
            ? tr('In my list', 'Nella mia lista')
            : tr('Add to my list', 'Aggiungi alla mia lista'),
      ),
    );
    Widget main(String label, VoidCallback onPressed) => FilledButton.icon(
      key: const Key('media-play'),
      focusNode: _playFocus,
      onPressed: onPressed,
      icon: const Icon(Icons.play_arrow),
      label: Text(label),
    );
    if (_series) {
      final e = _next;
      if (d == null || e == null) return [list];
      final seen = _media.entry(_title.sourceId, MediaKind.series, e.id);
      final half = seen != null && !seen.watched && seen.progress > 0;
      return [
        main(
          '${half ? tr('Resume', 'Riprendi') : tr('Watch', 'Guarda')} S${e.season} E${e.number}',
          () => _watch(() => _media.playEpisode(_title, d, e)),
        ),
        list,
      ];
    }
    final entry = _media.movieEntry(_title, d);
    final half = !entry.watched && entry.position > Duration.zero;
    return [
      main(
        half
            ? tr(
                'Resume from ${formatClock(entry.position)}',
                'Riprendi da ${formatClock(entry.position)}',
              )
            : tr('Watch', 'Guarda'),
        () => _watch(() => _media.playMovie(_title, details: d)),
      ),
      if (half)
        OutlinedButton.icon(
          key: const Key('media-restart'),
          onPressed: () => _watch(
            () => _media.playMovie(_title, details: d, fromStart: true),
          ),
          icon: const Icon(Icons.replay),
          label: Text(tr('From the start', 'Dall\'inizio')),
        ),
      list,
      _watchedButton(entry),
    ];
  }

  Widget _watchedButton(WatchEntry e) => TextButton(
    onPressed: () => _media.setWatched(e, !e.watched),
    child: Text(
      e.watched
          ? tr('Mark as not watched', 'Segna da vedere')
          : tr('Mark as watched', 'Segna già visto'),
    ),
  );

  Widget _header(BuildContext context) {
    final d = _details;
    final t = Theme.of(context).textTheme;
    final facts = [
      if (_title.year case final y?) '$y' else ?d?.released,
      if (d?.duration case final x? when !_series) formatLength(x),
      if (_title.rating case final r?) '★ ${formatRating(r)}',
      ?d?.genre,
    ].join(' · ');
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(_title.name, style: t.headlineSmall),
        ),
        if (facts.isNotEmpty) ...[const SizedBox(height: 4), Text(facts)],
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: _actions()),
        const SizedBox(height: 16),
        if (_error case final e?)
          Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  e,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                TextButton(
                  onPressed: _load,
                  child: Text(tr('Try again', 'Riprova')),
                ),
              ],
            ),
          )
        else if (d == null)
          const LinearProgressIndicator()
        else ...[
          Text(
            d.plot ??
                tr('The server gives no plot.', 'Il server non dà una trama.'),
          ),
          for (final (label, value) in [
            (tr('Director', 'Regia'), d.director),
            (tr('With', 'Con'), d.cast),
          ])
            if (value != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('$label: $value', style: t.bodySmall),
              ),
        ],
      ],
    );
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: Poster(url: _title.poster ?? d?.poster, name: _title.name),
      ),
    );
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 140, child: poster),
                const SizedBox(height: 16),
                text,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 220, child: poster),
                const SizedBox(width: 24),
                Expanded(child: text),
              ],
            ),
    );
  }

  Widget _episode(MediaDetails d, MediaEpisode e) {
    final seen = _media.entry(_title.sourceId, MediaKind.series, e.id);
    final progress = seen?.progress ?? 0;
    final watched = seen?.watched ?? false;
    // Many servers repeat series and number in the title: it stays as it is.
    return ContextArea(
      longPress: true,
      items: () => [
        contextItem(
          tr('Watch', 'Guarda'),
          () => _watch(() => _media.playEpisode(_title, d, e)),
        ),
        contextItem(
          watched
              ? tr('Mark as not watched', 'Segna da vedere')
              : tr('Mark as watched', 'Segna già visto'),
          () => _media.setWatched(_media.episodeEntry(_title, e), !watched),
        ),
      ],
      child: ListTile(
        key: Key('episode-${e.id}'),
        leading: SizedBox(
          width: 32,
          child: Text(
            '${e.number}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        title: Text(e.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (e.duration case final x?) Text(formatLength(x)),
            if (e.plot case final p?)
              Text(p, maxLines: 3, overflow: TextOverflow.ellipsis),
            if (progress > 0 && !watched)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(
                  value: progress,
                  semanticsLabel: tr('Watched', 'Visto'),
                ),
              ),
          ],
        ),
        trailing: IconButton(
          tooltip: watched
              ? tr(
                  'Mark episode ${e.number} as not watched',
                  'Segna da vedere l\'episodio ${e.number}',
                )
              : tr(
                  'Mark episode ${e.number} as watched',
                  'Segna già visto l\'episodio ${e.number}',
                ),
          onPressed: () =>
              _media.setWatched(_media.episodeEntry(_title, e), !watched),
          icon: Icon(
            watched ? Icons.check_circle : Icons.check_circle_outline,
            color: watched ? Theme.of(context).colorScheme.primary : null,
          ),
        ),
        onTap: () => _watch(() => _media.playEpisode(_title, d, e)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
    },
    child: Focus(
      focusNode: _pageFocus,
      autofocus: true,
      child: PageScaffold(
        appBar: AppBar(
          title: Text(_series ? tr('Series', 'Serie') : tr('Film', 'Film')),
        ),
        body: ListenableBuilder(
          listenable: _media,
          builder: (context, _) {
            _focusPlay();
            final d = _details;
            final seasons = d?.seasons ?? const <MediaSeason>[];
            final season = seasons.elementAtOrNull(_season);
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(24),
                  sliver: SliverToBoxAdapter(child: _header(context)),
                ),
                if (_series && d != null && seasons.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        tr(
                          'The server lists no episodes.',
                          'Il server non elenca nessun episodio.',
                        ),
                      ),
                    ),
                  ),
                if (seasons.length > 1)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (i, s) in seasons.indexed)
                            ChoiceChip(
                              label: Text(s.name),
                              selected: i == _season,
                              onSelected: (_) => setState(() => _season = i),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (d != null && season != null)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                    sliver: SliverList.builder(
                      itemCount: season.episodes.length,
                      itemBuilder: (_, i) => _episode(d, season.episodes[i]),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
