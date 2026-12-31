// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../remote_lists.dart';

/// Playlist management from another device, inside Settings.
class RemoteSection extends StatefulWidget {
  const RemoteSection({
    super.key,
    required this.remote,
    this.autoStart = false,
  });

  final RemoteLists remote;

  /// Asks for a code right away.
  final bool autoStart;

  @override
  State<RemoteSection> createState() => _RemoteSectionState();
}

class _RemoteSectionState extends State<RemoteSection> {
  RemoteLists get _remote => widget.remote;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_remote.startPairing());
      });
    }
  }

  @override
  void dispose() {
    // The code is valid only while it is shown. After this frame: listeners
    // cannot redraw while the page is closing.
    Timer.run(() => unawaited(_remote.stopPairing()));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _remote,
    builder: (context, _) {
      final theme = Theme.of(context);
      final code = _remote.code;
      final devices = _remote.devices;
      final address = _remote.urls.join('  o  ');
      final big = theme.textTheme.headlineSmall?.copyWith(
        color: theme.colorScheme.primary,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Text(
            'Aggiungi, modifica e togli le playlist dal browser di un '
            'telefono o di un computer collegato alla stessa rete, oppure da '
            'un\'altra Palinsestra o dal server, che la trovano da soli. '
            'Funziona mentre Palinsestra è aperta.',
          ),
          if (_remote.problem case final problem?)
            Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            )
          else if (code != null) ...[
            const Text(
              'Sull\'altro dispositivo scegli questo nella pagina dei '
              'dispositivi di Palinsestra, oppure apri nel browser:',
            ),
            SelectableText(address, style: big),
            const Text('e scrivi questo codice. Serve solo la prima volta:'),
            Semantics(
              // Read digit by digit.
              label: code.split('').join(' '),
              excludeSemantics: true,
              child: Text(
                '${code.substring(0, 3)} ${code.substring(3)}',
                key: const Key('remote-code'),
                style: big,
              ),
            ),
          ] else if (devices.isNotEmpty)
            Text(
              'Collegati: ${devices.map((d) => d.name).join(', ')}.\n'
              'Indirizzo: $address',
            ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              if (code == null)
                FilledButton.icon(
                  key: const Key('remote-pair'),
                  onPressed: _remote.startPairing,
                  icon: const Icon(Icons.phonelink_outlined),
                  label: const Text('Collega un dispositivo'),
                )
              else
                OutlinedButton(
                  onPressed: _remote.stopPairing,
                  child: const Text('Annulla'),
                ),
              if (devices.isNotEmpty)
                TextButton(
                  key: const Key('remote-unpair'),
                  onPressed: _remote.unpairAll,
                  child: const Text('Scollega tutti'),
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// The same thing in a window, with the code ready.
Future<void> showRemoteDialog(BuildContext context, RemoteLists remote) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gestisci le playlist da un altro dispositivo'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: RemoteSection(remote: remote, autoStart: true),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );
