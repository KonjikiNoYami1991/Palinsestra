// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

/// Motore di riproduzione. L'implementazione vera usa libmpv (media_kit);
/// i test ne usano una finta.
abstract interface class PlaybackEngine {
  Future<void> open(String url, {Map<String, String> headers});
  Future<void> stop();
  Future<void> setVolume(double percent);

  /// Errori di apertura o di flusso (messaggi di libmpv).
  Stream<String> get errors;
  Stream<bool> get buffering;
  Future<void> dispose();
}

/// Stato del player per l'interfaccia.
enum PlaybackState { idle, opening, playing, failed }

/// Gestisce cosa si sta guardando e il **failover sicuro**: se una variante
/// non va, passa solo alle varianti dello stesso canale
/// (`ChannelNode.failoverCandidates`), mai a un canale diverso.
class PlaybackController extends ChangeNotifier {
  PlaybackController(this.engine) {
    _subs = [
      engine.errors.listen(_onError),
      engine.buffering.listen((b) {
        if (_state == PlaybackState.opening && !b) {
          _state = PlaybackState.playing;
          notifyListeners();
        }
      }),
    ];
  }

  final PlaybackEngine engine;
  late final List<StreamSubscription<Object?>> _subs;

  ChannelNode? _channel;
  ChannelVariant? _variant;
  final _tried = <VariantKey>{};
  PlaybackState _state = PlaybackState.idle;
  String? _message;
  double _volume = 100;

  ChannelNode? get channel => _channel;
  ChannelVariant? get variant => _variant;
  PlaybackState get state => _state;

  /// Ultimo messaggio per l'utente (errore o failover), senza credenziali.
  String? get message => _message;
  double get volume => _volume;

  /// Guarda [channel], dalla variante preferita (o da [variant]).
  Future<void> play(ChannelNode channel, {ChannelVariant? variant}) async {
    _channel = channel;
    _tried.clear();
    _message = null;
    await _open(variant ?? channel.primary);
  }

  Future<void> stop() async {
    await engine.stop();
    _channel = null;
    _variant = null;
    _state = PlaybackState.idle;
    _message = null;
    notifyListeners();
  }

  Future<void> setVolume(double percent) async {
    _volume = percent.clamp(0, 100).toDouble();
    await engine.setVolume(_volume);
    notifyListeners();
  }

  Future<void> _open(ChannelVariant v) async {
    _variant = v;
    _tried.add(v.key);
    final url = v.entry.streamUrl;
    if (url.toLowerCase().startsWith('plugin://')) {
      // Le playlist WorldLiveTV/Kodi non hanno indirizzi diretti.
      _fail(
        'Questo canale richiede il resolver WorldLiveTV (non ancora '
        'disponibile)',
      );
      return;
    }
    _state = PlaybackState.opening;
    notifyListeners();
    await engine.open(url, headers: _headersOf(v));
  }

  void _onError(String error) {
    final channel = _channel, current = _variant;
    if (channel == null || current == null) return;
    final next = channel
        .failoverCandidates(current)
        .where((c) => !_tried.contains(c.key))
        .firstOrNull;
    if (next == null) {
      _fail('Canale non disponibile');
      return;
    }
    _message = 'Variante non disponibile, passo a: ${next.source.name}';
    unawaited(_open(next));
  }

  void _fail(String message) {
    _state = PlaybackState.failed;
    _message = message;
    notifyListeners();
  }

  /// Intestazioni dichiarate nella playlist (`#EXTVLCOPT`, `tvg-…`):
  /// per ora solo lo User-Agent della sorgente.
  static Map<String, String> _headersOf(ChannelVariant v) => {
    'User-Agent': ?v.source.userAgent,
  };

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
