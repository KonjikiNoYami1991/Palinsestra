// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// Kind of source of a playlist.
/// Kind of source: local file, remote link, or derived playlist (logical copy
/// of other playlists, see `derived.dart`: it is not downloaded, it is derived
/// from the parents).
enum SourceKind { file, url, derived }

/// A source of the library: a local file or a remote link. Files and links can
/// be mixed freely in the same library.
class PlaylistSource {
  const PlaylistSource({
    required this.id,
    required this.name,
    required this.kind,
    required this.location,
    this.enabled = true,
    this.priority = 0,
    this.refreshInterval,
    this.userAgent,
    this.adaptive = true,
  });

  /// Stable identifier (it does not change if the user renames the source).
  final String id;
  final String name;
  final SourceKind kind;

  /// Path of the file or URL.
  final String location;
  final bool enabled;

  /// Priority: the **lowest** value comes first (same convention as
  /// `epg_core`). On a tie the order in which the sources are listed applies.
  final int priority;

  /// Update interval; `null` = manual only.
  final Duration? refreshInterval;

  /// User-Agent to use for this source (some servers require it); `null` = the
  /// program's default. It is not a secret: real credentials go in the
  /// keychain, not here.
  final String? userAgent;

  /// Adaptive update (only for links with an interval): learns how often the
  /// playlist really changes and adjusts the interval (see `AdaptiveRefresh`).
  /// Off: always exactly [refreshInterval].
  final bool adaptive;

  /// Copy with some fields changed.
  PlaylistSource copyWith({
    String? name,
    SourceKind? kind,
    String? location,
    bool? enabled,
    int? priority,
    Duration? refreshInterval,
    String? userAgent,
    bool? adaptive,
  }) => PlaylistSource(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    location: location ?? this.location,
    enabled: enabled ?? this.enabled,
    priority: priority ?? this.priority,
    refreshInterval: refreshInterval ?? this.refreshInterval,
    userAgent: userAgent ?? this.userAgent,
    adaptive: adaptive ?? this.adaptive,
  );

  /// True if **what** is downloaded changes (address, type, User-Agent):
  /// a reload is needed. Name, priority and being on or off only change the
  /// view.
  bool sameFetchAs(PlaylistSource o) =>
      o.id == id &&
      o.kind == kind &&
      o.location == location &&
      o.userAgent == userAgent;

  @override
  bool operator ==(Object other) =>
      other is PlaylistSource &&
      sameFetchAs(other) &&
      other.name == name &&
      other.enabled == enabled &&
      other.priority == priority &&
      other.refreshInterval == refreshInterval &&
      other.adaptive == adaptive;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    location,
    enabled,
    priority,
    refreshInterval,
    userAgent,
    adaptive,
  );

  @override
  String toString() => 'PlaylistSource($id, $name, priority $priority)';
}

/// A source together with the M3U document already read.
class LoadedPlaylist {
  const LoadedPlaylist(this.source, this.document);

  final PlaylistSource source;
  final M3uDocument document;
}

/// State of a source's last load (for the Playlist menu and for conditional
/// updates).
final class SourceStatus {
  const SourceStatus({
    this.fetchedUrl,
    this.etag,
    this.lastModified,
    this.fileModified,
    this.fileSize,
    this.checkedAt,
    this.updatedAt,
    this.entries,
    this.error,
    this.errorAt,
    this.nextInterval,
    this.unchanged = 0,
    this.serverFresh,
  });

  /// URL the cached copy comes from (the validators only apply to it).
  final String? fetchedUrl;

  /// HTTP validators of the cached copy.
  final String? etag;
  final String? lastModified;

  /// Modification date and size of the local file at the last read.
  final DateTime? fileModified;
  final int? fileSize;

  /// Last successful check ("not modified" too).
  final DateTime? checkedAt;

  /// Last time the content changed.
  final DateTime? updatedAt;

  /// Number of channels (entries) in the last valid copy.
  final int? entries;

  /// Last error (without credentials) and when; `null` if the last attempt
  /// succeeded.
  final String? error;
  final DateTime? errorAt;

  /// Interval learned by the adaptive update (`null` = not learned yet: the
  /// chosen one applies).
  final Duration? nextInterval;

  /// Consecutive successful checks without changes (0 after a change).
  final int unchanged;

  /// How long the server declared the last response valid for.
  final Duration? serverFresh;

  /// Copy for a failed check: keeps everything and adds the error.
  SourceStatus withError(String message, DateTime at) => SourceStatus(
    fetchedUrl: fetchedUrl,
    etag: etag,
    lastModified: lastModified,
    fileModified: fileModified,
    fileSize: fileSize,
    checkedAt: checkedAt,
    updatedAt: updatedAt,
    entries: entries,
    error: message,
    errorAt: at,
    nextInterval: nextInterval,
    unchanged: unchanged,
    serverFresh: serverFresh,
  );

  @override
  String toString() =>
      'SourceStatus(entries: $entries, checked: $checkedAt, error: $error)';
}
