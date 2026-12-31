// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:material_ui/material_ui.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import '../settings.dart';

/// Proxy, timeout and User-Agent. Saved while typing, as soon as the value is
/// valid.
class NetworkFields extends StatefulWidget {
  const NetworkFields({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<NetworkFields> createState() => _NetworkFieldsState();
}

class _NetworkFieldsState extends State<NetworkFields> {
  late final _proxy = TextEditingController(text: widget.settings.proxy);
  late final _agent = TextEditingController(text: widget.settings.userAgent);
  String? _proxyError;
  String? _agentError;

  @override
  void dispose() {
    _proxy.dispose();
    _agent.dispose();
    super.dispose();
  }

  void _setProxy(String text) {
    try {
      widget.settings.proxy = NetworkOptions.parseProxy(text);
      setState(() => _proxyError = null);
    } on FormatException catch (e) {
      setState(() => _proxyError = e.message);
    }
  }

  void _setAgent(String text) {
    final t = text.trim();
    final ok = t.isEmpty || AppSettings.validUserAgent(t);
    if (ok) widget.settings.userAgent = t.isEmpty ? null : t;
    setState(
      () => _agentError = ok
          ? null
          : tr(
              'Only letters without accents and symbols',
              'Solo lettere senza accenti e simboli',
            ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DropdownMenu<int>(
        key: const Key('settings-network-timeout'),
        label: Text(
          tr('Time to wait when connecting', 'Attesa per collegarsi'),
        ),
        width: 300,
        initialSelection: widget.settings.networkTimeout,
        onSelected: (v) {
          if (v != null) widget.settings.networkTimeout = v;
        },
        dropdownMenuEntries: [
          for (final s in AppSettings.networkTimeoutChoices)
            DropdownMenuEntry(value: s, label: tr('$s seconds', '$s secondi')),
        ],
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('settings-proxy'),
        controller: _proxy,
        onChanged: _setProxy,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: tr('HTTP proxy (optional)', 'Proxy HTTP (facoltativo)'),
          hintText: '192.168.1.5:3128',
          helperText: tr(
            'The home network stays direct',
            'La rete di casa resta diretta',
          ),
          helperMaxLines: 3,
          errorText: _proxyError,
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('settings-user-agent'),
        controller: _agent,
        onChanged: _setAgent,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: tr('User-Agent (optional)', 'User-Agent (facoltativo)'),
          hintText: 'Palinsestra',
          helperText: tr(
            'Playlists with their own User-Agent keep it',
            'Le playlist con un User-Agent loro tengono quello',
          ),
          helperMaxLines: 3,
          errorText: _agentError,
          errorMaxLines: 3,
        ),
      ),
    ],
  );
}
