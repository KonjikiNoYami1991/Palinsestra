// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_menu.dart';

/// Voci di un menù contestuale: il valore è ciò che fanno.
typedef ContextItems = List<PopupMenuEntry<VoidCallback>>;

/// Apre un menù nel punto [at] (globale) ed esegue la voce scelta.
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

/// Una voce; [run] `null` = adesso non si può fare.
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

/// Il menù del tasto destro di una zona.
///
/// È un gesto, non un ascolto: con due zone una dentro l'altra risponde solo
/// quella più interna. [onLongPress] serve dove chi sta sotto non ha già una
/// pressione lunga sua.
class ContextArea extends StatelessWidget {
  const ContextArea({
    super.key,
    this.items,
    this.itemsAt,
    required this.child,
    this.longPress = false,
  }) : assert(items != null || itemsAt != null, 'Servono le voci');

  /// Chiesto quando si apre: le voci dicono come stanno le cose adesso.
  final ContextItems Function()? items;

  /// Come [items], per chi ha bisogno del punto (sottomenù).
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

/// Le stesse voci dei menù dell'app, in un menù contestuale: quelle spente non
/// ci sono, i sottomenù si aprono al posto del menù.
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
        // Mai in cima, né due di fila.
        if (out.isNotEmpty && out.last is! PopupMenuDivider) {
          out.add(const PopupMenuDivider());
        }
      default:
    }
  }
  if (out.lastOrNull is PopupMenuDivider) out.removeLast();
  return out;
}
