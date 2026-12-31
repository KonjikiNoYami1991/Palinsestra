// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_menu.dart';

/// Entries of a context menu: the value is what they do.
typedef ContextItems = List<PopupMenuEntry<VoidCallback>>;

/// Opens a menu at point [at] (global) and runs the chosen entry.
Future<void> showContextMenu(
  BuildContext context,
  Offset at,
  ContextItems items,
) async {
  if (items.isEmpty) return;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final action = await showMenu<VoidCallback>(
    context: context,
    position: RelativeRect.fromRect(
      overlay.globalToLocal(at) & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: items,
  );
  action?.call();
}

/// An entry; [run] `null` = it cannot be done now.
PopupMenuItem<VoidCallback> contextItem(
  String label,
  VoidCallback? run, {
  Key? key,
  String? hint,
}) => PopupMenuItem(
  key: key,
  enabled: run != null,
  value: run,
  child: hint == null || hint.isEmpty
      ? Text(label)
      : Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 24),
            Text(hint, style: const TextStyle(fontSize: 12)),
          ],
        ),
);

/// The right-click menu of an area.
///
/// It is a gesture, not a listener: with two areas one inside the other only
/// the innermost answers. [onLongPress] is for when what lies below does not
/// already have a long press of its own.
class ContextArea extends StatelessWidget {
  const ContextArea({
    super.key,
    this.items,
    this.itemsAt,
    required this.child,
    this.longPress = false,
  }) : assert(items != null || itemsAt != null, 'Servono le voci');

  /// Asked for when it opens: the entries tell how things stand now.
  final ContextItems Function()? items;

  /// Like [items], for those that need the point (submenus).
  final ContextItems Function(Offset at)? itemsAt;
  final bool longPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void open(Offset at) =>
        unawaited(showContextMenu(context, at, items?.call() ?? itemsAt!(at)));
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onSecondaryTapUp: (d) => open(d.globalPosition),
      onLongPressStart: longPress ? (d) => open(d.globalPosition) : null,
      child: child,
    );
  }
}

/// The same entries as the app's menus, in a context menu: disabled ones are
/// left out, submenus open in place of the menu.
ContextItems contextEntries(
  BuildContext context,
  Offset at,
  List<MenuEntry> entries,
) {
  final out = <PopupMenuEntry<VoidCallback>>[];
  for (final e in entries) {
    switch (e) {
      case MenuCommand(:final onSelected?, :final checked):
        out.add(
          checked == null
              ? contextItem(e.label, onSelected, hint: e.hint)
              : CheckedPopupMenuItem(
                  value: onSelected,
                  checked: checked,
                  child: Text(e.label),
                ),
        );
      case MenuGroup(:final entries):
        final inside = contextEntries(context, at, entries);
        if (inside.isEmpty) continue;
        out.add(
          PopupMenuItem(
            value: () {
              if (context.mounted) {
                unawaited(showContextMenu(context, at, inside));
              }
            },
            child: Row(
              children: [
                Expanded(child: Text(e.plainLabel)),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
        );
      case MenuLine():
        // Never at the top, nor two in a row.
        if (out.isNotEmpty && out.last is! PopupMenuDivider) {
          out.add(const PopupMenuDivider());
        }
      default:
    }
  }
  if (out.lastOrNull is PopupMenuDivider) out.removeLast();
  return out;
}
