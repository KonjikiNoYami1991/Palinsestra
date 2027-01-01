// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart';
import '../library_controller.dart';
import '../parental.dart';
import 'number_pad.dart';
import 'parental_share_dialog.dart';
import 'touch_scope.dart';

/// Unlock durations offered (`null`: until the app closes).
List<(String, Duration?)> get _unlockChoices => <(String, Duration?)>[
  (tr('30 minutes', '30 minuti'), const Duration(minutes: 30)),
  (tr('1 hour', '1 ora'), const Duration(hours: 1)),
  (tr('3 hours', '3 ore'), const Duration(hours: 3)),
  (tr('Until the app closes', "Fino alla chiusura dell'app"), null),
];

/// PIN field: digits only, hidden, 4 to 8.
class PinField extends StatefulWidget {
  const PinField({
    super.key,
    required this.controller,
    required this.label,
    this.fieldKey,
    this.error,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final Key? fieldKey;
  final String? error;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PinField> createState() => _PinFieldState();
}

class _PinFieldState extends State<PinField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _focus,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _field(),
        // With a finger, the keypad is below the field being typed in.
        if (_focus.hasFocus && TouchScope.of(context)) ...[
          const SizedBox(height: 8),
          NumberPad(controller: widget.controller, maxLength: 8),
        ],
      ],
    ),
  );

  Widget _field() => TextField(
    focusNode: _focus,
    key: widget.fieldKey,
    controller: widget.controller,
    autofocus: widget.autofocus,
    obscureText: true,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(8),
    ],
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: tr('From 4 to 8 digits', 'Da 4 a 8 cifre'),
      errorText: widget.error,
    ),
    onSubmitted: widget.onSubmitted,
  );
}

/// What to say after a PIN that was not accepted.
String wrongPin(ParentalControl parental) => switch (parental.wait) {
  null => tr('Wrong PIN', 'PIN sbagliato'),
  final left => tooManyPins(left),
};

String tooManyPins(Duration left) {
  final n = (left.inSeconds / 60).ceil();
  return tr(
    'Too many wrong PINs: try again in $n ${n == 1 ? 'minute' : 'minutes'}',
    'Troppi PIN sbagliati: riprova tra $n ${n == 1 ? 'minuto' : 'minuti'}',
  );
}

/// Asks for the PIN to unlock; `true` if right. [reason] explains why; the PIN
/// and the chosen length also go to [accepted].
Future<bool> askUnlock(
  BuildContext context,
  ParentalControl parental, {
  required String reason,
  void Function(String pin, Duration? length)? accepted,
}) => _ask(context, reason, (pin, length) async {
  if (!await parental.unlock(pin, duration: length)) return wrongPin(parental);
  accepted?.call(pin, length);
  return null;
});

/// Asks for the PIN of the server at [base]; `true` = unlocked there.
Future<bool> askServerUnlock(
  BuildContext context, {
  required Uri base,
  required String token,
  required String reason,
}) => _ask(context, reason, (pin, length) async {
  try {
    await ServerLocks.shared.unlock(base, token, pin, length: length);
    return null;
  } on PinNotAccepted catch (e) {
    return e.wait == null
        ? tr('Wrong PIN', 'PIN sbagliato')
        : tooManyPins(e.wait!);
  } on ServerLinkException catch (e) {
    return e.message;
  }
});

/// What is wrong with the PIN, or `null` if it unlocked.
typedef _Attempt = Future<String?> Function(String pin, Duration? length);

Future<bool> _ask(
  BuildContext context,
  String reason,
  _Attempt attempt,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _UnlockDialog(attempt, reason),
    ) ??
    false;

class _UnlockDialog extends StatefulWidget {
  const _UnlockDialog(this.attempt, this.reason);

  final _Attempt attempt;
  final String reason;

  @override
  State<_UnlockDialog> createState() => _UnlockDialogState();
}

class _UnlockDialogState extends State<_UnlockDialog> {
  final _pin = TextEditingController();
  var _choice = 1;
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    final error = await widget.attempt(_pin.text, _unlockChoices[_choice].$2);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
        _pin.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Parental control', 'Controllo parentale')),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.reason),
          const SizedBox(height: 12),
          PinField(
            controller: _pin,
            fieldKey: const Key('parental-pin'),
            label: 'PIN',
            error: _error,
            autofocus: true,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          DropdownMenu<int>(
            key: const Key('parental-duration'),
            label: Text(tr('Unlock for', 'Sblocca per')),
            expandedInsets: EdgeInsets.zero,
            initialSelection: _choice,
            onSelected: (v) => setState(() => _choice = v ?? _choice),
            dropdownMenuEntries: [
              for (final (i, (label, _)) in _unlockChoices.indexed)
                DropdownMenuEntry(value: i, label: label),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        key: const Key('parental-unlock'),
        onPressed: _busy ? null : _submit,
        child: Text(tr('Unlock', 'Sblocca')),
      ),
    ],
  );
}

/// Parental control management, inside Settings. If it is active and locked it
/// asks for the PIN first.
class ParentalSection extends StatelessWidget {
  const ParentalSection({
    super.key,
    required this.parental,
    required this.library,
    this.devices,
  });

