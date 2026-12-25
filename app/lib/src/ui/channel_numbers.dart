// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';

/// Cifre che si possono digitare da tastiera o telecomando.
const maxNumberDigits = 5;

String formatChannelNumber(num n) =>
    n == n.roundToDouble() ? '${n.round()}' : '$n'.replaceAll('.', ',');

/// Dà un numero a [channel], o glielo toglie.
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
        // Senza numeri nella playlist vale la posizione: non è un conflitto.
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

/// Numera di seguito i canali dell'elenco, nell'ordine in cui si vedono.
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

/// Un numero solo. Risponde `(n,)`, `(null,)` per toglierlo, `null` se si
/// annulla.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.confirm,
    required this.help,
    this.initial,
    this.onRemove,
    this.max = 99999,
  });

  final String title;
  final String confirm;
  final int? initial;
  final int max;

  /// Che cosa succede con quel numero, mentre si scrive.
  final String Function(int n) help;

  /// Testo del pulsante che toglie il numero (`null` = niente pulsante).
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
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(_text.text);
    final ok = n != null && n > 0 && n <= widget.max;
    void confirm() => Navigator.of(context).pop((n,));
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: TextField(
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
            helperText: ok ? widget.help(n) : 'Un numero da 1 a ${widget.max}',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => ok ? confirm() : null,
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
          onPressed: ok ? confirm : null,
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}
