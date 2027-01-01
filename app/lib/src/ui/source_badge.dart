// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';

/// Mark of where a channel comes from: the service whose player shows it
/// (YouTube, Twitch), or the playlist, only when there are several.
class SourceBadge extends StatelessWidget {
  SourceBadge.service(ChannelVariant v, {super.key, this.color})
    : text = v.service?.label,
      playlist = false;

  SourceBadge.playlist(
    ChannelVariant v,
    LibraryController library, {
    super.key,
    this.color,
  }) : text = playlistOf(v, library),
       playlist = true;

  final String? text;
  final bool playlist;

  /// Of the text next to it, on rows with a background of their own.
  final Color? color;

  /// Playlist worth showing for [v]; `null` if there is only one.
  static String? playlistOf(ChannelVariant v, LibraryController library) =>
      v.entry.attribute(ChannelVariant.originAttribute) != null ||
          library.sources.where((s) => s.enabled).length > 1
      ? v.origin
      : null;

  @override
  Widget build(BuildContext context) {
    final name = text;
    if (name == null || name.isEmpty) return const SizedBox.shrink();
    final line = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final label = playlist
        ? tr('From the playlist $name', 'Dalla playlist $name')
        : tr(
            'On $name, with its official player',
            'Su $name, col suo lettore ufficiale',
          );
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 120),
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: line,
                fontSize: 11,
                height: 1.2,
                fontWeight: playlist ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
