// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../key_bindings.dart';
import 'app_menu.dart';

/// Pannello a destra con le voci di [entries], per il telecomando: frecce, OK
/// per scegliere o entrare in un sottomenù, Indietro (o ←) per uscirne.
///
/// Le voci spente non si mostrano. Una voce con la spunta si può cambiare più
/// volte senza uscire; le altre chiudono il pannello.
Future<void> showTvMenu(
  BuildContext context, {
  required String title,
  required List<MenuEntry> Function() entries,
}) async {
  final chosen = await showGeneralDialog<VoidCallback>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Chiudi il menù',
    barrierColor: Colors.black38,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, _) => Align(
      alignment: Alignment.centerRight,
      child: _TvMenu(title: title, entries: entries),
    ),
  );
  chosen?.call();
}

/// [entries] senza ciò che adesso non si può fare, né le azioni [without].
List<MenuEntry> usableEntries(
  List<MenuEntry> entries, {
  Set<AppAction> without = const {},
}) => [
  for (final e in entries)
    switch (e) {
      MenuCommand(:final onSelected, :final action)
          when onSelected == null || without.contains(action) =>
        null,
      MenuCommand() => e,
      MenuGroup(:final label, :final entries) => switch (usableEntries(
        entries,
        without: without,
      )) {
        [] => null,
        final inside => MenuGroup(label, inside),
      },
      _ => null,
    },
].nonNulls.toList();

class _TvMenu extends StatefulWidget {
  const _TvMenu({required this.title, required this.entries});

  final String title;
  final List<MenuEntry> Function() entries;

  @override
  State<_TvMenu> createState() => _TvMenuState();
}

class _TvMenuState extends State<_TvMenu> {
  /// Sottomenù aperti, e in ognuno la voce da cui si riparte.
  final _path = <String>[];
  final _from = <int>[0];
  final _start = FocusNode(debugLabel: 'Prima voce del menù');

  @override
  void initState() {
    super.initState();
    _focus();
  }

  @override
  void dispose() {
    _start.dispose();
    _scroll.dispose();
    super.dispose();
  }

  var _scroll = ScrollController();

  /// Un altro livello del menù: si riparte dalla sua voce.
  void _reopen() {
    final old = _scroll, from = _from.last;
    _scroll = ScrollController(
      initialScrollOffset: from < 6 ? 0 : (from - 4) * 48.0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _focus();
  }

  void _focus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _start.requestFocus();
  });

  void _enter(int index, MenuGroup g) {
    setState(() {
      _from
        ..last = index
        ..add(0);
      _path.add(g.label);
      _reopen();
    });
  }

  void _leave() {
    if (_path.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _path.removeLast();
      _from.removeLast();
      _reopen();
    });
  }

  void _choose(MenuCommand c) {
    if (c.checked == null) {
      Navigator.of(context).pop(c.onSelected);
      return;
    }
    setState(c.onSelected!);
  }

  @override
  Widget build(BuildContext context) {
    var entries = usableEntries(widget.entries());
    for (final label in _path) {
      entries =
          entries
              .whereType<MenuGroup>()
              .where((g) => g.label == label)
              .firstOrNull
              ?.entries ??
          const [];
    }
    final t = Theme.of(context).textTheme;
    final from = _from.last.clamp(0, entries.isEmpty ? 0 : entries.length - 1);
    return PopScope(
      canPop: _path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): _leave,
          const SingleActivator(LogicalKeyboardKey.arrowRight): () {},
          const SingleActivator(LogicalKeyboardKey.escape): _leave,
          for (final k in optionKeys)
            SingleActivator(k): () => Navigator.of(context).pop(),
        },
        child: Material(
          key: const Key('tv-menu'),
          child: SizedBox(
            width: 360,
            height: double.infinity,
            child: SafeArea(
              left: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      _path.isEmpty
                          ? widget.title
                          : MenuAcceleratorLabel.stripAcceleratorMarkers(
                              _path.last,
                            ),
                      style: t.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      key: ValueKey(_path.join('\n')),
                      padding: EdgeInsets.zero,
                      controller: _scroll,
                      itemExtent: 48,
                      itemCount: entries.length,
                      itemBuilder: (context, i) => switch (entries[i]) {
                        final MenuGroup g => ListTile(
                          focusNode: i == from ? _start : null,
                          title: Text(
                            g.plainLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _enter(i, g),
                        ),
                        final MenuCommand c => Semantics(
                          checked: c.checked,
                          child: ListTile(
                            focusNode: i == from ? _start : null,
                            title: Text(
                              c.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: c.checked == null
                                ? null
                                : Icon(
                                    c.checked!
                                        ? Icons.check_circle
                                        : Icons.circle_outlined,
                                  ),
                            onTap: () => _choose(c),
                          ),
                        ),
                        _ => const SizedBox.shrink(),
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
