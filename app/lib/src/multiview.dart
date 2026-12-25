// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/widgets.dart';
import 'package:library_core/library_core.dart';

import 'playback.dart';

/// Come creare i player in più per il multiview e la loro superficie
/// video (libmpv nell'app, finti nei test).
class MultiviewSupport {
  const MultiviewSupport({
    required this.createEngine,
    required this.video,
    this.pluginResolver,
    this.rescue,
  });

  final PlaybackEngine Function() createEngine;

  /// Resolver dei link `plugin://` condiviso con il player principale.
  final PluginResolver? pluginResolver;

  /// Vedi [PlaybackController.rescue].
  final Future<String?> Function(ChannelNode channel)? rescue;
  final Widget Function(BuildContext context, PlaybackEngine engine) video;
}

/// Disposizioni dei riquadri.
enum MultiviewLayout {
  two(2, 'Due affiancati'),
  three(3, 'Uno grande e due piccoli'),
  four(4, 'Griglia 2×2'),
  onePlusThree(4, 'Uno grande e tre piccoli');

  const MultiviewLayout(this.tiles, this.label);
  final int tiles;
  final String label;
}

/// Più canali insieme: un player per riquadro, ognuno con i suoi nuovi
/// tentativi e il failover sicuro (mai su un canale diverso). L'audio esce
/// da un riquadro solo, quello scelto.
class MultiviewSession extends ChangeNotifier {
  MultiviewSession(
    this.support, {
    this._layout = MultiviewLayout.four,
    this.gate,
  }) {
    _fit();
  }

  final MultiviewSupport support;

  /// Cancello per i canali bloccati (controllo parentale), come nel player
  /// principale.
  final Future<bool> Function(ChannelNode)? gate;

  MultiviewLayout _layout;
  final _tiles = <PlaybackController>[];
  int _audio = 0;
  int _selected = 0;
  int? _maximized;
  double _volume = 100;

  MultiviewLayout get layout => _layout;
  List<PlaybackController> get tiles => List.unmodifiable(_tiles);

  /// Riquadro da cui esce l'audio.
  int get audioTile => _audio;

  /// Riquadro scelto (tasti e zapping valgono per lui).
  int get selected => _selected;

  /// Riquadro ingrandito a tutto schermo (`null`: griglia).
  int? get maximized => _maximized;

  set layout(MultiviewLayout l) {
    if (l == _layout) return;
    _layout = l;
    _fit();
    notifyListeners();
  }

  void _fit() {
    while (_tiles.length < _layout.tiles) {
      final p =
          PlaybackController(
              support.createEngine(),
              pluginResolver: support.pluginResolver,
            )
            ..gate = gate
            ..rescue = support.rescue;
      p.addListener(notifyListeners);
      _tiles.add(p);
    }
    while (_tiles.length > _layout.tiles) {
      _close(_tiles.removeLast());
    }
    if (_selected >= _tiles.length) _selected = 0;
    if (_audio >= _tiles.length) _audio = 0;
    if ((_maximized ?? 0) >= _tiles.length) _maximized = null;
    _routeAudio();
  }

  void _close(PlaybackController p) {
    p.removeListener(notifyListeners);
    p.dispose();
    // Il motore si chiude dopo lo stop (che può essere ancora in corso).
    p.engine.stop().whenComplete(p.engine.dispose);
  }

  /// Sceglie il riquadro [i]; con [audio] ne fa anche la sorgente audio.
  void select(int i, {bool audio = true}) {
    if (i < 0 || i >= _tiles.length) return;
    _selected = i;
    if (audio) _audio = i;
    _routeAudio();
    notifyListeners();
  }

  void _routeAudio() {
    for (final (i, t) in _tiles.indexed) {
      t.setVolume(i == _audio ? _volume : 0);
    }
  }

  /// Volume del riquadro con l'audio.
  double get volume => _volume;
  set volume(double v) {
    _volume = v.clamp(0, 100).toDouble();
    _routeAudio();
    notifyListeners();
  }

  Future<void> play(int i, ChannelNode channel) async {
    if (i < 0 || i >= _tiles.length) return;
    await _tiles[i].play(channel);
    _routeAudio();
  }

  /// Ingrandisce il riquadro scelto, o torna alla griglia.
  void toggleMaximized() {
    _maximized = _maximized == null ? _selected : null;
    notifyListeners();
  }

  /// Canali in visione, per riprendere da lì all'uscita.
  ChannelNode? get audioChannel => _tiles[_audio].channel;

  @override
  void dispose() {
    for (final t in _tiles) {
      _close(t);
    }
    _tiles.clear();
    super.dispose();
  }
}
