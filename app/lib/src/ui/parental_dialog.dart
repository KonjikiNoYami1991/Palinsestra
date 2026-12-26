// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../library_controller.dart';
import '../parental.dart';
import 'number_pad.dart';
import 'touch_scope.dart';

/// Durate di sblocco proposte (`null`: fino alla chiusura dell'app).
const _unlockChoices = <(String, Duration?)>[
  ('30 minuti', Duration(minutes: 30)),
  ('1 ora', Duration(hours: 1)),
  ('3 ore', Duration(hours: 3)),
  ("Fino alla chiusura dell'app", null),
];

/// Campo del PIN: solo cifre, nascoste, da 4 a 8.
class _PinField extends StatefulWidget {
  const _PinField({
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
  State<_PinField> createState() => _PinFieldState();
}

class _PinFieldState extends State<_PinField> {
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
        // Col dito, il tastierino sta sotto il campo in cui si scrive.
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
      helperText: 'Da 4 a 8 cifre',
      errorText: widget.error,
    ),
    onSubmitted: widget.onSubmitted,
  );
}

/// Chiede il PIN per sbloccare; `true` se giusto. [reason] spiega perché.
Future<bool> askUnlock(
  BuildContext context,
  ParentalControl parental, {
  required String reason,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _UnlockDialog(parental, reason),
    ) ??
    false;

class _UnlockDialog extends StatefulWidget {
  const _UnlockDialog(this.parental, this.reason);

  final ParentalControl parental;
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
    final ok = await widget.parental.unlock(
      _pin.text,
      duration: _unlockChoices[_choice].$2,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = 'PIN sbagliato';
        _pin.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Controllo parentale'),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.reason),
          const SizedBox(height: 12),
          _PinField(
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
            label: const Text('Sblocca per'),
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
        child: const Text('Annulla'),
      ),
      FilledButton(
        key: const Key('parental-unlock'),
        onPressed: _busy ? null : _submit,
        child: const Text('Sblocca'),
      ),
    ],
  );
}

/// Gestione del controllo parentale, dentro le Impostazioni. Se è attivo e
/// bloccato chiede prima il PIN.
class ParentalSection extends StatelessWidget {
  const ParentalSection({
    super.key,
    required this.parental,
    required this.library,
  });

  final ParentalControl parental;
  final LibraryController library;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([parental, library]),
    builder: (context, _) => parental.active
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Attivo: i canali bloccati chiedono il PIN.'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('parental-open'),
                onPressed: () => askUnlock(
                  context,
                  parental,
                  reason: 'Serve il PIN per cambiare il controllo parentale.',
                ),
                icon: const Icon(Icons.lock_open),
                label: const Text('Sblocca con il PIN…'),
              ),
            ],
          )
        : _ParentalForm(parental, library),
  );
}

class _ParentalForm extends StatefulWidget {
  const _ParentalForm(this.parental, this.library);

  final ParentalControl parental;
  final LibraryController library;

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
      setState(() => _pinError = 'Il PIN deve avere da 4 a 8 cifre');
      return;
    }
    if (pin != _confirm.text) {
      setState(() => _pinError = 'I due PIN non coincidono');
      return;
    }
    final wasEnabled = p.enabled;
    final ok = await p.setPin(pin, current: wasEnabled ? _current.text : null);
    if (!mounted) return;
    setState(() {
      _pinError = ok ? null : 'PIN attuale sbagliato';
      _pinNote = ok
          ? (wasEnabled ? 'PIN cambiato' : 'PIN impostato: blocchi attivi')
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
      _pinError = ok ? null : 'Scrivi il PIN attuale per toglierlo';
      _pinNote = ok ? 'Controllo parentale spento' : null;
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
        ? 'Spento: imposta un PIN per attivarlo.'
        : until == null
        ? 'Attivo: i canali bloccati chiedono il PIN.'
        : until.year == 9999
        ? "Sbloccato fino alla chiusura dell'app."
        : 'Sbloccato fino alle ${_hm(until)}.';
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
              label: const Text('Blocca adesso'),
            ),
          ),
        heading(p.enabled ? 'Cambia o togli il PIN' : 'Imposta un PIN'),
        if (p.enabled) _PinField(controller: _current, label: 'PIN attuale'),
        _PinField(
          controller: _newPin,
          fieldKey: const Key('parental-new-pin'),
          label: p.enabled ? 'Nuovo PIN' : 'PIN',
        ),
        _PinField(
          controller: _confirm,
          fieldKey: const Key('parental-confirm-pin'),
          label: 'Ripeti il PIN',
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
                child: const Text('Togli il PIN'),
              ),
            FilledButton.tonal(
              key: const Key('parental-save-pin'),
              onPressed: _savePin,
              child: Text(p.enabled ? 'Cambia PIN' : 'Imposta PIN'),
            ),
          ],
        ),
        const Text(
          'Il PIN non si recupera: se lo dimentichi, cancella il file '
          '"parental.json" nella cartella dei dati (i blocchi si perdono).',
        ),
        if (p.enabled) ...[
          heading('Gruppi per adulti'),
          SwitchListTile(
            key: const Key('parental-hide-adult'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Nascondi i gruppi per adulti'),
            subtitle: Text(
              'Riconosciuti da parole come '
              '${ParentalControl.adultKeywords.take(5).join(', ')}… '
              'Spento: restano visibili ma chiedono il PIN.',
            ),
            value: p.hideAdult,
            onChanged: (v) => p.hideAdult = v,
          ),
          TextField(
            key: const Key('parental-keywords'),
            controller: _keywords,
            decoration: InputDecoration(
              labelText: 'Altre parole (separate da virgole)',
              helperText: 'Parole intere, maiuscole indifferenti',
              suffixIcon: IconButton(
                key: const Key('parental-keywords-save'),
                tooltip: 'Applica le parole',
                onPressed: _saveKeywords,
                icon: const Icon(Icons.check),
              ),
            ),
            onSubmitted: (_) => _saveKeywords(),
          ),
          if (widget.library.sources.length > 1) ...[
            heading('Playlist bloccate'),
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
            heading('Gruppi bloccati'),
            for (final g in _allGroups(lib.root))
              CheckboxListTile(
                contentPadding: EdgeInsets.only(
                  left: 16.0 * (g.path.length - 1),
                ),
                dense: true,
                title: Text(g.name),
                subtitle: p.isAdultGroup(g)
                    ? const Text('Per adulti: già bloccato')
                    : null,
                value: p.isGroupLocked(g),
                onChanged: (v) => p.setGroupLocked(g, v ?? false),
              ),
            heading('Canali bloccati'),
            TextField(
              key: const Key('parental-search'),
              controller: _search,
              decoration: const InputDecoration(
                labelText: 'Cerca un canale da bloccare',
                prefixIcon: Icon(Icons.search),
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

  /// I canali già bloccati, più (se si cerca) fino a 20 risultati.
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
