// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;

import 'engine_slot.dart';
import 'media_library.dart';
import 'playback.dart';
import 'settings.dart';

/// Un canale piccolo sopra quello grande.
final class PipTile {
  PipTile._(this.playback, this.slot);

  final PlaybackController playback;
  final EngineSlot slot;

  /// Quando si è aperto il canale che ci sta dentro.
  DateTime _opened = DateTime.now();

  /// L'ha chiuso il limite della sorgente: non si riapre da solo.
  bool _held = false;

  ChannelNode? get channel => playback.channel;
}

/// Quanti flussi insieme permette la sorgente di un canale (`null` = non lo
/// dice).
typedef ConnectionLimit = Future<int?> Function(ChannelVariant variant);

/// Riquadri con altri canali sopra quello grande: fino a quattro, senza audio.
/// L'audio è sempre del grande; per sentire un riquadro lo si scambia, e i due
/// flussi non si interrompono.
///
/// Se una sorgente rifiuta un flusso in più si ferma solo quel riquadro, con
/// il motivo scritto sopra: niente tentativi automatici, che potrebbero far
/// cadere i canali che vanno.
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

  /// Entro questo tempo, se cade il canale grande la colpa è del riquadro
  /// appena aperto.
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

  /// Perché [c] non può stare in un riquadro (`null` = può).
  static String? unfit(ChannelNode c) => MediaLibrary.isMedia(c)
      ? 'Film e serie si vedono solo nel riquadro grande'
      : c.primary.drm != null
      ? 'I canali protetti si vedono solo nel riquadro grande'
      : _official(OfficialVideo.of(c.primary.entry.streamUrl));

  static String? _official(OfficialVideo? v) => v == null
      ? null
      : 'I canali di ${v.service.label} si vedono solo nel riquadro grande';

  /// Anche i canali di WorldLiveTV, che si scoprono di YouTube solo aprendoli.
  String? _unfitMain(ChannelNode c) => unfit(c) ?? _official(main.official);

  static const _full =
      'Ci sono già quattro riquadri: chiudine uno per aprirne un altro';

  /// Apre [c] in un riquadro. Restituisce il motivo se non si può.
  Future<String?> add(ChannelNode c) async {
    if (main.channel?.key == c.key) return shrink();
    if (tileOf(c) != null) return '${c.name} è già in un riquadro';
    if (unfit(c) case final why?) return why;
    if (isFull) return _full;
    // Il PIN prima del riquadro: senza, resterebbe lì vuoto.
    if (!(await main.gate?.call(c) ?? true)) return null;
    if (isFull || _disposed) return _full;
    final tile = _create();
    await _open(tile, c);
    return null;
  }

  /// Il canale grande diventa un riquadro e lascia il posto a un altro.
  Future<String?> shrink() async {
    final c = main.channel;
    if (c == null) return 'Scegli prima un canale';
    if (_unfitMain(c) case final why?) return why;
    if (main.replayTitle != null) {
      return 'Un programma in replay si vede solo nel riquadro grande';
    }
    if (isFull) return _full;
    await main.setPaused(false);
    final tile = _create();
    _exchange(tile);
    return null;
  }

  /// Scambia il canale grande con il riquadro [i]. Restituisce un avviso se
  /// quello grande non può restare.
  Future<String?> swap(int i) async {
    if (i < 0 || i >= _tiles.length) return null;
    final tile = _tiles[i];
    final old = main.channel;
    final why = old == null
        ? null
        : _unfitMain(old) ??
              (main.replayTitle == null
                  ? null
                  : 'Un programma in replay si vede solo nel riquadro grande');
    if (why != null) {
      await main.stop();
    } else {
      await main.setPaused(false);
    }
    if (!_tiles.contains(tile)) return null;
    _exchange(tile);
    if (tile.channel == null) _remove(tile);
    return why == null ? null : '$why: ho chiuso ${old!.name}';
  }

  /// Scambia col riquadro successivo: premendo ancora si fa il giro.
  Future<String?> swapNext() {
    if (_tiles.isEmpty) return Future.value('Nessun riquadro aperto');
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

  /// Riprova un riquadro fermo, anche oltre il limite dichiarato.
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
    // Il motore si chiude dopo lo stop (che può essere ancora in corso).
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
    // Nel riquadro era fermo (rifiutato, o protetto): da grande si riprova.
    if (main.state == PlaybackState.failed) unawaited(main.retryNow());
    notifyListeners();
  }

  Future<void> _open(PipTile tile, ChannelNode c, {bool anyway = false}) async {
    final v = c.primary;
    tile
      .._opened = DateTime.now()
      .._held = false;
    // Prima si chiede: con un solo collegamento permesso, aprirne un altro
    // può far cadere il canale grande.
    final others = _sharing(tile, v);
    if (!anyway && others > 0) {
      final max = await limit(v);
      if (!_tiles.contains(tile)) return;
      if (max != null && _sharing(tile, v) >= max) {
        tile._held = true;
        tile.playback.hold(
          c,
          '${v.source.name} permette ${_streams(max)} alla volta, e '
          '${max == 1 ? 'è già in uso' : 'sono già in uso'}',
        );
        return;
      }
    }
    await tile.playback.play(c, variant: v);
  }

  static String _streams(int n) => n == 1 ? 'un solo flusso' : '$n flussi';

  /// Chi dà il flusso: lo stesso accesso Xtream anche da playlist diverse, o
  /// la stessa playlist.
  static String _provider(ChannelVariant v) {
    final login = XtreamLogin.fromStream(v.entry.streamUrl);
    return login == null
        ? v.source.id
        : '${login.base.host}:${login.base.port}/${login.username}';
  }

  /// Altri flussi aperti adesso sulla sorgente di [v].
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

  /// Un riquadro non si apre mentre la stessa sorgente dà già altri flussi.
  String? _refusal(PipTile tile, ChannelVariant v) => _sharing(tile, v) == 0
      ? null
      : '${v.source.name} non dà questo flusso insieme agli altri: forse ha '
            'un limite di collegamenti';

  bool _rescuing = false;

  /// Cade il canale grande subito dopo l'apertura di un riquadro: molte
  /// sorgenti, invece di rifiutare il flusso nuovo, chiudono il più vecchio.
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
    // Dopo un passaggio a un'altra variante conta quella che è caduta.
    final id = _provider(main.channel!.primary);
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
      '${v.source.name} ha chiuso il canale grande per aprire questo: forse '
      'permette un solo flusso alla volta',
    );
    // Un attimo, perché la sorgente si accorga che il posto è libero.
    Timer(const Duration(seconds: 1), () {
      _rescuing = false;
      if (!_disposed && main.channel != null) unawaited(main.retryNow());
    });
  }

  /// Un canale già in un riquadro non si apre due volte: si scambia.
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

  /// Il limite dichiarato da un accesso Xtream Codes. Si chiede una volta
  /// sola; per le altre playlist non c'è modo di saperlo.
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
      return null; // non si sa: si prova
    }
  }
}
