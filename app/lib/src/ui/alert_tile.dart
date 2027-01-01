// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import 'guide_page.dart' show formatDay, formatTime;

/// Something about the recordings that calls for attention: of this device or
/// of a server.
class AlertTile extends StatelessWidget {
  const AlertTile({
    super.key,
    required this.title,
    required this.text,
    this.at,
    this.urgent = false,
    this.onSeen,
  });

  final String title;
  final String text;
  final DateTime? at;
  final bool urgent;

  /// Not to show it any more (`null` = it goes away when it is solved).
  final VoidCallback? onSeen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        urgent ? Icons.warning_amber : Icons.info_outline,
        color: urgent ? scheme.error : null,
        semanticLabel: urgent ? tr('Warning', 'Attenzione') : null,
      ),
      title: Text(title),
      subtitle: Text(
        [
          text,
          if (at?.toLocal() case final t?) '${formatDay(t)}, ${formatTime(t)}',
        ].join(' · '),
      ),
      trailing: onSeen == null
          ? null
          : IconButton(
              tooltip: tr('Seen: $title', 'Ho visto: $title'),
              onPressed: onSeen,
              icon: const Icon(Icons.check),
            ),
    );
  }
}
