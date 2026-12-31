// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

/// The server [channel] comes from, to choose its VPN (`null` if the channel
/// does not come from a Palinsestra Server).
ServerVpn? serverVpnOf(ChannelNode channel) =>
    ServerVpn.ofStream(channel.primary.entry.streamUrl);

/// Which way a channel from a Palinsestra Server goes. Says whether the choice
/// changed.
Future<bool> showServerVpnChoice(BuildContext context, ServerVpn server) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _ServerVpnDialog(server: server),
  );
  return changed ?? false;
}

class _ServerVpnDialog extends StatefulWidget {
  const _ServerVpnDialog({required this.server});

  final ServerVpn server;

  @override
  State<_ServerVpnDialog> createState() => _ServerVpnDialogState();
}

class _ServerVpnDialogState extends State<_ServerVpnDialog> {
  static const _auto = '-', _direct = '';
  static Map<String, String> get _names => {
    'channel': tr('Channel', 'Canale'),
    'group': tr('Group', 'Gruppo'),
    'playlist': 'Playlist',
  };

  ServerVpnChoice? _choice;
  String? _problem;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load('channel'));
  }

  Future<ServerVpnChoice?> _try(Future<ServerVpnChoice> Function() ask) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    ServerVpnChoice? answer;
    String? problem;
    try {
      answer = await ask();
    } on ServerLinkException catch (e) {
      problem = e.message;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _problem = problem;
        _choice = answer ?? _choice;
      });
    }
    return answer;
  }

  Future<void> _load(String level) => _try(() => widget.server.read(level));

  Future<void> _pick(ServerVpnChoice now, String? id) async {
    if (id == null) return;
    final done = await _try(
      () => id == _auto
          ? widget.server.inherit(now.level)
          : widget.server.choose(now.level, id == _direct ? null : id),
    );
    if (done != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = _choice;
    final can = c != null && c.editable && !_busy;
    return AlertDialog(
      title: Text(
        tr('Where the server takes it from', 'Da dove lo prende il server'),
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_problem case final p?)
            Text(
              p,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (c != null && c.profiles.isEmpty)
            Text(
              tr(
                'The server has no VPNs yet: they are added from its administration '
                    'page.',
                'Il server non ha ancora VPN: si aggiungono dalla sua pagina di '
                    'amministrazione.',
              ),
            ),
          if (c != null && c.profiles.isNotEmpty) ...[
            SegmentedButton<String>(
              segments: [
                for (final l in c.levels)
                  ButtonSegment(value: l, label: Text(_names[l] ?? l)),
              ],
              selected: {c.level},
              onSelectionChanged: _busy ? null : (s) => _load(s.first),
            ),
            const SizedBox(height: 8),
            Text(
              [
                tr(
                  '“${c.label}”. It applies to everyone who watches from the server.',
                  '"${c.label}". Vale per tutti quelli che guardano dal server.',
                ),
                if (!c.enabled)
                  tr(
                    'The server\'s VPNs are off right now.',
                    'Le VPN del server adesso sono spente.',
                  ),
                if (!c.editable)
                  tr(
                    'Whoever manages the server chooses it.',
                    'La sceglie chi amministra il server.',
                  ),
              ].join(' '),
            ),
            RadioGroup<String>(
              groupValue: c.own ? c.vpn ?? _direct : _auto,
              onChanged: (id) => unawaited(_pick(c, id)),
              child: Column(
                children: [
                  RadioListTile(
                    key: const Key('server-vpn-auto'),
                    value: _auto,
                    enabled: can,
                    title: Text(tr('Automatic', 'Automatico')),
                    subtitle: Text(
                      tr(
                        'Like what contains it: ${c.nameOf(c.inherited)}',
                        'Come ciò che lo contiene: ${c.nameOf(c.inherited)}',
                      ),
                    ),
                  ),
                  for (final p in c.profiles)
                    RadioListTile(
                      key: Key('server-vpn-${p.name}'),
                      value: p.id,
                      enabled: can,
                      title: Text(
                        tr('Always from ${p.name}', 'Sempre da ${p.name}'),
                      ),
                    ),
                  RadioListTile(
                    key: const Key('server-vpn-direct'),
                    value: _direct,
                    enabled: can,
                    title: Text(
                      tr(
                        'Always from the normal network',
                        'Sempre dalla rete normale',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Close', 'Chiudi')),
        ),
      ],
    );
  }
}
