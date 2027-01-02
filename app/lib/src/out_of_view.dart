// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:library_core/library_core.dart' show ChannelNode;

import 'media_library.dart';
import 'pip.dart';
import 'playback.dart';

/// Phones and TVs, when the app is no longer in view (Home, Back, screen off):
/// the connections to the sources are dropped, and on return everything goes on
/// from there. A recording in progress is not touched: it has its own
/// connection.
class OutOfView {
  OutOfView(
    this.players, {
    this.pip,
    this.before,
    this.elsewhere,
    this.interrupted,
  }) {
    _listener = AppLifecycleListener(onHide: hide, onShow: show);
  }

  final Iterable<PlaybackController> Function() players;

  /// The tiles on top of the main channel: closed, and opened again on return.
  final PipSession? pip;

  /// What to save first, while the position can still be read.
  final Future<void> Function()? before;

  /// The channel is playing in another app (YouTube on TVs): that is why this
  /// one is hidden, and picking it up again would send the user back there.
  final bool Function()? elsewhere;

  /// Paused by the system for a moment (a call): not by the user.
  final bool Function()? interrupted;

  late final AppLifecycleListener _listener;
  Future<void> _hiding = Future.value();
  final _tiles = <ChannelNode>{};
  int _turn = 0;

  Future<void> hide() {
    _turn++;
    return _hiding = _hide();
  }

  Future<void> _hide() async {
    final again = interrupted?.call() ?? false;
    final leave = elsewhere?.call() ?? false;
    // Now: a page out of view may say a moment later that it has paused.
    final paused = [for (final p in players()) (p, !again && p.paused)];
    await before?.call();
    for (final t in pip?.tiles ?? const <PipTile>[]) {
      if (t.channel case final c?) _tiles.add(c);
    }
    await pip?.closeAll();
    if (leave) return;
    await Future.wait([
      for (final (p, was) in paused)
        p.suspend(
          // Films and series remember it by themselves.
          position: !MediaLibrary.isMedia(p.channel),
          paused: was,
        ),
    ]);
  }

  Future<void> show() async {
    final turn = ++_turn;
    await _hiding;
    if (turn != _turn) return;
    await Future.wait([for (final p in players()) p.resume()]);
    while (turn == _turn && _tiles.isNotEmpty) {
      final c = _tiles.first;
      _tiles.remove(c);
      await pip?.add(c);
    }
  }

  void dispose() => _listener.dispose();
}
