// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../key_bindings.dart';
import '../settings.dart';
import 'tv_scope.dart';

/// Keys of each action, inside Settings: they can be removed, added (by
/// pressing the key on the remote control or keyboard) and reset to the
/// defaults. A key already in use moves to the new action and the user is told.
class KeyBindingsSection extends StatefulWidget {
  const KeyBindingsSection({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<KeyBindingsSection> createState() => _KeyBindingsSectionState();
}

class _KeyBindingsSectionState extends State<KeyBindingsSection> {
  /// Action waiting for the key to add.
  AppAction? _waiting;
  String? _note;
  final _capture = FocusNode(debugLabel: tr('key capture', 'cattura tasto'));

  AppSettings get s => widget.settings;

  @override
  void dispose() {
    _capture.dispose();
    super.dispose();
  }

  void _wait(AppAction a) {
    setState(() {
      _waiting = a;
      _note = tr(
        'Press the key for “${a.label}” (Esc or Back cancels)',
        'Premi il tasto per «${a.label}» (Esc o Indietro annulla)',
      );
    });
    _capture.requestFocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final a = _waiting;
    if (a == null || e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = remoteKey(e);
    setState(() {
      if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
        _note = null;
      } else if (isReservedKey(k)) {
        _note = tr(
          '${keyName(k)} is reserved (numbers, Enter, Esc, arrows)',
          '${keyName(k)} è riservato (numeri, Invio, Esc, frecce)',
        );
        return; // it keeps waiting for another key
      } else {
        final from = s.bindKey(a, k);
        _note = from == null
            ? '${keyName(k)}: ${a.label}'
            : tr(
                '${keyName(k)} moved from “${from.label}” to “${a.label}”',
                '${keyName(k)} spostato da «${from.label}» a «${a.label}»',
              );
      }
      _waiting = null;
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Focus(
      focusNode: _capture,
      onKeyEvent: _onKey,
      child: ListenableBuilder(
        listenable: s,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('keys-reset'),
                onPressed: s.customKeys
                    ? () => setState(() {
                        s.resetKeys();
                        _note = tr(
                          'Default keys restored',
                          'Tasti predefiniti ripristinati',
                        );
                      })
                    : null,
                icon: const Icon(Icons.restart_alt),
                label: Text(tr('Restore defaults', 'Ripristina predefiniti')),
              ),
            ),
            const SizedBox(height: 8),
            if (_note case final note?)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    note,
                    key: const Key('keys-note'),
                    style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            for (final a in AppAction.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    SizedBox(
                      width: 210,
                      child: Text(a.label, style: t.labelLarge),
                    ),
                    for (final k in s.keysOf(a))
                      InputChip(
                        label: Text(keyName(k)),
                        deleteButtonTooltipMessage: tr(
                          'Remove ${keyName(k)} from “${a.label}”',
                          'Togli ${keyName(k)} da «${a.label}»',
                        ),
                        // The little cross cannot be reached with the remote
                        // control.
                        onPressed: TvScope.of(context)
                            ? () => s.unbindKey(a, k)
                            : null,
                        onDeleted: () => s.unbindKey(a, k),
                      ),
                    IconButton(
                      key: Key('keys-add-${a.name}'),
                      tooltip: tr(
                        'Add a key to “${a.label}”',
                        'Aggiungi un tasto a «${a.label}»',
                      ),
                      isSelected: _waiting == a,
                      onPressed: () => _wait(a),
                      icon: const Icon(Icons.add),
                      selectedIcon: const Icon(Icons.keyboard),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
