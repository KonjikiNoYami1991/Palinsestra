// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:storage_core/language.dart';

import 'engine_slot.dart';
import 'media_library.dart';
import 'playback.dart';
import 'settings.dart';

/// A small channel on top of the main one.
final class PipTile {
  PipTile._(this.playback, this.slot);

  final PlaybackController playback;
  final EngineSlot slot;

  /// When the channel inside it was opened.
  DateTime _opened = DateTime.now();

  /// The source's limit closed it: it does not reopen by itself.
  bool _held = false;

  ChannelNode? get channel => playback.channel;
}

/// How many simultaneous streams a channel's source allows (`null` = it does
/// not say).
typedef ConnectionLimit = Future<int?> Function(ChannelVariant variant);

/// Tiles with other channels on top of the main one: up to four, without audio.
/// The audio always belongs to the main one; to hear a tile you swap it, and
/// the two streams are not interrupted.
///
/// If a source refuses an extra stream only that tile stops, with the reason
/// written on it: no automatic retries, which could bring down the channels
/// that work.
class PipSession extends ChangeNotifier {
  PipSession({
    required this.main,
    required this.mainSlot,
    required this.createEngine,
    required this.video,
    required this.settings,
    ConnectionLimit? limit,
  }) : limit = limit ?? xtreamLimit {
    main
      ..divert = _divert
      ..stopOthers = closeAll
      ..addListener(_onMain);
  }

  static const maxTiles = 4;

  /// Within this time, if the main channel drops, the tile just opened is to
  /// blame.
  static const suspicion = Duration(seconds: 15);

  final PlaybackController main;
  final EngineSlot mainSlot;
  final PlaybackEngine Function() createEngine;
  final Widget Function(BuildContext context, PlaybackEngine engine) video;
  final AppSettings settings;
  final ConnectionLimit limit;

  final _tiles = <PipTile>[];
  int _next = 0;
  bool _disposed = false;

  List<PipTile> get tiles => List.unmodifiable(_tiles);
  bool get isFull => _tiles.length >= maxTiles;

  PipTile? tileOf(ChannelNode c) =>
      _tiles.where((t) => t.channel?.key == c.key).firstOrNull;

  /// Why [c] cannot be in a tile (`null` = it can).
  static String? unfit(ChannelNode c) => MediaLibrary.isMedia(c)
      ? tr(
          'Films and series can only be watched in the main view',
          'Film e serie si vedono solo nel riquadro grande',
        )
      : c.primary.drm != null
      ? _protected
      : _official(OfficialVideo.of(c.primary.entry.streamUrl));

  static String get _protected => tr(
    'Protected channels can only be watched in the main view',
    'I canali protetti si vedono solo nel riquadro grande',
  );

  static String? _official(OfficialVideo? v) => v == null
      ? null
      : tr(
          '${v.service.label} channels can only be watched in the main view',
          'I canali di ${v.service.label} si vedono solo nel riquadro grande',
        );

  /// WorldLiveTV channels too, which only turn out to be YouTube or protected
  /// when opened.
  String? _unfitMain(ChannelNode c) =>
      unfit(c) ??
      _official(main.official) ??
      (main.inOtherPlayer ? _protected : null);

  static String get _full => tr(
    'There are already four tiles: close one to open another',
    'Ci sono già quattro riquadri: chiudine uno per aprirne un altro',
  );

  /// Opens [c] in a tile. Returns the reason if it cannot.
  Future<String?> add(ChannelNode c) async {
    if (main.channel?.key == c.key) return shrink();
    if (tileOf(c) != null) {
      return tr(
        '${c.name} is already in a tile',
        '${c.name} è già in un riquadro',
      );
    }
    if (unfit(c) case final why?) return why;
    if (isFull) return _full;
    // The PIN before the tile: otherwise it would stay there empty.
    if (!(await main.gate?.call(c) ?? true)) return null;
    if (isFull || _disposed) return _full;
    final tile = _create();
    await _open(tile, c);
    return null;
  }

