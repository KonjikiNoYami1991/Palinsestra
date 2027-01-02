// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'playback.dart';
import 'settings.dart';

/// How to create the extra players for multiview and their video surface
/// (libmpv in the app, fakes in the tests).
class MultiviewSupport {
  const MultiviewSupport({
    required this.createEngine,
    required this.video,
    this.pluginResolver,
    this.rescue,
  });

  final PlaybackEngine Function() createEngine;

  /// Resolver of `plugin://` links shared with the main player.
  final PluginResolver? pluginResolver;

  /// See [PlaybackController.rescue].
  final Future<String?> Function(ChannelNode channel)? rescue;
  final Widget Function(BuildContext context, PlaybackEngine engine) video;
}

/// Tile layouts.
enum MultiviewLayout {
  two(2, ('Two side by side', 'Due affiancati')),
  three(3, ('One large and two small', 'Uno grande e due piccoli')),
  four(4, ('2×2 grid', 'Griglia 2×2')),
  onePlusThree(4, ('One large and three small', 'Uno grande e tre piccoli'));

  const MultiviewLayout(this.tiles, this._label);
  final int tiles;
  final (String, String) _label;
  String get label => trPair(_label);
}

/// Several channels together: one player per tile, each with its own retries
/// and safe failover (never to a different channel). The audio comes out of a
/// single tile, the selected one.
class MultiviewSession extends ChangeNotifier {
  MultiviewSession(
    this.support, {
    this._layout = MultiviewLayout.four,
    this.gate,
    this.settings,
  }) {
    _fit();
  }

  final MultiviewSupport support;

  /// Gate for blocked channels (parental control), as in the main player.
  final Future<bool> Function(ChannelNode)? gate;

  /// Preferences for the tiles' players (hardware decoding, languages, data
  /// saving…).
  final AppSettings? settings;

  /// The last request to [gate].
  Future<void> _asking = Future.value();

  /// One at a time: two blocked channels must not ask for the PIN together.
  Future<bool> _ask(ChannelNode channel) {
    final answer = _asking.then(
      (_) async => _tiles.isNotEmpty && (await gate?.call(channel) ?? true),
    );
    _asking = answer.then((_) {}, onError: (_) {});
    return answer;
  }

  MultiviewLayout _layout;
  final _tiles = <PlaybackController>[];
  int _audio = 0;
  int _selected = 0;
  int? _maximized;
  double _volume = 100;

  MultiviewLayout get layout => _layout;
  List<PlaybackController> get tiles => List.unmodifiable(_tiles);

  /// Tile the audio comes from.
  int get audioTile => _audio;

  /// Selected tile (keys and zapping apply to it).
  int get selected => _selected;

  /// Tile enlarged to full screen (`null`: grid).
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
            ..gate = (gate == null ? null : _ask)
            ..saving = (() => settings?.saving)
            ..rescue = support.rescue;
      unawaited(settings?.applyTo(p.engine, small: true));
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
    // The engine closes after the stop (which may still be in progress).
    p.engine.stop().whenComplete(p.engine.dispose);
  }

  /// Selects tile [i]; with [audio] it also makes it the audio source.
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

  /// Volume of the tile with the audio.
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

  /// Enlarges the selected tile, or goes back to the grid.
  void toggleMaximized() {
    _maximized = _maximized == null ? _selected : null;
    notifyListeners();
  }

  /// Channels being watched, to resume from there on exit.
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
