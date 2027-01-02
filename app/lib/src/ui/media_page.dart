// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:storage_core/language.dart';

import '../logo_cache.dart';
import '../media_library.dart';
import '../parental.dart';
import 'context_menu.dart';
import 'media_details_page.dart';
import 'page_scaffold.dart';

/// Films and series of the Xtream Codes accounts.
Future<void> showMedia(
  BuildContext context, {
  required MediaLibrary media,
  required ParentalControl parental,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => MediaPage(media: media, parental: parental),
  ),
);

/// Poster, or the title in writing if there is none.
class Poster extends StatelessWidget {
  const Poster({super.key, required this.url, required this.name});

  final String? url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          size: 40,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final u = url;
    // Without our image cache Flutter would download them, and it knows nothing
    // about the VPN.
    if (u == null ||
        (LogoCache.instance == null && NetworkOptions.tunnel != null)) {
      return fallback;
    }
    return ExcludeSemantics(
      child: Image(
        image: ResizeImage(
          switch (LogoCache.instance) {
            final cache? => LogoImage(cache, u),
            _ => NetworkImage(u),
          },
          width: 360,
          height: 540,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// 100012 → 100,012 (100.012 in Italian).
String _number(int n) => '$n'.replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]}${tr(',', '.')}',
);

/// Opens an entry of "Continue watching" or of a card; says why if it cannot.
Future<void> watchMedia(
  BuildContext context,
  Future<void> Function() open,
) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await open();
  } on XtreamException catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
    return;
  }
  navigator.popUntil((r) => r.isFirst);
}

class MediaPage extends StatefulWidget {
  const MediaPage({super.key, required this.media, required this.parental});

  final MediaLibrary media;
  final ParentalControl parental;