  final ParentalControl parental;
  final LibraryController library;
  final DeviceManager? devices;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([parental, library]),
    builder: (context, _) => parental.active
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'Active: blocked channels ask for the PIN.',
                  'Attivo: i canali bloccati chiedono il PIN.',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('parental-open'),
                onPressed: () => askUnlock(
                  context,
                  parental,
                  reason: tr(
                    'The PIN is needed to change parental control.',
                    'Serve il PIN per cambiare il controllo parentale.',
                  ),
                ),
                icon: const Icon(Icons.lock_open),
                label: Text(tr('Unlock with the PIN…', 'Sblocca con il PIN…')),
              ),
            ],
          )
        : _ParentalForm(parental, library, devices),
  );
}

class _ParentalForm extends StatefulWidget {
  const _ParentalForm(this.parental, this.library, this.devices);

  final ParentalControl parental;
  final LibraryController library;
  final DeviceManager? devices;

  @override
  State<_ParentalForm> createState() => _ParentalFormState();
}

class _ParentalFormState extends State<_ParentalForm> {
  final _newPin = TextEditingController();
  final _confirm = TextEditingController();
  final _current = TextEditingController();
  final _search = TextEditingController();
  late final _keywords = TextEditingController(
    text: widget.parental.extraKeywords.join(', '),
  );
  String? _pinError;
  String? _pinNote;

  ParentalControl get p => widget.parental;