  /// The main channel becomes a tile and leaves its place to another.
  Future<String?> shrink() async {
    final c = main.channel;
    if (c == null) {
      return tr('Choose a channel first', 'Scegli prima un canale');
    }
    if (_unfitMain(c) case final why?) return why;
    if (main.replayTitle != null) {
      return tr(
        'A catch-up programme can only be watched in the main view',
        'Un programma in replay si vede solo nel riquadro grande',
      );
    }
    if (isFull) return _full;
    await main.setPaused(false);
    final tile = _create();
    _exchange(tile);
    return null;
  }

  /// Swaps the main channel with tile [i]. Returns a notice if the main one
  /// cannot stay.
  Future<String?> swap(int i) async {
    if (i < 0 || i >= _tiles.length) return null;
    final tile = _tiles[i];
    final old = main.channel;
    final why = old == null
        ? null
        : _unfitMain(old) ??
              (main.replayTitle == null
                  ? null
                  : tr(
                      'A catch-up programme can only be watched in the main view',
                      'Un programma in replay si vede solo nel riquadro grande',
                    ));
    if (why != null) {
      await main.stop();
    } else {
      await main.setPaused(false);
    }
    if (!_tiles.contains(tile)) return null;
    _exchange(tile);
    if (tile.channel == null) _remove(tile);
    return why == null
        ? null
        : tr('$why: ${old!.name} was closed', '$why: ho chiuso ${old.name}');
  }

  /// Swaps with the next tile: pressing again goes round.
  Future<String?> swapNext() {
    if (_tiles.isEmpty) {
      return Future.value(tr('No tile open', 'Nessun riquadro aperto'));
    }
    final i = _next % _tiles.length;
    _next = i + 1;
    return swap(i);
  }

  void close(PipTile tile) {
    if (_tiles.contains(tile)) _remove(tile);
  }

  Future<void> closeAll() async {
    for (final t in tiles) {
      _remove(t);
    }
  }

  /// Retries a stopped tile, even beyond the declared limit.
  Future<void> retry(PipTile tile) async {
    final c = tile.channel;
    if (c != null) await _open(tile, c, anyway: true);
  }

  PipTile _create() {
    final slot = EngineSlot(createEngine());
    final p = PlaybackController(slot, pluginResolver: main.pluginResolver)
      ..rescue = main.rescue;
    final tile = PipTile._(p, slot);
    p
      ..relay = ((c) => main.relay?.call(c))
      ..saving = (() => main.saving?.call())
      ..refusal = ((v) => _refusal(tile, v))
      ..addListener(notifyListeners);
    unawaited(p.setVolume(0));
    unawaited(settings.applyTo(slot, small: true));
    _tiles.add(tile);
    notifyListeners();
    return tile;
  }

  void _remove(PipTile tile) {
    _tiles.remove(tile);
    final p = tile.playback..removeListener(notifyListeners);
    // The engine closes after the stop (which may still be in progress).
    unawaited(p.engine.stop().whenComplete(p.engine.dispose));
    p.dispose();
    if (!_disposed) notifyListeners();
  }

  void _exchange(PipTile tile) {
    EngineSlot.exchange(mainSlot, tile.slot);
    main.exchangeWith(tile.playback);
    tile
      .._opened = DateTime.fromMillisecondsSinceEpoch(0)
      .._held = false;
    unawaited(settings.applyTo(tile.slot, small: true));
    unawaited(settings.applyTo(mainSlot));
    // It was stopped in the tile (refused, or protected): as the main one it is
    // retried.
    if (main.state == PlaybackState.failed) unawaited(main.retryNow());
    notifyListeners();
  }

  Future<void> _open(PipTile tile, ChannelNode c, {bool anyway = false}) async {
    final v = c.primary;
    tile
      .._opened = DateTime.now()
      .._held = false;
    // Ask first: with a single connection allowed, opening another one can
    // bring down the main channel.
    final others = _sharing(tile, v);
    if (!anyway && others > 0) {
      final max = await limit(v);
      if (!_tiles.contains(tile)) return;
      if (max != null && _sharing(tile, v) >= max) {
        tile._held = true;
        tile.playback.hold(
          c,
          tr(
            '${v.source.name} allows ${_streams(max)} at a time, and ${max == 1 ? 'it is already in use' : 'they are already in use'}',
            '${v.source.name} permette ${_streams(max)} alla volta, e '
                '${max == 1 ? 'è già in uso' : 'sono già in uso'}',
          ),
        );
        return;
      }
    }
    await tile.playback.play(c, variant: v);
  }