  @override
  State<MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<MediaPage> {
  static const _pageSize = 60;

  MediaLibrary get _media => widget.media;
  MediaBrowse get _b => _media.browse;

  late final _search = TextEditingController(text: _b.query);
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  Timer? _typing;

  List<MediaCategory> _categories = const [];
  int? _count;
  final _pages = <int, List<MediaTitle>>{};
  final _asked = <int>{};

  /// Grows at every change of list: old answers are discarded.
  int _seq = 0;
  bool _wasActive = false;

  PlaylistSource? get _source {
    final all = _media.sources;
    return all.where((s) => s.id == _b.sourceId).firstOrNull ?? all.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    _wasActive = widget.parental.active;
    widget.parental.addListener(_onParental);
    unawaited(_reload());
    unawaited(_update());
    // Watched on another device.
    for (final s in _media.sources) {
      unawaited(_media.syncViewing(s.id));
    }
  }

  @override
  void dispose() {
    widget.parental.removeListener(_onParental);
    _typing?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onParental() {
    if (widget.parental.active == _wasActive) return;
    _wasActive = widget.parental.active;
    unawaited(_reload());
  }

  Future<void> _update({bool force = false}) async {
    final s = _source;
    if (s == null) return;
    if (await _media.update(s, force: force) && mounted) await _reload();
  }

  bool _hidden(String category) => widget.parental.hidesName(category);

  CatalogQuery get _query => CatalogQuery(
    sourceId: _source?.id ?? '',
    kind: _b.kind,
    // The search covers the whole catalogue, not only the open category.
    categoryId: _b.query.isEmpty ? _b.categoryId : null,
    text: _b.query,
    hiddenCategories: {
      for (final c in _categories)
        if (_hidden(c.name)) c.id,
    },
    sort: _b.sort,
  );

  Future<void> _reload() async {
    final s = _source;
    if (s == null) return;
    final seq = ++_seq;
    final categories = await _media.categories(s.id, _b.kind);
    if (!mounted || seq != _seq) return;
    _categories = categories;
    if (!categories.any((c) => c.id == _b.categoryId && !_hidden(c.name))) {
      _b.categoryId = null;
    }
    final query = _query;
    final count = await _media.count(query);
    final first = await _media.titles(query, offset: 0, limit: _pageSize);
    if (!mounted || seq != _seq) return;
    setState(() {
      _count = count;
      _pages
        ..clear()
        ..[0] = first;
      _asked
        ..clear()
        ..add(0);
    });
  }

  /// Another list: start again from the top.
  void _show(VoidCallback change) {
    setState(change);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_reload());
  }

  MediaTitle? _at(int i) {
    final page = i ~/ _pageSize;
    if (_asked.add(page)) unawaited(_fetch(page));
    return _pages[page]?.elementAtOrNull(i % _pageSize);
  }

  Future<void> _fetch(int page) async {
    final seq = _seq;
    final list = await _media.titles(
      _query,
      offset: page * _pageSize,
      limit: _pageSize,
    );
    if (mounted && seq == _seq) setState(() => _pages[page] = list);
  }

  void _onSearch(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 250), () {
      if (mounted && text.trim() != _b.query) {
        _show(() => _b.query = text.trim());
      }
    });
  }

  void _clearSearch() {
    _typing?.cancel();
    _search.clear();
    _show(() => _b.query = '');
  }

  void _open(MediaTitle t) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MediaDetailsPage(media: _media, title: t),
    ),
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true):
          _searchFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
          _searchFocus.requestFocus,
    },
    child: Focus(
      autofocus: true,
      skipTraversal: true,
      child: ListenableBuilder(
        listenable: _media,
        builder: (context, _) {
          final s = _source;
          final wide = MediaQuery.sizeOf(context).width >= 900;
          return PageScaffold(
            appBar: AppBar(
              title: Text(tr('Films and series', 'Film e serie')),
              actions: [
                if (s != null)
                  IconButton(
                    key: const Key('media-refresh'),
                    tooltip: tr('Update the catalogue', 'Aggiorna il catalogo'),
                    onPressed: _media.loading(s.id)
                        ? null
                        : () => _update(force: true),
                    icon: _media.loading(s.id)
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                  ),
                const SizedBox(width: 8),
              ],
            ),
            body: s == null
                ? Center(
                    child: Text(
                      tr(
                        'Films and series come from an Xtream Codes playlist.',
                        'Film e serie arrivano da una playlist Xtream Codes.',
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _toolbar(s, wide),
                      if (_media.error(s.id) case final e?) _error(e),
                      Expanded(
                        child: wide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(width: 250, child: _sidebar()),
                                  const VerticalDivider(width: 1),
                                  Expanded(child: _content(s)),
                                ],
                              )
                            : _content(s),
                      ),
                    ],
                  ),
          );
        },
      ),
    ),
  );

  Widget _error(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        _count == null || _count == 0
            ? text
            : tr(
                '$text. This is the catalogue from last time.',
                '$text. Questo è il catalogo dell\'ultima volta.',
              ),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );

  Widget _toolbar(PlaylistSource s, bool wide) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<MediaKind>(
          key: const Key('media-kind'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: MediaKind.movie,
              label: Text(tr('Films', 'Film')),
            ),
            ButtonSegment(
              value: MediaKind.series,
              label: Text(tr('Series', 'Serie')),
            ),
          ],
          selected: {_b.kind},
          onSelectionChanged: (v) => _show(() {
            _b
              ..kind = v.single
              ..categoryId = null;
            _count = null;
          }),
        ),
        SizedBox(
          width: 280,
          child: TextField(
            key: const Key('media-search'),
            controller: _search,
            focusNode: _searchFocus,
            onChanged: _onSearch,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: _b.kind == MediaKind.movie
                  ? tr('Search a film', 'Cerca un film')
                  : tr('Search a series', 'Cerca una serie'),
              suffixIcon: _b.query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: tr('Clear the search', 'Cancella la ricerca'),
                      onPressed: _clearSearch,
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        if (_media.sources.length > 1)
          _menuWidth(
            220,
            DropdownButton<String>(
              key: const Key('media-source'),
              isExpanded: true,
              value: s.id,
              items: [
                for (final x in _media.sources)
                  DropdownMenuItem(value: x.id, child: _oneLine(x.name)),
              ],
              onChanged: (id) {
                _show(() {
                  _b
                    ..sourceId = id
                    ..categoryId = null;
                  _count = null;
                });
                unawaited(_update());
              },
            ),
          ),
        if (!wide)
          _menuWidth(
            260,
            DropdownButton<String>(
              key: const Key('media-category'),
              isExpanded: true,
              value: _b.myList ? '\u0000' : _b.categoryId ?? '',
              items: [
                DropdownMenuItem(value: '', child: Text(tr('All', 'Tutti'))),
                DropdownMenuItem(
                  value: '\u0000',
                  child: Text(tr('My list', 'La mia lista')),
                ),
                for (final c in _categories)
                  if (!_hidden(c.name))
                    DropdownMenuItem(
                      value: c.id,
                      child: _oneLine('${c.name} (${_number(c.count)})'),
                    ),
              ],
              onChanged: (v) => _pick(
                v == null || v.isEmpty || v == '\u0000' ? null : v,
                myList: v == '\u0000',
              ),
            ),
          ),
        if (!_b.myList)
          _menuWidth(
            220,
            DropdownButton<MediaSort>(
              key: const Key('media-sort'),
              isExpanded: true,
              value: _b.sort,
              items: [
                for (final x in MediaSort.values)
                  DropdownMenuItem(value: x, child: _oneLine(x.label)),
              ],
              onChanged: (v) => _show(() => _b.sort = v ?? _b.sort),
            ),
          ),
      ],
    ),
  );

  /// Menus grow with enlarged text, but never beyond the screen.
  Widget _menuWidth(double width, Widget menu) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.textScalerOf(context).scale(width),
    ),
    child: menu,
  );

  Widget _oneLine(String text) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);

  void _pick(String? category, {bool myList = false}) {
    if (_b.query.isNotEmpty) {
      _typing?.cancel();
      _search.clear();
    }
    _show(() {
      _b
        ..query = ''
        ..categoryId = category
        ..myList = myList;
    });
  }

  Widget _sidebar() {
    final shown = [
      for (final c in _categories)
        if (!_hidden(c.name)) c,
    ];
    final searching = _b.query.isNotEmpty;
    Widget tile(String text, String? trailing, bool on, VoidCallback onTap) =>
        ListTile(
          dense: true,
          title: Text(text),
          trailing: trailing == null ? null : Text(trailing),
          selected: on && !searching,
          onTap: onTap,
        );
    return Material(
      type: MaterialType.transparency,
      child: ListView.builder(
        itemCount: shown.length + 2,
        itemBuilder: (_, i) => switch (i) {
          0 => tile(
            tr('All', 'Tutti'),
            null,
            !_b.myList && _b.categoryId == null,
            () => _pick(null),
          ),
          1 => tile(
            tr('My list', 'La mia lista'),
            null,
            _b.myList,
            () => _pick(null, myList: true),
          ),
          _ => tile(
            shown[i - 2].name,
            _number(shown[i - 2].count),
            !_b.myList && _b.categoryId == shown[i - 2].id,
            () => _pick(shown[i - 2].id),
          ),
        },
      ),
    );
  }

  Widget _content(PlaylistSource s) {
    final mine = _b.myList && _b.query.isEmpty;
    final list = mine
        ? [
            for (final t in _media.myList(_b.kind))
              if (!_hidden(t.category)) t,
          ]
        : const <MediaTitle>[];
    final total = mine ? list.length : _count;
    final again = _b.query.isEmpty && !mine && _b.categoryId == null
        ? [
            for (final e in _media.continueWatching)
              if (e.kind == _b.kind && !_hidden(e.category)) e,
          ].take(20).toList()
        : const <WatchEntry>[];
    final scale = MediaQuery.textScalerOf(context);
    final extent = scale.scale(13) * 1.4 * 3 + 14;
    if (total == null || (total == 0 && !mine && _media.loading(s.id))) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              tr(
                'Downloading the catalogue: the first time it may take a while',
                'Scarico il catalogo: la prima volta può volerci un po\'',
              ),
            ),
          ],
        ),
      );
    }
    return Scrollbar(
      controller: _scroll,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          if (again.isNotEmpty) ...[
            _heading(tr('Continue watching', 'Continua a guardare')),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 195 + extent,
                child: ListView.separated(
                  key: const Key('media-continue'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: again.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => SizedBox(
                    width: 130,
                    child: _Tile(
                      key: Key('continue-${again[i].key}'),
                      name: again[i].seriesName ?? again[i].title,
                      detail: again[i].seriesId == null
                          ? null
                          : 'S${again[i].season} E${again[i].number}',
                      poster: again[i].poster,
                      progress: again[i].progress,
                      onTap: () =>
                          watchMedia(context, () => _media.resume(again[i])),
                      onLongPress: () => _open(again[i].mediaTitle),
                      menu: () => [
                        contextItem(
                          tr('Continue watching', 'Continua a guardare'),
                          () => watchMedia(
                            context,
                            () => _media.resume(again[i]),
                          ),
                        ),
                        contextItem(
                          tr('Open the details', 'Apri la scheda'),
                          () => _open(again[i].mediaTitle),
                        ),
                        contextItem(
                          tr('Mark as watched', 'Segna già visto'),
                          () => _media.setWatched(again[i], true),
                        ),
                        contextItem(
                          tr('Remove from here', 'Togli da qui'),
                          () => _media.forget(again[i]),
                        ),
                      ],
                      onRemove: () => _media.forget(again[i]),
                    ),
                  ),
                ),
              ),
            ),
          ],
          _heading(
            _b.query.isNotEmpty
                ? '${_number(total)} ${total == 1 ? tr('result', 'risultato') : tr('results', 'risultati')}'
                : mine
                ? tr('My list', 'La mia lista')
                : '${_categories.where((c) => c.id == _b.categoryId).firstOrNull?.name ?? tr('All', 'Tutti')} · ${_number(total)}',
          ),
          if (total == 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  mine
                      ? tr(
                          'Still empty: open a title and press “In my list”.',
                          'Ancora vuota: apri un titolo e premi "Nella mia lista".',
                        )
                      : _b.query.isNotEmpty
                      ? tr(
                          'No titles with these words.',
                          'Nessun titolo con queste parole.',
                        )
                      : tr(
                          'There is nothing here: the server offers no ${_b.kind == MediaKind.movie ? 'films' : 'series'}.',
                          'Qui non c\'è niente: il server non offre '
                              '${_b.kind == MediaKind.movie ? 'film' : 'serie'}.',
                        ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverLayoutBuilder(
              builder: (_, constraints) {
                final columns = (constraints.crossAxisExtent / 172)
                    .ceil()
                    .clamp(2, 40);
                final width =
                    (constraints.crossAxisExtent - 12 * (columns - 1)) /
                    columns;
                return SliverGrid.builder(
                  key: const Key('media-grid'),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: width * 1.5 + extent,
                  ),
                  itemCount: total,
                  itemBuilder: (_, i) {
                    final t = mine ? list[i] : _at(i);
                    if (t == null) {
                      return Align(
                        alignment: Alignment.topCenter,
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: ColoredBox(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                          ),
                        ),
                      );
                    }
                    final seen = _media.entry(t.sourceId, t.kind, t.id);
                    return _Tile(
                      key: Key('media-${t.kind.name}-${t.id}'),
                      name: t.name,
                      detail: [
                        if (t.year case final y?) '$y',
                        if (t.rating case final r?) '★ ${formatRating(r)}',
                      ].join(' · '),
                      poster: t.poster,
                      progress: t.kind == MediaKind.movie ? seen?.progress : 0,
                      onTap: () => _open(t),
                      menu: () => [
                        contextItem(
                          tr('Open the details', 'Apri la scheda'),
                          () => _open(t),
                        ),
                        contextItem(
                          _media.inMyList(t)
                              ? tr(
                                  'Remove from my list',
                                  'Togli dalla mia lista',
                                )
                              : tr('In my list', 'Nella mia lista'),
                          () => _media.toggleMyList(t),
                        ),
                        if (t.kind == MediaKind.movie)
                          contextItem(
                            (seen?.watched ?? false)
                                ? tr('Mark as not watched', 'Segna da vedere')
                                : tr('Mark as watched', 'Segna già visto'),
                            () => _media.setWatched(
                              _media.movieEntry(t),
                              !(seen?.watched ?? false),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(String text) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    ),
  );
}

/// `7.5` (`7,5` in Italian).
String formatRating(double r) =>
    r.toStringAsFixed(1).replaceAll('.', tr('.', ','));

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.name,
    required this.detail,
    required this.poster,
    required this.progress,
    required this.onTap,
    this.onLongPress,
    this.onRemove,
    required this.menu,
  });

  final ContextItems Function() menu;

  final String name;
  final String? detail;
  final String? poster;
  final double? progress;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final done = progress ?? 0;
    return ContextArea(
      items: menu,
      child: Stack(
        children: [
          Positioned.fill(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                value: done >= 1
                    ? tr('already watched', 'già visto')
                    : done > 0
                    ? tr(
                        'watched up to ${(done * 100).round()}%',
                        'visto al ${(done * 100).round()}%',
                      )
                    : null,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onTap,
                  onLongPress: onLongPress,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: 2 / 3,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Poster(url: poster, name: name),
                              if (done > 0 && done < 1)
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: ExcludeSemantics(
                                    child: LinearProgressIndicator(
                                      value: done,
                                      minHeight: 5,
                                    ),
                                  ),
                                ),
                              if (done >= 1)
                                const Align(
                                  alignment: Alignment.topLeft,
                                  child: Padding(
                                    padding: EdgeInsets.all(6),
                                    child: CircleAvatar(
                                      radius: 12,
                                      child: Icon(Icons.check, size: 16),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        name,
                        maxLines: detail == null || detail!.isEmpty ? 3 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                      if (detail case final d? when d.isNotEmpty)
                        Text(
                          d,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodySmall?.copyWith(
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onRemove case final remove?)
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: tr('Remove $name from here', 'Togli $name da qui'),
                color: Colors.white,
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                iconSize: 18,
                onPressed: remove,
                icon: const Icon(Icons.close),
              ),
            ),
        ],
      ),
    );
  }
}
