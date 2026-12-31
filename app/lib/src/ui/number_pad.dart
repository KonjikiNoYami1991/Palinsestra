// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math' show min;

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

/// On-screen keypad for digit-only fields (channel numbers, PIN): with a finger
/// no keyboard is needed, not even the system's.
class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.controller,
    required this.maxLength,
  });

  final TextEditingController controller;
  final int maxLength;

  void _type(String digit) {
    final v = controller.value;
    final s = v.selection;
    // Without a cursor it types at the end; selected text is replaced.
    final start = s.isValid ? s.start : v.text.length;
    final end = s.isValid ? s.end : v.text.length;
    final text = v.text.replaceRange(start, end, digit);
    if (text.length <= maxLength) _set(text, start + 1);
  }

  void _erase() {
    final v = controller.value;
    final s = v.selection;
    final end = s.isValid ? s.end : v.text.length;
    final start = s.isValid && !s.isCollapsed ? s.start : end - 1;
    if (start >= 0) _set(v.text.replaceRange(start, end, ''), start);
  }

  void _set(String text, int cursor) => controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: min(cursor, text.length)),
  );

  @override
  Widget build(BuildContext context) {
    Widget key(String name, VoidCallback onPressed, {Widget? child}) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FilledButton.tonal(
              key: Key('pad-$name'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(56, 56),
                padding: EdgeInsets.zero,
                textStyle: Theme.of(context).textTheme.titleLarge,
              ),
              onPressed: onPressed,
              child: child ?? Text(name),
            ),
          ),
        );
    // It is part of the field: touching it leaves the cursor where it is.
    return TextFieldTapRegion(
      child: ExcludeFocus(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final row in const ['123', '456', '789'])
              Row(
                children: [
                  for (final d in row.split('')) key(d, () => _type(d)),
                ],
              ),
            Row(
              children: [
                key(
                  'clear',
                  () => _set('', 0),
                  child: Icon(
                    Icons.clear,
                    semanticLabel: tr('Clear', 'Svuota'),
                  ),
                ),
                key('0', () => _type('0')),
                key(
                  'erase',
                  _erase,
                  child: Icon(
                    Icons.backspace_outlined,
                    semanticLabel: tr(
                      'Delete the last digit',
                      "Cancella l'ultima cifra",
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