  static String _streams(int n) => n == 1
      ? tr('only one stream', 'un solo flusso')
      : tr('$n streams', '$n flussi');

  /// Who provides the stream: the same Xtream account even from different
  /// playlists, or the same playlist.
  static String _provider(ChannelVariant v) {
    final login = XtreamLogin.fromStream(v.entry.streamUrl);
    return login == null
        ? v.source.id
        : '${login.base.host}:${login.base.port}/${login.username}';
  }

  /// Other streams open now on the source of [v].
  int _sharing(PipTile? except, ChannelVariant v) {
    final id = _provider(v);
    bool uses(PlaybackController p) =>
        (p.state == PlaybackState.playing ||
            p.state == PlaybackState.opening) &&
        p.variant != null &&
        _provider(p.variant!) == id;
    return [
      if (uses(main)) main,
      for (final t in _tiles)
        if (!identical(t, except) && uses(t.playback)) t.playback,
    ].length;
  }

  /// A tile does not open while the same source is already providing other
  /// streams.
  String? _refusal(PipTile tile, ChannelVariant v) => _sharing(tile, v) == 0
      ? null
      : tr(
          '${v.source.name} does not give this stream together with the '
              'others: perhaps it limits connections',
          '${v.source.name} non dà questo flusso insieme agli altri: forse ha '
              'un limite di collegamenti',
        );

  bool _rescuing = false;

  /// The main channel drops right after opening a tile: many sources, instead
  /// of refusing the new stream, close the oldest.
  void _onMain() {
    final v = main.variant;
    if (_rescuing || v == null) return;
    final lost =
        main.state == PlaybackState.failed ||
        main.failoverAt != null &&
            DateTime.now().difference(main.failoverAt!) <
                const Duration(seconds: 1);
    if (!lost) return;
    final now = DateTime.now();
    // After a switch to another variant, the one that dropped is what counts.
    final dropped = main.channel!;
    final id = _provider(dropped.primary);
    final guilty = _tiles
        .where(
          (t) =>
              !t._held &&
              now.difference(t._opened) < suspicion &&
              t.playback.variant != null &&
              _provider(t.playback.variant!) == id,
        )
        .lastOrNull;
    if (guilty == null) return;
    _rescuing = true;
    guilty._held = true;
    guilty.playback.hold(
      guilty.channel!,
      tr(
        '${v.source.name} closed the main channel to open this one: perhaps '
            'it allows only one stream at a time',
        '${v.source.name} ha chiuso il canale grande per aprire questo: forse '
            'permette un solo flusso alla volta',
      ),
    );
    // A moment, for the source to notice that the slot is free.
    Timer(const Duration(seconds: 1), () {
      _rescuing = false;
      // Not a channel chosen in the meantime: that one is already opening.
      if (!_disposed && main.channel?.key == dropped.key) {
        unawaited(main.retryNow());
      }
    });
  }

  /// A channel already in a tile is not opened twice: it is swapped.
  bool _divert(ChannelNode c) {
    final tile = tileOf(c);
    if (tile == null || main.channel?.key == c.key) return false;
    unawaited(swap(_tiles.indexOf(tile)));
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    main
      ..removeListener(_onMain)
      ..divert = null
      ..stopOthers = null;
    for (final t in tiles) {
      _remove(t);
    }
    super.dispose();
  }

  static final _limits = <String, int?>{};

  /// The limit declared by an Xtream Codes account. It is asked only once; for
  /// other playlists there is no way to know.
  static Future<int?> xtreamLimit(ChannelVariant v) async {
    final login = XtreamLogin.fromStream(v.entry.streamUrl);
    if (login == null || !XtreamLogin.isSource(v.source.location)) return null;
    final id = _provider(v);
    if (_limits.containsKey(id)) return _limits[id];
    try {
      final account = await NetworkOptions.via(
        v.route,
        () => login.check(timeout: const Duration(seconds: 4)),
      );
      return _limits[id] = account.maxConnections;
    } on XtreamException {
      return null; // unknown: give it a try
    }
  }
}
