// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../device_manager.dart';
import 'device_lists_page.dart';

/// TV e altri dispositivi con Palinsestra: si trovano, si collegano e se ne
/// gestiscono le playlist da qui.
Future<void> openDevicesPage(BuildContext context, DeviceManager manager) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DevicesPage(manager: manager)),
    );

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.manager});

  final DeviceManager manager;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  final _address = TextEditingController();
  String? _addressError;

  DeviceManager get _manager => widget.manager;

  @override
  void initState() {
    super.initState();
    unawaited(_manager.search());
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _pair(Uri address, String name) async {
    final device = await showDialog<ManagedDevice>(
      context: context,
      builder: (_) =>
          _CodeDialog(manager: _manager, address: address, name: name),
    );
    if (device != null && mounted) _open(device);
  }

  void _open(ManagedDevice device) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceListsPage(manager: _manager, device: device),
      ),
    ),
  );

  void _manual() {
    final address = _manager.parse(_address.text);
    setState(
      () => _addressError = address == null
          ? 'Scrivi l\'indirizzo che vedi sulla TV, per esempio 192.168.1.50'
          : null,
    );
    if (address != null) unawaited(_pair(address, address.host));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TV e altri dispositivi')),
    body: ListenableBuilder(
      listenable: _manager,
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        final found = _manager.found;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_manager.devices.isNotEmpty)
              Text('Collegati', style: text.titleMedium),
            for (final d in _manager.devices)
              ListTile(
                key: ValueKey(d.id),
                leading: const Icon(Icons.tv),
                title: Text(d.name),
                subtitle: Text(d.address.host),
                onTap: () => _open(d),
                trailing: MenuAnchor(
                  builder: (context, menu, _) => IconButton(
                    tooltip: 'Altro per ${d.name}',
                    icon: const Icon(Icons.more_vert),
                    onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                  ),
                  menuChildren: [
                    MenuItemButton(
                      onPressed: () => _rename(d),
                      child: const Text('Rinomina…'),
                    ),
                    MenuItemButton(
                      onPressed: () => _manager.forget(d),
                      child: const Text('Scollega'),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Text('Trovati in rete', style: text.titleMedium),
            for (final f in found)
              ListTile(
                leading: const Icon(Icons.add_to_queue),
                title: Text(f.name),
                subtitle: Text(
                  f.pairing
                      ? '${f.address.host} · sta mostrando il codice'
                      : '${f.address.host} · apri lì «Gestisci dal telefono o '
                            'dal computer»',
                ),
                trailing: FilledButton(
                  onPressed: () => _pair(f.address, f.name),
                  child: const Text('Collega'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _manager.searching
                      ? 'Cerco nella rete di casa…'
                      : found.isEmpty
                      ? 'Nessun dispositivo nuovo. Sulla TV apri Palinsestra e '
                            'scegli «Gestisci dal telefono o dal computer» (su '
                            'Android: Impostazioni › Altri dispositivi), poi '
                            'cerca di nuovo.'
                      : '',
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _manager.searching ? null : _manager.search,
                icon: const Icon(Icons.search),
                label: const Text('Cerca di nuovo'),
              ),
            ),
            const SizedBox(height: 24),
            Text('Non lo trova?', style: text.titleMedium),
            const SizedBox(height: 8),
            TextField(
              key: const Key('device-address'),
              controller: _address,
              decoration: InputDecoration(
                labelText: 'Indirizzo mostrato sulla TV',
                hintText: '192.168.1.50:8755',
                errorText: _addressError,
                suffixIcon: IconButton(
                  tooltip: 'Collega',
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: _manual,
                ),
              ),
              onSubmitted: (_) => _manual(),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _rename(ManagedDevice device) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(name: device.name),
    );
    if (name != null) await _manager.rename(device, name);
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.name});

  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_name.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nome del dispositivo'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 40,
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      FilledButton(onPressed: _done, child: const Text('Salva')),
    ],
  );
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog({
    required this.manager,
    required this.address,
    required this.name,
  });

  final DeviceManager manager;
  final Uri address;
  final String name;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final device = await widget.manager.pair(widget.address, _code.text);
      if (mounted) Navigator.of(context).pop(device);
    } on DeviceException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Collega ${widget.name}'),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Text(
            'Scrivi il codice di sei cifre che vedi lì. Serve solo la prima '
            'volta.',
          ),
          TextField(
            key: const Key('device-code'),
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Codice',
              errorText: _error,
              errorMaxLines: 4,
            ),
            onSubmitted: (_) => _pair(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _busy ? null : _pair,
        child: Text(_busy ? 'Collego…' : 'Collega'),
      ),
    ],
  );
}
