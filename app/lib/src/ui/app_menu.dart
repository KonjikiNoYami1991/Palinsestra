// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../key_bindings.dart';
import 'touch_scope.dart';

/// Voci dei menù, descritte una volta sola: su macOS finiscono nella barra
/// di sistema, su Windows e Linux in quella in cima alla finestra.
sealed class MenuEntry {
  const MenuEntry();
}

/// Un comando.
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

  /// `null` = voce spenta: adesso non si può fare.
  final VoidCallback? onSelected;

  /// Segno di spunta (`null` = non è una scelta).
  final bool? checked;

  /// Tasto semplice da ricordare. Lo gestisce la pagina, non il menù.
  final String? hint;

  /// Lettera da premere con Ctrl (⌘ su macOS).
  final LogicalKeyboardKey? shortcut;

  /// Azione della tastiera corrispondente.
  final AppAction? action;

  /// Vale anche con un'altra pagina o una finestra di dialogo davanti.
  final bool anywhere;
}

/// Un menù o un sottomenù. Nel nome, `&` precede la lettera per Alt.
final class MenuGroup extends MenuEntry {
  const MenuGroup(this.label, this.entries);

  final String label;
  final List<MenuEntry> entries;

  String get plainLabel => MenuAcceleratorLabel.stripAcceleratorMarkers(label);

  /// Tutti i comandi, sottomenù compresi.
  Iterable<MenuCommand> get commands => entries.expand(
    (e) => switch (e) {
      final MenuCommand c => [c],
      final MenuGroup g => g.commands,
      _ => const [],
    },
  );
}

/// Linea di separazione.
final class MenuLine extends MenuEntry {
  const MenuLine();
}

/// Voce fornita da macOS (Servizi, Nascondi, Esci…).
final class SystemMenuEntry extends MenuEntry {
  const SystemMenuEntry(this.type);

  final PlatformProvidedMenuItemType type;
}

/// Comando sul testo che si sta scrivendo (solo macOS: altrove bastano le
/// scorciatoie e il clic destro).
final class EditMenuEntry extends MenuEntry {
  const EditMenuEntry(this.label, this.key, this.intent, {this.shift = false});

  final String label;
  final LogicalKeyboardKey key;
  final Intent intent;
  final bool shift;
}

/// Menù "Modifica" e "Finestra" di macOS, uguali in ogni finestra dell'app.
const macEditMenu = MenuGroup('Modifica', [
  EditMenuEntry(
    'Annulla',
    LogicalKeyboardKey.keyZ,
    UndoTextIntent(SelectionChangedCause.keyboard),
  ),
  EditMenuEntry(
    'Ripeti',
    LogicalKeyboardKey.keyZ,
    RedoTextIntent(SelectionChangedCause.keyboard),
    shift: true,
  ),
  MenuLine(),
  EditMenuEntry(
    'Taglia',
    LogicalKeyboardKey.keyX,
    CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
  ),
  EditMenuEntry('Copia', LogicalKeyboardKey.keyC, CopySelectionTextIntent.copy),
  EditMenuEntry(
    'Incolla',
    LogicalKeyboardKey.keyV,
    PasteTextIntent(SelectionChangedCause.keyboard),
  ),
  EditMenuEntry(
    'Seleziona tutto',
    LogicalKeyboardKey.keyA,
    SelectAllTextIntent(SelectionChangedCause.keyboard),
  ),
]);

const macWindowMenu = MenuGroup('Finestra', [
  SystemMenuEntry(PlatformProvidedMenuItemType.minimizeWindow),
  SystemMenuEntry(PlatformProvidedMenuItemType.zoomWindow),
  MenuLine(),
  SystemMenuEntry(PlatformProvidedMenuItemType.arrangeWindowsInFront),
]);

/// Voci in fondo al menù con il nome dell'app.
const macAppEntries = <MenuEntry>[
  SystemMenuEntry(PlatformProvidedMenuItemType.servicesSubmenu),
  MenuLine(),
  SystemMenuEntry(PlatformProvidedMenuItemType.hide),
  SystemMenuEntry(PlatformProvidedMenuItemType.hideOtherApplications),
  SystemMenuEntry(PlatformProvidedMenuItemType.showAllApplications),
  MenuLine(),
  SystemMenuEntry(PlatformProvidedMenuItemType.quit),
];

/// Il sistema ha una barra dei menù sua, fuori dalla finestra.
bool get systemMenuBar => defaultTargetPlatform == TargetPlatform.macOS;

/// La barra dei menù sta dentro la finestra.
bool get windowMenuBar =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux;

/// Tasto da scrivere accanto a una voce: il primo che c'è su una tastiera
/// comune, non quelli dei telecomandi.
String? keyboardHint(List<LogicalKeyboardKey> keys) {
  final common = RegExp(r'^(F\d+|Page Up|Page Down|Home|End|Insert|Delete)$');
  for (final k in keys) {
    if (isTypingKey(k) || common.hasMatch(k.keyLabel)) return keyName(k);
  }
  return null;
}

/// Mette [menus] al posto giusto per il sistema, attorno a [child]. Su
/// telefoni e TV non c'è nessuna barra.
class AppMenuBar extends StatefulWidget {
  const AppMenuBar({
    super.key,
    required this.menus,
    required this.child,
    this.visible = true,
  });

  final List<MenuGroup> menus;

  /// `false` quando la finestra mostra solo il video.
  final bool visible;
  final Widget child;

  @override
  State<AppMenuBar> createState() => _AppMenuBarState();
}

class _AppMenuBarState extends State<AppMenuBar> {
  // Menù di sistema: si rimandano a macOS solo se cambia qualcosa che si
  // vede, altrimenti si chiuderebbero mentre li si legge.
  String? _signature;
  List<PlatformMenuItem> _system = const [];
  List<MenuCommand> _commands = const [];

  final _firstMenu = MenuController();
  final _firstFocus = FocusNode(debugLabel: 'Barra dei menù');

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

  /// F10 apre il primo menù, come nelle altre app di Windows e Linux.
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
    // Con un'altra pagina davanti restano solo i comandi che valgono sempre.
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
            // Flutter non passa a macOS né le spunte né i tasti senza ⌘ (che
            // ruberebbero le lettere ai campi di testo): si scrivono.
            label: [
              if (c.checked ?? false) '✓ ',
              c.label,
              if (c.hint case final h? when c.shortcut == null) ' ($h)',
            ].join(),
            shortcut: switch (c.shortcut) {
              final k? => SingleActivator(k, meta: true),
              _ => null,
            },
            // Sempre il comando di adesso, anche se il menù è di prima.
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
        // Con la chiave il video resta lo stesso quando la barra sparisce.
        Expanded(key: const ValueKey('sotto i menù'), child: widget.child),
      ],
    );
  }

  /// Righe basse col mouse, alte quanto un dito col tocco.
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
      // Stesso colore della barra del titolo: sembrano una cosa sola.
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

/// Colore della barra del titolo: su macOS quello della pagina, che le sta
/// subito sotto; altrove quello della barra dei menù.
Color titleBarColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return systemMenuBar ? scheme.surface : scheme.surfaceContainer;
}
