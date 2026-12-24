// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../vpn.dart';
import 'pick_file.dart';

/// Stato della VPN in una riga.
String vpnStatusText(VpnController vpn) {
  final name = vpn.selected?.name ?? 'VPN';
  return switch (vpn.state) {
    VpnState.off => 'Spenta: Palinsestra usa la rete normale',
    VpnState.connecting =>
      vpn.problem ?? 'Mi collego a $name… intanto non esce nulla',
    VpnState.up => 'Collegata a $name',
    VpnState.down =>
      '$name non risponde: canali fermi, non esce nulla in chiaro',
    VpnState.failed =>
      '${vpn.problem ?? 'VPN ferma'}. Finché è accesa non esce nulla',
  };
}

IconData vpnIcon(VpnState state) => switch (state) {
  VpnState.off => Icons.shield_outlined,
  VpnState.up => Icons.verified_user,
  VpnState.connecting => Icons.sync_lock,
  VpnState.down || VpnState.failed => Icons.gpp_bad_outlined,
};

/// La VPN in una finestra sua, dal pulsante con lo scudo.
Future<void> showVpnDialog(BuildContext context, VpnController vpn) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('VPN'),
        scrollable: true,
        content: SizedBox(width: 480, child: VpnSection(vpn: vpn)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );

/// Accensione, scelta e importazione delle configurazioni WireGuard.
class VpnSection extends StatefulWidget {
  const VpnSection({super.key, required this.vpn, this.pick = _pickConf});

  final VpnController vpn;

  /// Scelta del file (sostituibile nei test).
  final Future<String?> Function() pick;

  static Future<String?> _pickConf() =>
      pickFile('Configurazione WireGuard', const ['conf']);

  @override
  State<VpnSection> createState() => _VpnSectionState();
}

class _VpnSectionState extends State<VpnSection> {
  bool _busy = false;
  String? _message;

  VpnController get vpn => widget.vpn;

  Future<void> _add(String name, String config) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String message;
    try {
      final p = await vpn.add(name, config);
      message = p.full
          ? '"${p.name}" aggiunta. Se il file ti è rimasto nei Download '
                'puoi cancellarlo: contiene la chiave'
          : '"${p.name}" porta solo alcune reti (AllowedIPs): con questa '
                'accesa i canali che stanno altrove non si aprono';
    } on VpnException catch (e) {
      message = e.message;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  Future<void> _import() async {
    final path = await widget.pick();
    if (path == null) return;
    final String text;
    try {
      // Un file di configurazione è piccolo: il resto è un errore di scelta.
      if (await File(path).length() > 64 * 1024) throw const FormatException();
      text = await File(path).readAsString();
    } on Object {
      if (mounted) {
        setState(() => _message = 'Non è un file di configurazione WireGuard');
      }
      return;
    }
    final file = path.split(RegExp(r'[/\\]')).last;
    await _add(file.replaceFirst(RegExp(r'\.conf$'), ''), text);
  }

  Future<void> _paste() async {
    final entered = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PasteDialog(),
    );
    if (entered case (final name, final config)) await _add(name, config);
  }

  Future<void> _remove(VpnProfile p) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Togliere "${p.name}"?'),
        content: Text(
          vpn.enabled && p.id == vpn.selected?.id
              ? 'La VPN si spegne e Palinsestra torna alla rete normale. Le '
                    'chiavi vengono cancellate da questo computer.'
              : 'Le chiavi vengono cancellate da questo computer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Togli'),
          ),
        ],
      ),
    );
    if (sure ?? false) await vpn.remove(p.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vpn,
    builder: (context, _) {
      final t = Theme.of(context);
      final bad = vpn.state == VpnState.down || vpn.state == VpnState.failed;
      if (!vpn.available && !vpn.enabled) {
        return const Text(
          'Manca il componente della VPN: rilancia lo script '
          'd\'installazione dell\'app.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Playlist, guide, loghi, canali e registrazioni di questo '
            'computer passano dalla tua VPN WireGuard. Gli altri programmi '
            'restano come sono.',
          ),
          SwitchListTile(
            key: const Key('vpn-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Usa la VPN'),
            value: vpn.enabled,
            onChanged: vpn.enabled || vpn.selected != null
                ? vpn.setEnabled
                : null,
          ),
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(
                  vpnIcon(vpn.state),
                  size: 20,
                  color: bad ? t.colorScheme.error : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    vpn.profiles.isEmpty && !vpn.enabled
                        ? 'Importa il file .conf che ti dà il tuo servizio VPN '
                              'o il tuo router'
                        : vpnStatusText(vpn),
                    key: const Key('vpn-status'),
                  ),
                ),
                if (vpn.state == VpnState.failed)
                  TextButton(
                    onPressed: vpn.retry,
                    child: const Text('Riprova'),
                  ),
              ],
            ),
          ),
          if (!vpn.enabled && vpn.problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(vpn.problem!),
            ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: vpn.selected?.id,
            onChanged: (id) {
              if (id != null) vpn.select(id);
            },
            child: Column(
              children: [
                for (final p in vpn.profiles)
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: p.id,
                    title: Text(p.name),
                    subtitle: Text(
                      p.full ? p.endpoint : '${p.endpoint} · solo alcune reti',
                    ),
                    secondary: IconButton(
                      tooltip: 'Togli ${p.name}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _remove(p),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('vpn-import'),
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Importa file .conf…'),
              ),
              TextButton(
                key: const Key('vpn-paste'),
                onPressed: _busy ? null : _paste,
                child: const Text('Incolla il testo…'),
              ),
            ],
          ),
          if (_message case final text?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(liveRegion: true, child: Text(text)),
            ),
          const SizedBox(height: 8),
          Text(
            'Le chiavi stanno nel portachiavi del sistema, mai nei backup. La '
            'rete di casa resta diretta. Ciò che riceve o registra '
            'Palinsestra Server passa dalla rete del server.',
            style: t.textTheme.bodySmall,
          ),
        ],
      );
    },
  );
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _name = TextEditingController();
  final _config = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _config.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Incolla la configurazione'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('vpn-paste-name'),
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('vpn-paste-config'),
            controller: _config,
            minLines: 8,
            maxLines: 14,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Testo del file .conf',
              hintText: '[Interface]\nPrivateKey = …',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        key: const Key('vpn-paste-ok'),
        onPressed: () => Navigator.pop(context, (_name.text, _config.text)),
        child: const Text('Aggiungi'),
      ),
    ],
  );
}
