// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../key_bindings.dart';
import 'touch_scope.dart';

/// Menu entries, described only once: on macOS they end up in the system bar,
/// on Windows and Linux in the one at the top of the window.
sealed class MenuEntry {
  const MenuEntry();
}

/// A command.
final class MenuCommand extends MenuEntry {
  const MenuCommand(
    this.label,
    this.onSelected, {
    this.checked,
    this.hint,
    this.shortcut,
    this.action,
    this.anywhere = false,
  });

  final String label;

  /// `null` = entry disabled: it cannot be done now.
  final VoidCallback? onSelected;

  /// Check mark (`null` = it is not a choice).
  final bool? checked;

  /// Plain key to remember. The page handles it, not the menu.
  final String? hint;

  /// Letter to press with Ctrl (⌘ on macOS).
  final LogicalKeyboardKey? shortcut;

  /// Corresponding keyboard action.
  final AppAction? action;

  /// It also works with another page or a dialog in front.
  final bool anywhere;
}

/// A menu or submenu. In the name, `&` precedes the Alt letter.
final class MenuGroup extends MenuEntry {
  const MenuGroup(this.label, this.entries);

  final String label;
  final List<MenuEntry> entries;

  String get plainLabel => MenuAcceleratorLabel.stripAcceleratorMarkers(label);

  /// All the commands, submenus included.
  Iterable<MenuCommand> get commands => entries.expand(
    (e) => switch (e) {
      final MenuCommand c => [c],
      final MenuGroup g => g.commands,
      _ => const [],
    },
  );
}

/// Separator line.
final class MenuLine extends MenuEntry {
  const MenuLine();
}

/// Entry provided by macOS (Services, Hide, Quit…).
final class SystemMenuEntry extends MenuEntry {
  const SystemMenuEntry(this.type);

  final PlatformProvidedMenuItemType type;
}

/// Command on the text being typed (macOS only: elsewhere shortcuts and the
/// right click are enough).
final class EditMenuEntry extends MenuEntry {
  const EditMenuEntry(this.label, this.key, this.intent, {this.shift = false});

  final String label;
  final LogicalKeyboardKey key;
  final Intent intent;
  final bool shift;
}

/// macOS "Edit" and "Window" menus, the same in every window of the app.
MenuGroup get macEditMenu => MenuGroup(tr('Edit', 'Modifica'), [
  EditMenuEntry(
    tr('Undo', 'Annulla'),
    LogicalKeyboardKey.keyZ,
    const UndoTextIntent(SelectionChangedCause.keyboard),
  ),
  EditMenuEntry(
    tr('Redo', 'Ripeti'),
    LogicalKeyboardKey.keyZ,
    const RedoTextIntent(SelectionChangedCause.keyboard),
    shift: true,
  ),
  const MenuLine(),
  EditMenuEntry(
    tr('Cut', 'Taglia'),
    LogicalKeyboardKey.keyX,
    const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
  ),
  EditMenuEntry(
    tr('Copy', 'Copia'),
    LogicalKeyboardKey.keyC,
    CopySelectionTextIntent.copy,
  ),
  EditMenuEntry(
    tr('Paste', 'Incolla'),
    LogicalKeyboardKey.keyV,
    const PasteTextIntent(SelectionChangedCause.keyboard),
  ),
  EditMenuEntry(
    tr('Select all', 'Seleziona tutto'),
    LogicalKeyboardKey.keyA,
    const SelectAllTextIntent(SelectionChangedCause.keyboard),
  ),
]);

MenuGroup get macWindowMenu => MenuGroup(tr('Window', 'Finestra'), [
  const SystemMenuEntry(PlatformProvidedMenuItemType.minimizeWindow),
  const SystemMenuEntry(PlatformProvidedMenuItemType.zoomWindow),
  const MenuLine(),
  const SystemMenuEntry(PlatformProvidedMenuItemType.arrangeWindowsInFront),
]);

