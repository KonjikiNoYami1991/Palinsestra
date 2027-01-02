// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart';
import '../list_sync.dart';
import 'device_lists_page.dart';
import 'install_page.dart';
import 'page_scaffold.dart';

/// TVs and other devices with Palinsestra: find them, link them and manage
/// their playlists from here.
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
        builder: (_) => DeviceListsPage(
          name: device.name,
          call: (path, [data]) => _manager.call(device, 'api/$path', data),
        ),
      ),
    ),
  );

  void _manual() {
    final address = _manager.parse(_address.text);
    setState(
      () => _addressError = address == null
          ? tr(
              'Type the address you see on the TV, for example 192.168.1.50',
              'Scrivi l\'indirizzo che vedi sulla TV, per esempio 192.168.1.50',
            )
          : null,
    );
    if (address != null) unawaited(_pair(address, address.host));
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    appBar: AppBar(
      title: Text(tr('TVs and other devices', 'TV e altri dispositivi')),
    ),
    body: ListenableBuilder(
      listenable: _manager,
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        final found = _manager.found;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_manager.devices.isNotEmpty)
              Text(tr('Linked', 'Collegati'), style: text.titleMedium),
            for (final d in _manager.devices) ...[
              ListTile(
                key: ValueKey(d.id),
                leading: const Icon(Icons.tv),
                title: Text(d.name),
                subtitle: Text(d.address.host),
                onTap: () => _open(d),
                trailing: MenuAnchor(
                  builder: (context, menu, _) => IconButton(
                    tooltip: tr('More for ${d.name}', 'Altro per ${d.name}'),
                    icon: const Icon(Icons.more_vert),
                    onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                  ),
                  menuChildren: [
                    MenuItemButton(
                      onPressed: () => _rename(d),
                      child: Text(tr('Rename…', 'Rinomina…')),
                    ),
                    MenuItemButton(
                      onPressed: () => _manager.forget(d),
                      child: Text(tr('Unlink', 'Scollega')),
                    ),
                  ],
                ),
              ),
              if (_manager.sync case final sync?)
                _SyncTile(sync: sync, device: d),
            ],
            const SizedBox(height: 16),
            Text(
              tr('Found on the network', 'Trovati in rete'),
              style: text.titleMedium,
            ),
            for (final f in found)
              ListTile(
                leading: const Icon(Icons.add_to_queue),
                title: Text(f.name),
                subtitle: Text(
                  f.pairing
                      ? tr(
                          '${f.address.host} · is showing the code',
                          '${f.address.host} · sta mostrando il codice',
                        )
                      : tr(
                          '${f.address.host} · open “Manage from your phone or computer” there',
                          '${f.address.host} · apri lì «Gestisci dal telefono o '
                              'dal computer»',
                        ),
                ),
                trailing: FilledButton(
                  onPressed: () => _pair(f.address, f.name),
                  child: Text(tr('Link', 'Collega')),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _manager.searching
                      ? tr(
                          'Searching the home network…',
                          'Cerco nella rete di casa…',
                        )
                      : found.isEmpty
                      ? tr(
                          'No new devices. On the TV open Palinsestra and choose “Manage '
                              'from your phone or computer” (on Android: Settings › Other devices), '
                              'then search again.',
                          'Nessun dispositivo nuovo. Sulla TV apri Palinsestra e '
                              'scegli «Gestisci dal telefono o dal computer» (su '
                              'Android: Impostazioni › Altri dispositivi), poi '
                              'cerca di nuovo.',
                        )
                      : '',
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _manager.searching ? null : _manager.search,
                icon: const Icon(Icons.search),
                label: Text(tr('Search again', 'Cerca di nuovo')),
              ),
            ),
            if (_manager.installer case final installer?) ...[
              const SizedBox(height: 24),
              Text(
                tr('No Palinsestra there yet?', 'Non c\'è ancora Palinsestra?'),
                style: text.titleMedium,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  key: const Key('open-install'),
                  onPressed: () => openInstallPage(context, installer),
                  icon: const Icon(Icons.install_desktop),
                  label: Text(
                    tr(
                      'Install on a TV or a phone…',
                      'Installa su una TV o un telefono…',
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text(
              tr('Cannot find it?', 'Non lo trova?'),
              style: text.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('device-address'),
              controller: _address,
              decoration: InputDecoration(
                labelText: tr(
                  'Address shown on the TV',
                  'Indirizzo mostrato sulla TV',
                ),
                hintText: '192.168.1.50:8755',
                errorText: _addressError,
                suffixIcon: IconButton(
                  tooltip: tr('Link', 'Collega'),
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

/// Sync switch for a device, its progress, and the questions about playlists
/// removed on one side only.
class _SyncTile extends StatelessWidget {
  const _SyncTile({required this.sync, required this.device});

  final ListSync sync;
  final ManagedDevice device;

  Future<void> _toggle(BuildContext context, bool on) async {
    if (on) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            tr(
              'Keep the playlists the same as ${device.name}?',
              'Tenere uguali le playlist con ${device.name}?',
            ),
          ),
          content: SizedBox(
            width: 420,
            child: Text(
              tr(
                'The playlists here and there are joined, without duplicates; '
                    'then every change to playlists, groups and order reaches the '
                    'other side too. If a playlist is already on both sides with different '
                    'choices, the ones here apply.\n\nIf you remove one, you are asked '
                    'before it is removed from the other side too.\n\nAddresses and '
                    'passwords are sent too, without encryption: do it only on your '
                    'home network.',
                'Le playlist di qui e di là si uniscono, senza doppioni; poi ogni '
                    'modifica a playlist, gruppi e ordine arriva anche dall\'altra '
                    'parte. Se una playlist c\'è già da tutt\'e due le parti con '
                    'scelte diverse, valgono quelle di qui.\n\n'
                    'Se ne togli una, ti chiedo prima di toglierla anche dall\'altra '
                    'parte.\n\n'
                    'Passano anche indirizzi e password, senza cifratura: fallo solo '
                    'nella rete di casa.',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('Cancel', 'Annulla')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr('Keep the same', 'Tieni uguali')),
            ),
          ],
        ),
      );
      if (yes != true) return;
    }
    await sync.setOn(device, on);
  }

  String get _status {
    if (!sync.isOn(device)) return tr('Off', 'Spenta');
    if (sync.isBusy(device)) {
      return tr('Comparing the playlists…', 'Confronto le playlist…');
    }
    if (sync.errorOf(device) case final error?) return error;
    final at = sync.lastOf(device);
    return at == null
        ? tr('Waiting', 'In attesa')
        : tr(
            'The same at ${TimeOfDay.fromDateTime(at).hour}:${'${at.minute}'.padLeft(2, '0')}',
            'Uguali alle ${TimeOfDay.fromDateTime(at).hour}:'
                '${'${at.minute}'.padLeft(2, '0')}',
          );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: Key('sync-${device.id}'),
            title: Text(
              tr('Keep the playlists the same', 'Tieni uguali le playlist'),
            ),
            subtitle: Text(_status),
            value: sync.isOn(device),
            onChanged: (on) => _toggle(context, on),
          ),
          for (final m in sync.missingOf(device))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(
                    m.goneHere
                        ? tr(
                            '“${m.name}” is no longer here. What should happen to ${device.name}?',
                            '«${m.name}» non è più qui. Che faccio con '
                                '${device.name}?',
                          )
                        : tr(
                            '“${m.name}” is no longer on ${device.name}. What should happen here?',
                            '«${m.name}» non è più su ${device.name}. Che faccio '
                                'qui?',
                          ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (choice, label) in [
                        (
                          MissingChoice.removeToo,
                          tr('Remove there too', 'Togli anche lì'),
                        ),
                        (MissingChoice.restore, tr('Put it back', 'Rimettila')),
                        (
                          MissingChoice.leave,
                          tr('Leave as it is', 'Lascia così'),
                        ),
                      ])
                        OutlinedButton(
                          onPressed: () => sync.answer(device, m, choice),
                          child: Text(
                            choice == MissingChoice.removeToo && !m.goneHere
                                ? tr('Remove here too', 'Togli anche qui')
                                : label,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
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
    title: Text(tr('Name of the device', 'Nome del dispositivo')),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 40,
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(onPressed: _done, child: Text(tr('Save', 'Salva'))),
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
    title: Text(tr('Link ${widget.name}', 'Collega ${widget.name}')),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            tr(
              'Type the six-digit code you see there. It is needed only the '
                  'first time.',
              'Scrivi il codice di sei cifre che vedi lì. Serve solo la prima '
                  'volta.',
            ),
          ),
          TextField(
            key: const Key('device-code'),
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('Code', 'Codice'),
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
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        onPressed: _busy ? null : _pair,
        child: Text(_busy ? tr('Linking…', 'Collego…') : tr('Link', 'Collega')),
      ),
    ],
  );
}
