// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart' show Protection;
import 'package:material_ui/material_ui.dart';

/// Mark of a channel protected by DRM: padlock and «DRM», full; «DRM?», only
/// outlined, if it is not known until it is opened. Nothing if it is free.
class DrmBadge extends StatelessWidget {
  const DrmBadge(this.protection, {super.key, this.color});

  final Protection protection;

  /// Of the text next to it, on rows with a background of their own.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final mark = protection.mark;
    if (mark == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final sure = protection == Protection.protected;
    final line = color ?? scheme.onSurfaceVariant;
    // Full = the row's colours swapped: it stands out on any background.
    final ink = !sure
        ? line
        : ThemeData.estimateBrightnessForColor(line) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Semantics(
      label: protection.explanation,
      child: Tooltip(
        message: protection.explanation,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: sure ? line : null,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sure) ...[
                  Icon(Icons.lock, size: 11, color: ink),
                  const SizedBox(width: 2),
                ],
                Text(
                  mark,
                  maxLines: 1,
                  style: TextStyle(
                    color: ink,
                    fontSize: 11,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