/// Entries at the bottom of the menu with the app's name.
const macAppEntries = <MenuEntry>[
  SystemMenuEntry(PlatformProvidedMenuItemType.servicesSubmenu),
  MenuLine(),
  SystemMenuEntry(PlatformProvidedMenuItemType.hide),
  SystemMenuEntry(PlatformProvidedMenuItemType.hideOtherApplications),
  SystemMenuEntry(PlatformProvidedMenuItemType.showAllApplications),
  MenuLine(),
  SystemMenuEntry(PlatformProvidedMenuItemType.quit),
];

/// The system has a menu bar of its own, outside the window.
bool get systemMenuBar => defaultTargetPlatform == TargetPlatform.macOS;

/// The menu bar is inside the window.
bool get windowMenuBar =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux;

/// Key to write next to an entry: the first one found on a common keyboard, not
/// those of remote controls.
String? keyboardHint(List<LogicalKeyboardKey> keys) {
  final common = RegExp(r'^(F\d+|Page Up|Page Down|Home|End|Insert|Delete)$');
  for (final k in keys) {
    if (isTypingKey(k) || common.hasMatch(k.keyLabel)) return keyName(k);
  }
  return null;
}

/// Puts [menus] in the right place for the system, around [child]. On phones
/// and TVs there is no bar at all.
class AppMenuBar extends StatefulWidget {
  const AppMenuBar({
    super.key,
    required this.menus,
    required this.child,
    this.visible = true,
  });

  final List<MenuGroup> menus;

  /// `false` when the window only shows the video.
  final bool visible;
  final Widget child;

  @override
  State<AppMenuBar> createState() => _AppMenuBarState();
}

class _AppMenuBarState extends State<AppMenuBar> {
  // System menus: they are sent to macOS again only if something visible
  // changes, otherwise they would close while being read.
  String? _signature;
  List<PlatformMenuItem> _system = const [];
  List<MenuCommand> _commands = const [];

  final _firstMenu = MenuController();
  final _firstFocus = FocusNode(debugLabel: tr('Menu bar', 'Barra dei menù'));

  @override
  void initState() {
    super.initState();
    if (windowMenuBar) HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _firstFocus.dispose();
    super.dispose();
  }