  @override
  void dispose() {
    for (final c in [_newPin, _confirm, _current, _search, _keywords]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _savePin() async {
    final pin = _newPin.text;
    if (!ParentalControl.validPin(pin)) {
      setState(
        () => _pinError = tr(
          'The PIN must have 4 to 8 digits',
          'Il PIN deve avere da 4 a 8 cifre',
        ),
      );
      return;
    }
    if (pin != _confirm.text) {
      setState(
        () => _pinError = tr(
          'The two PINs do not match',
          'I due PIN non coincidono',
        ),
      );
      return;
    }
    final wasEnabled = p.enabled;
    final ok = await p.setPin(pin, current: wasEnabled ? _current.text : null);
    if (!mounted) return;
    setState(() {
      _pinError = ok
          ? null
          : p.wait == null
          ? tr('Wrong current PIN', 'PIN attuale sbagliato')
          : wrongPin(p);
      _pinNote = ok
          ? (wasEnabled
                ? tr('PIN changed', 'PIN cambiato')
                : tr('PIN set: blocks active', 'PIN impostato: blocchi attivi'))
          : null;
      if (ok) {
        for (final c in [_newPin, _confirm, _current]) {
          c.clear();
        }
      }
    });
  }

  void _saveKeywords() =>
      p.extraKeywords = _keywords.text.split(RegExp(r'[,;\n]'));

  Future<void> _removePin() async {
    final ok = await p.removePin(_current.text);
    if (!mounted) return;
    setState(() {
      _pinError = ok
          ? null
          : p.wait != null
          ? wrongPin(p)
          : tr(
              'Type the current PIN to remove it',
              'Scrivi il PIN attuale per toglierlo',
            );
      _pinNote = ok
          ? tr('Parental control off', 'Controllo parentale spento')
          : null;
      _current.clear();
    });
  }

  String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final lib = widget.library.library;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(text, style: t.titleSmall),
    );
    final until = p.unlockedUntil;
    final status = !p.enabled
        ? tr(
            'Off: set a PIN to activate it.',
            'Spento: imposta un PIN per attivarlo.',
          )
        : until == null
        ? tr(
            'Active: blocked channels ask for the PIN.',
            'Attivo: i canali bloccati chiedono il PIN.',
          )
        : until.year == 9999
        ? tr(
            'Unlocked until the app closes.',
            "Sbloccato fino alla chiusura dell'app.",
          )
        : tr(
            'Unlocked until ${_hm(until)}.',
            'Sbloccato fino alle ${_hm(until)}.',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(status, key: const Key('parental-status')),
        if (p.enabled && p.unlocked)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: p.lockNow,
              icon: const Icon(Icons.lock_outline),
              label: Text(tr('Block now', 'Blocca adesso')),
            ),
          ),
        heading(
          p.enabled
              ? tr('Change or remove the PIN', 'Cambia o togli il PIN')
              : tr('Set a PIN', 'Imposta un PIN'),
        ),
        if (p.enabled)
          PinField(
            controller: _current,
            label: tr('Current PIN', 'PIN attuale'),
          ),
        PinField(
          controller: _newPin,
          fieldKey: const Key('parental-new-pin'),
          label: p.enabled ? tr('New PIN', 'Nuovo PIN') : 'PIN',
        ),
        PinField(
          controller: _confirm,
          fieldKey: const Key('parental-confirm-pin'),
          label: tr('Repeat the PIN', 'Ripeti il PIN'),
          error: _pinError,
        ),
        if (_pinNote case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(note, key: const Key('parental-note')),
          ),
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            if (p.enabled)
              TextButton(
                onPressed: _removePin,
                child: Text(tr('Remove the PIN', 'Togli il PIN')),
              ),
            FilledButton.tonal(
              key: const Key('parental-save-pin'),
              onPressed: _savePin,
              child: Text(
                p.enabled
                    ? tr('Change PIN', 'Cambia PIN')
                    : tr('Set PIN', 'Imposta PIN'),
              ),
            ),
          ],
        ),
        Text(
          tr(
            'The PIN cannot be recovered: if you forget it, delete the file '
                '“parental.json” in the data folder (the blocks are lost).',
            'Il PIN non si recupera: se lo dimentichi, cancella il file '
                '"parental.json" nella cartella dei dati (i blocchi si perdono).',
          ),
        ),
        if (p.enabled) ...[
          heading(tr('Server and TVs', 'Server e TV')),
          Text(
            tr(
              'These blocks hold in this app. A linked server or LG TV can have '
                  'the same PIN and the same blocks, and apply them by itself.',
              'Questi blocchi valgono in questa app. Un server o una TV LG '
                  'collegati possono avere lo stesso PIN e gli stessi blocchi, e '
                  'farli rispettare da soli.',
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('parental-share'),
              onPressed: () => showParentalShare(
                context,
                parental: p,
                library: widget.library,
                devices: widget.devices,
              ),
              icon: const Icon(Icons.send_to_mobile_outlined),
              label: Text(tr('Block there too…', 'Blocca anche lì…')),
            ),
          ),
          heading(tr('Adult groups', 'Gruppi per adulti')),
          SwitchListTile(
            key: const Key('parental-hide-adult'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr('Hide the adult groups', 'Nascondi i gruppi per adulti'),
            ),
            subtitle: Text(
              tr(
                'Recognised by words like ${ParentalRules.adultKeywords.take(5).join(', ')}… '
                    'Off: they stay visible but ask for the PIN.',
                'Riconosciuti da parole come '
                    '${ParentalRules.adultKeywords.take(5).join(', ')}… '
                    'Spento: restano visibili ma chiedono il PIN.',
              ),
            ),
            value: p.hideAdult,
            onChanged: (v) => p.hideAdult = v,
          ),
          TextField(
            key: const Key('parental-keywords'),
            controller: _keywords,
            decoration: InputDecoration(
              labelText: tr(
                'Other words (separated by commas)',
                'Altre parole (separate da virgole)',
              ),
              helperText: tr(
                'Whole words, case ignored',
                'Parole intere, maiuscole indifferenti',
              ),
              suffixIcon: IconButton(
                key: const Key('parental-keywords-save'),
                tooltip: tr('Apply the words', 'Applica le parole'),
                onPressed: _saveKeywords,
                icon: const Icon(Icons.check),
              ),
            ),
            onSubmitted: (_) => _saveKeywords(),
          ),
          if (widget.library.sources.length > 1) ...[
            heading(tr('Blocked playlists', 'Playlist bloccate')),
            for (final s in widget.library.sources)
              CheckboxListTile(
                key: Key('parental-source-${s.id}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(s.name),
                value: p.isSourceLocked(s.id),
                onChanged: (v) => p.setSourceLocked(s.id, v ?? false),
              ),
          ],
          if (lib != null) ...[
            heading(tr('Blocked groups', 'Gruppi bloccati')),
            for (final g in _allGroups(lib.root))
              CheckboxListTile(
                contentPadding: EdgeInsets.only(
                  left: 16.0 * (g.path.length - 1),
                ),
                dense: true,
                title: Text(g.name),
                subtitle: p.isAdultGroup(g)
                    ? Text(
                        tr(
                          'For adults: already blocked',
                          'Per adulti: già bloccato',
                        ),
                      )
                    : null,
                value: p.isGroupLocked(g),
                onChanged: (v) => p.setGroupLocked(g, v ?? false),
              ),
            heading(tr('Blocked channels', 'Canali bloccati')),
            TextField(
              key: const Key('parental-search'),
              controller: _search,
              decoration: InputDecoration(
                labelText: tr(
                  'Search a channel to block',
                  'Cerca un canale da bloccare',
                ),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            for (final c in _channels(lib))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(c.name),
                value: p.isChannelLocked(c),
                onChanged: (v) => p.setChannelLocked(c, v ?? false),
              ),
          ],
        ],
      ],
    );
  }

  static Iterable<GroupNode> _allGroups(GroupNode g) sync* {
    for (final s in g.groups) {
      yield s;
      yield* _allGroups(s);
    }
  }

  /// The channels already blocked, plus (when searching) up to 20 results.
  List<ChannelNode> _channels(ChannelLibrary lib) {
    final q = _search.text.trim().toLowerCase();
    final out = <ChannelNode>[];
    final seen = <ChannelKey>{};
    for (final c in lib.root.allChannels) {
      if (p.isChannelLocked(c) && seen.add(c.key)) out.add(c);
    }
    if (q.isEmpty) return out;
    var found = 0;
    for (final c in lib.root.allChannels) {
      if (found >= 20) break;
      if (c.name.toLowerCase().contains(q) && seen.add(c.key)) {
        out.add(c);
        found++;
      }
    }
    return out;
  }
}
