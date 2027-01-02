// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:storage_core/storage_core.dart'
    show FtpException, NetworkOptions, RetryBackoff;
import 'package:storage_core/language.dart';

import 'store.dart';
import 'updater.dart';

/// Real request for a URL source: address with the credentials already
/// replaced, headers, and secret values to remove from messages.
final class EpgRequest {
  const EpgRequest(
    this.url, {
    this.headers = const {},
    this.secrets = const [],
  });

  final Uri url;
  final Map<String, String> headers;
  final Iterable<String> secrets;
}

/// Prepares the request of a source (e.g. replaces `{{password}}` with the
/// keychain value).
typedef EpgRequestResolver = FutureOr<EpgRequest> Function(EpgFeed feed);

/// Outcome of a round of the [EpgScheduler].
final class EpgRefreshEvent {
  const EpgRefreshEvent({
    required this.updated,
    required this.errors,
    this.pruned = 0,
    this.logos = false,
  });

  /// Sources with new data imported in this round.
  final Set<String> updated;

  /// Errors of this round (without credentials). The previous data stays.
  final Map<String, String> errors;

  /// Old programmes deleted ([EpgScheduler.keepPast]).
  final int pruned;

  /// Other channel logos have arrived.
  final bool logos;

  /// The guide must be redrawn.
  bool get guideChanged => updated.isNotEmpty || pruned > 0 || logos;

  @override
  String toString() =>
      'EpgRefreshEvent(updated: $updated, errors: ${errors.keys}, pruned: '
      '$pruned)';
}

/// Keeps the guide up to date: it reads the configured sources
/// (`EpgStore.saveFeed`) and at every round (every [tick], or with
/// [refreshNow]) updates only those that need it:
/// - **URL:** never downloaded, address changed or interval expired
///   (conditional request: with `304` nothing is downloaded);
/// - **file:** modification date or size changed.
///
/// If an address does not answer the other ones of the same guide are tried
/// ([EpgFeed.mirrors]). A source that fails keeps its previous data and is retried with a growing
/// wait ([backoff]). Imports are one at a time and rounds do not overlap. After the
/// updates, programmes that ended more than [keepPast] ago are deleted.
final class EpgScheduler {
  EpgScheduler({
    required this.store,
    required this.updater,
    this.tick = const Duration(minutes: 1),
    this.backoff = const RetryBackoff(base: Duration(minutes: 5)),
    this.keepPast = const Duration(days: 8),
    EpgRequestResolver? resolve,
    this.route,
    this.onError,
    DateTime Function()? clock,
  }) : _resolve = resolve ?? _plain,
       _now = clock ?? (() => DateTime.now().toUtc());

  final EpgStore store;
  final EpgUpdater updater;
  final Duration tick;
  final RetryBackoff backoff;

  /// How much of the past to keep in the guide (`null`: everything). Enough for
  /// the whole of yesterday and for a week of catch-up.
  final Duration? keepPast;

  /// On whose behalf a source is downloaded (see `NetworkOptions.via`).
  final List<String> Function(String feedName)? route;

  /// Every error of an update, as it is (a damaged archive, for example).
  final void Function(Object error)? onError;

  final EpgRequestResolver _resolve;
  final DateTime Function() _now;
  final _events = StreamController<EpgRefreshEvent>.broadcast();
  final _seen = <String, EpgFeed>{};
  final _failures = <String, int>{};
  final _retryAt = <String, DateTime>{};
  DateTime? _lastPrune;
  Timer? _timer;
  bool _disposed = false;
  Future<EpgRefreshEvent>? _running;
  Future<void>? _cleaning;

  static EpgRequest _plain(EpgFeed f) => EpgRequest(Uri.parse(f.location));

  /// Old programmes are cleaned up at most once in a while, even without
  /// updates.
  static const _pruneEvery = Duration(hours: 1);

  /// Events of every round (broadcast).
  Stream<EpgRefreshEvent> get events => _events.stream;

  /// When a source in error will be retried (`null` if not in error).
  DateTime? retryAt(String name) => _retryAt[name];

  bool get isRunning => _timer != null;

