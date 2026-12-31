// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import 'number_pad.dart';
import 'touch_scope.dart';

/// Digits that can be typed from keyboard or remote control.
const maxNumberDigits = 5;

String formatChannelNumber(num n) =>
    n == n.roundToDouble() ? '${n.round()}' : '$n'.replaceAll('.', ',');

/// Gives [channel] a number, or takes it away.
Future<void> showNumberDialog(
  BuildContext context,
  LibraryController library,
  ChannelNode channel,
) async {
  final own = library.numbers[channel.key.value];
  final current = library.numberOf(channel);
  final choice = await showDialog<(int?,)>(
    context: context,
    builder: (_) => _NumberDialog(
      title: 'Numero di ${channel.name}',
      initial: current is int ? current : null,
      confirm: 'Assegna',
      help: (n) {
        final other = library.channelByNumber(n);
        // Without numbers in the playlist the position counts: it is not a
        // conflict.
        return other == null ||
                other.key == channel.key ||
                library.numberOf(other) == null
            ? 'Digitando $n si va a questo canale'
            : 'Adesso il $n è ${other.name}: passerà a questo canale';
      },
      onRemove: own == null ? null : 'Togli il numero',
    ),
  );
  if (choice case (final n,)) library.setNumber(channel, n);
}

/// Asks for the number of the channel to watch, with the keypad; `null` if
/// cancelled or if the number belongs to nobody.
Future<ChannelNode?> askChannelByNumber(
  BuildContext context,
  LibraryController library,
) async {
  final choice = await showDialog<(int?,)>(
    context: context,
    builder: (_) => _NumberDialog(
      title: 'Vai al canale',
      confirm: 'Guarda',
      help: (n) =>
          library.channelByNumber(n)?.name ?? 'Nessun canale con il numero $n',
      allowed: (n) => library.channelByNumber(n) != null,
    ),
  );
  return switch (choice) {
    (final n?,) => library.channelByNumber(n),
    _ => null,
  };
}

/// Numbers the channels of the list in sequence, in the order shown.
Future<void> showNumberInOrder(
  BuildContext context,
  LibraryController library,
) async {
  final channels = {for (final c in library.visibleChannels) c.key: c}.values
      .toList();
  if (channels.isEmpty) return;
  final total = channels.length;
  final choice = await showDialog<(int?,)>(
    context: context,
    builder: (_) => _NumberDialog(
      title: 'Numera i canali in elenco',
      initial: 1,
      confirm: 'Numera',
      max: 99999 - total + 1,
      help: (n) => total == 1
          ? 'Un canale: il numero $n'
          : '$total canali, da $n a ${n + total - 1}, nell\'ordine in cui li vedi',
    ),
  );
  if (choice case (final from?,) when context.mounted) {
    final before = library.numbers;
    library.numberInOrder(channels, from);
    _undoable(context, library, before, 'Canali numerati');
  }
}

void clearNumbers(BuildContext context, LibraryController library) {
  final before = library.numbers;
  library.setNumbers(const {});
  _undoable(context, library, before, 'Numeri tolti');
}

void _undoable(
  BuildContext context,
  LibraryController library,
  Map<String, int> before,
  String text,
) => ScaffoldMessenger.maybeOf(context)
  ?..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(text),
      persist: false,
      action: SnackBarAction(
        label: 'Annulla',
        onPressed: () => library.setNumbers(before),
      ),
    ),
  );

/// A single number. Answers `(n,)`, `(null,)` to remove it, `null` if
/// cancelled.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.confirm,
    required this.help,
    this.initial,
    this.onRemove,
    this.max = 99999,
    this.allowed,
  });

  final String title;
  final String confirm;
  final int? initial;
  final int max;

  /// Additional condition for confirming.
  final bool Function(int n)? allowed;

  /// What happens with that number, while typing.
  final String Function(int n) help;

  /// Text of the button that removes the number (`null` = no button).
  final String? onRemove;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _text = TextEditingController(text: '${widget.initial ?? ''}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.initial ?? ''}'.length,
    );

  @override
  void initState() {
    super.initState();
    // Also when the on-screen keypad is typing.
    _text.addListener(_onText);
  }

  void _onText() => setState(() {});

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(_text.text);
    final ok = n != null && n > 0 && n <= widget.max;
    final can = ok && (widget.allowed?.call(n) ?? true);
    void confirm() => Navigator.of(context).pop((n,));
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('number-field'),
              controller: _text,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(maxNumberDigits),
              ],
              decoration: InputDecoration(
                labelText: 'Numero',
                helperText: ok
                    ? widget.help(n)
                    : 'Un numero da 1 a ${widget.max}',
                helperMaxLines: 3,
              ),
              onSubmitted: (_) => can ? confirm() : null,
            ),
            if (TouchScope.of(context)) ...[
              const SizedBox(height: 12),
              NumberPad(controller: _text, maxLength: maxNumberDigits),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.onRemove case final label?)
          TextButton(
            onPressed: () => Navigator.of(context).pop((null,)),
            child: Text(label),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          key: const Key('number-confirm'),
          onPressed: can ? confirm : null,
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}