  /// F10 opens the first menu, as in other Windows and Linux apps.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.f10 ||
        !widget.visible ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    if (_firstMenu.isOpen) {
      _firstMenu.close();
    } else {
      _firstFocus.requestFocus();
      _firstMenu.open();
    }
    return true;
  }

  void _updateSystem() {
    // With another page in front only the commands that always work remain.
    final front = ModalRoute.of(context)?.isCurrent ?? true;
    bool enabled(MenuCommand c) =>
        c.onSelected != null && (front || c.anywhere);
    _commands = [for (final m in widget.menus) ...m.commands];
    String describe(MenuEntry e) => switch (e) {
      final MenuCommand c =>
        '${c.label}|${c.checked}|${c.hint}|${enabled(c)}|${c.shortcut?.keyId}',
      final MenuGroup g => '${g.label}{${g.entries.map(describe).join('\n')}}',
      MenuLine() => '-',
      final SystemMenuEntry s => s.type.name,
      final EditMenuEntry t => t.label,
    };
    final signature = widget.menus.map(describe).join('\n');
    if (signature == _signature) return;
    _signature = signature;
    var next = 0;
    late final List<PlatformMenuItem> Function(List<MenuEntry>) convert;
    PlatformMenuItem one(MenuEntry e) {
      switch (e) {
        case final MenuCommand c:
          final i = next++;
          return PlatformMenuItem(
            // Flutter does not pass macOS the check marks nor the keys without
            // ⌘ (which would steal letters from text fields): they are written
            // out.
            label: [
              if (c.checked ?? false) '✓ ',
              c.label,
              if (c.hint case final h? when c.shortcut == null) ' ($h)',
            ].join(),
            shortcut: switch (c.shortcut) {
              final k? => SingleActivator(k, meta: true),
              _ => null,
            },
            // Always the current command, even if the menu is from before.
            onSelected: enabled(c)
                ? () => _commands[i].onSelected?.call()
                : null,
          );
        case final MenuGroup g:
          return g.entries.isEmpty
              ? PlatformMenuItem(label: g.plainLabel)
              : PlatformMenu(label: g.plainLabel, menus: convert(g.entries));
        case final SystemMenuEntry s:
          return PlatformProvidedMenuItem(type: s.type);
        case final EditMenuEntry t:
          return PlatformMenuItem(
            label: t.label,
            shortcut: SingleActivator(t.key, meta: true, shift: t.shift),
            onSelectedIntent: t.intent,
          );
        case MenuLine():
          throw StateError('Le linee dividono i gruppi');
      }
    }

    convert = (entries) {
      final groups = <List<PlatformMenuItem>>[[]];
      for (final e in entries) {
        if (e is MenuLine) {
          groups.add([]);
        } else {
          groups.last.add(one(e));
        }
      }
      return [
        for (final g in groups)
          if (g.isNotEmpty) PlatformMenuItemGroup(members: g),
      ];
    };
    _system = [for (final m in widget.menus) one(m)];
  }

  @override
  Widget build(BuildContext context) {
    if (systemMenuBar) {
      _updateSystem();
      return PlatformMenuBar(menus: _system, child: widget.child);
    }
    if (!windowMenuBar) return widget.child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.visible) _bar(context),
        // With the key the video stays the same when the bar disappears.
        Expanded(key: const ValueKey('sotto i menù'), child: widget.child),
      ],
    );
  }

  /// Low rows with the mouse, finger-high with touch.
  static ButtonStyle _style(BuildContext context, double width, double side) =>
      ButtonStyle(
        minimumSize: WidgetStatePropertyAll(
          Size(width, TouchScope.of(context) ? 56 : 36),
        ),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: side)),
        visualDensity: VisualDensity.compact,
      );

  static ButtonStyle _item(BuildContext context) => _style(context, 220, 12);

  Widget _bar(BuildContext context) => MenuBar(
    key: const Key('menu-bar'),
    style: MenuStyle(
      // Same colour as the title bar: they look like one thing.
      backgroundColor: WidgetStatePropertyAll(titleBarColor(context)),
      elevation: const WidgetStatePropertyAll(0),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 4),
      ),
    ),
    children: [
      for (final (i, m) in widget.menus.indexed)
        SubmenuButton(
          controller: i == 0 ? _firstMenu : null,
          focusNode: i == 0 ? _firstFocus : null,
          style: _style(context, 48, 10),
          menuChildren: [for (final e in m.entries) _entry(context, e)],
          child: MenuAcceleratorLabel(m.label),
        ),
    ],
  );

  Widget _entry(BuildContext context, MenuEntry e) => switch (e) {
    MenuLine() => const Divider(height: 9),
    final MenuGroup g => SubmenuButton(
      style: _item(context),
      leadingIcon: const SizedBox(width: 18),
      menuChildren: [for (final x in g.entries) _entry(context, x)],
      child: Text(g.plainLabel),
    ),
    final MenuCommand c => MenuItemButton(
      style: _item(context),
      onPressed: c.onSelected,
      leadingIcon: SizedBox(
        width: 18,
        child: c.checked ?? false ? const Icon(Icons.check, size: 18) : null,
      ),
      trailingIcon: switch ((c.shortcut, c.hint)) {
        (final k?, _) => _Hint('Ctrl+${k.keyLabel}'),
        (_, final h?) => _Hint(h),
        _ => null,
      },
      child: c.checked == null
          ? Text(c.label)
          : Semantics(checked: c.checked, child: Text(c.label)),
    ),
    SystemMenuEntry() || EditMenuEntry() => const SizedBox.shrink(),
  };
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 24),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// Title bar colour: on macOS that of the page, which is right below it;
/// elsewhere that of the menu bar.
Color titleBarColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return systemMenuBar ? scheme.surface : scheme.surfaceContainer;
}