  /// First round at once, then one every [tick].
  Future<EpgRefreshEvent> start() {
    _timer ??= Timer.periodic(tick, (_) => refresh());
    return refresh();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Stops the scheduler and closes [events]. The update in progress is given up:
  /// the guide keeps the data of before, and is read again next time.
  Future<void> dispose() async {
    stop();
    _disposed = true;
    if (_running != null || _cleaning != null) updater.abort();
    await _running;
    await _cleaning;
    await _events.close();
  }

  /// Automatic round: only what is needed, respecting the waits after errors.
  Future<EpgRefreshEvent> refresh() => _run(force: false, only: null);

  /// "Update now", for one source ([name]) or all: it ignores intervals and
  /// waits, and downloads without a conditional request.
  Future<EpgRefreshEvent> refreshNow({String? name}) =>
      _run(force: true, only: name);

  Future<EpgRefreshEvent> _run({
    required bool force,
    required String? only,
  }) async {
    while (_running != null) {
      await _running;
    }
    final run = _doRun(force: force, only: only);
    _running = run;
    try {
      return await run;
    } finally {
      _running = null;
      _clean();
    }
  }

  /// Deletes what nobody sees any more, on its own: it can take minutes, and
  /// whoever presses "Update now" must not wait for it.
  void _clean() {
    if (_disposed || _cleaning != null) return;
    _cleaning = store
        .purge()
        .onError((e, _) => onError?.call(e!))
        .whenComplete(() => _cleaning = null);
  }

  Future<EpgRefreshEvent> _doRun({
    required bool force,
    required String? only,
  }) async {
    final now = _now();
    final updated = <String>{};
    final errors = <String, String>{};
    final feeds = store.feeds();
    final names = {for (final f in feeds) f.name};
    for (final gone in _seen.keys.where((n) => !names.contains(n)).toList()) {
      _seen.remove(gone);
      _failures.remove(gone);
      _retryAt.remove(gone);
    }

    for (final feed in feeds) {
      if (_disposed) break;
      if (only != null && feed.name != only) continue;
      // Removed while the previous ones were being downloaded.
      if (_isGone(feed)) continue;
      final before = _seen[feed.name];
      _seen[feed.name] = feed;
      // Address or type changed during the session: at once, without waiting.
      final fresh =
          force ||
          (before != null &&
              (before.kind != feed.kind || before.location != feed.location));
      final wait = _retryAt[feed.name];
      if (!fresh && wait != null && now.isBefore(wait)) continue;
      if (!fresh && !await _due(feed, now)) continue;

      EpgRequest? request;
      try {
        final EpgUpdateResult result;
        switch (feed.kind) {
          case EpgFeedKind.file:
            result = await updater.importFile(
              feed.name,
              feed.location,
              force: force,
            );
          case EpgFeedKind.url:
            request = await _resolve(feed);
            result = await _download(feed, request, force: force);
        }
        _failures.remove(feed.name);
        _retryAt.remove(feed.name);
        // Removed during its own download: its programmes must not come back.
        if (_isGone(feed)) {
          store.removeSource(feed.name);
          continue;
        }
        if (result.status == EpgUpdateStatus.updated) updated.add(feed.name);
      } catch (e) {
        // Not an error of the guide.
        if (_disposed) break;
        onError?.call(e);
        if (_isGone(feed)) continue;
        final message = _describe(e, feed, request);
        store.markFailed(feed.name, message);
        errors[feed.name] = message;
        final n = (_failures[feed.name] ?? 0) + 1;
        _failures[feed.name] = n;
        _retryAt[feed.name] = now.add(backoff.after(n));
      }
    }

    var pruned = 0;
    if (keepPast case final keep? when !_disposed) {
      final last = _lastPrune;
      if (updated.isNotEmpty ||
          last == null ||
          !now.isBefore(last.add(_pruneEvery))) {
        pruned = await store.pruneBefore(now.subtract(keep));
        _lastPrune = now;
      }
    }

    final event = EpgRefreshEvent(
      updated: updated,
      errors: errors,
      pruned: pruned,
    );
    if (!_events.isClosed) _events.add(event);
    return event;
  }

  bool _isGone(EpgFeed feed) => store.sourceInfo(feed.name)?.feed == null;

  /// From the first address that works. The credentials are only for the main
  /// one; if none works the error is the main one's.
  Future<EpgUpdateResult> _download(
    EpgFeed feed,
    EpgRequest main, {
    required bool force,
  }) async {
    Future<EpgUpdateResult> from(EpgRequest r, String saved) =>
        NetworkOptions.via(
          route?.call(feed.name) ?? const [],
          () => updater.update(
            feed.name,
            r.url,
            force: force,
            savedUrl: saved,
            headers: r.headers,
          ),
        );
    try {
      return await from(main, feed.location);
    } on Object {
      for (final other in feed.mirrors) {
        if (_disposed) break;
        try {
          return await from(EpgRequest(Uri.parse(other)), other);
        } on Object {
          // On to the next one.
        }
      }
      rethrow;
    }
  }

  Future<bool> _due(EpgFeed feed, DateTime now) async {
    final info = store.sourceInfo(feed.name);
    switch (feed.kind) {
      case EpgFeedKind.file:
        // `null`: file gone; try anyway so the error is recorded.
        try {
          return await updater.fileChanged(feed.name, feed.location) ?? true;
        } on TimeoutException {
          return true;
        }
      case EpgFeedKind.url:
        final checked = info?.checkedAt;
        if (checked == null ||
            info!.importedAt == null ||
            info.url != feed.location && !feed.mirrors.contains(info.url)) {
          return true;
        }
        final every = feed.refreshInterval;
        return every != null &&
            !now.isBefore(
              checked.add(NetworkOptions.interval(feed.location, every)),
            );
    }
  }

  /// Error message without credentials.
  static String _describe(Object e, EpgFeed feed, EpgRequest? request) {
    var text = switch (e) {
      EpgHttpException(:final statusCode) => 'HTTP $statusCode',
      FtpException() => e.toString(),
      TimeoutException() => tr(
        'No data from the server',
        'Nessun dato dal server',
      ),
      SocketException(:final message, :final osError) => tr(
        'Network: ${osError?.message ?? message}',
        'Rete: ${osError?.message ?? message}',
      ),
      // On Windows a refused connection can arrive like this.
      OSError(:final message) => tr('Network: $message', 'Rete: $message'),
      HandshakeException() => tr(
        'TLS/certificate error',
        'Errore TLS/certificato',
      ),
      HttpException(:final message) => 'HTTP: $message',
      FileSystemException(:final message, :final osError) =>
        'File: ${osError?.message ?? message}',
      FormatException(:final message) => tr(
        'Invalid XMLTV: $message',
        'XMLTV non valido: $message',
      ),
      StateError(:final message) => message,
      _ => e.runtimeType.toString(),
    };
    if (request != null) {
      text = text.replaceAll(request.url.toString(), feed.location);
      final secrets = {
        for (final s in request.secrets)
          if (s.length >= 3) ...[s, Uri.encodeComponent(s)],
      }.toList()..sort((a, b) => b.length.compareTo(a.length));
      for (final s in secrets) {
        text = text.replaceAll(s, '***');
      }
    }
    return text;
  }
}
