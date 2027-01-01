// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../device_manager.dart';
import '../library_controller.dart';
import '../parental.dart';
import '../parental_share.dart';
import '../server_recorder.dart';
import 'parental_dialog.dart';

/// Gives the app's PIN and blocks to a linked server or TV.
Future<void> showParentalShare(
  BuildContext context, {
  required ParentalControl parental,
  required LibraryController library,
  DeviceManager? devices,
}) => showDialog<void>(
  context: context,
  builder: (_) => _ShareDialog(parental, library, devices),
);

/// A server or a TV.
typedef _Place = ({ConnectedServer? server, ManagedDevice? device});

class _ShareDialog extends StatefulWidget {
  const _ShareDialog(this.parental, this.library, this.devices);

  final ParentalControl parental;
  final LibraryController library;
  final DeviceManager? devices;

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  final _pin = TextEditingController();
  final _token = TextEditingController();
  List<_Place>? _places;
  _Place? _chosen;

  /// The server takes the administration token, which is not kept.
  bool _askToken = false;
  bool _busy = false;
  String? _error, _pinError, _done;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void dispose() {
    _pin.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final servers = await ServerRecorder(widget.library.backend).servers();
    if (!mounted) return;
    setState(() {
      _places = [
        for (final s in servers) (server: s, device: null),
        for (final d in widget.devices?.devices ?? const <ManagedDevice>[])
          (server: null, device: d),
      ];
      _chosen = _places!.firstOrNull;
    });
  }

  Future<void> _send() async {
    final place = _chosen;
    if (place == null || _busy) return;
    setState(() {
      _busy = true;
      _error = _pinError = _done = null;
    });
    String? error, pinError, done;
    var askToken = _askToken;
    try {
      if (!await widget.parental.checkPin(_pin.text)) {
        pinError = wrongPin(widget.parental);
      } else {
        final share = ParentalShare(widget.parental, widget.library.library);
        final SharedBlocks there;
        if (place.device case final device?) {
          there = await share.toDevice(widget.devices!, device, _pin.text);
        } else {
          final target = place.server!.target;
          final typed = _token.text.trim();
          final admin = typed.isNotEmpty
              ? ServerAdmin(target.base, typed)
              : await ServerRecorder(widget.library.backend).accessTo(target);
          if (admin == null) {
            setState(() {
              _busy = false;
              _askToken = true;
            });
            return;
          }
          there = await share.toServer(admin, _pin.text);
        }
        done = tr(
          'Done. Blocked there now: ${there.groups} '
              '${there.groups == 1 ? 'group' : 'groups'} and ${there.channels} '
              'single ${there.channels == 1 ? 'channel' : 'channels'}, besides '
              'the adult groups.',
          'Fatto. Adesso lì sono bloccati ${there.groups} '
              '${there.groups == 1 ? 'gruppo' : 'gruppi'} e ${there.channels} '
              '${there.channels == 1 ? 'canale singolo' : 'canali singoli'}, '
              'oltre ai gruppi per adulti.',
        );
      }
    } on OtherPin {
      error = tr(
        'The server already has a different PIN. Make them the same (in the '
            'server\'s administration page, or here) and try again.',
        'Il server ha già un PIN diverso. Rendili uguali (dalla pagina di '
            'amministrazione del server, o qui) e riprova.',
      );
    } on PinNotAccepted catch (e) {
      error = e.wait == null
          ? tr('Wrong PIN', 'PIN sbagliato')
          : tooManyPins(e.wait!);
    } on ServerLinkException catch (e) {
      error = e.message;
      if (e.unauthorized) askToken = true;
    } on DeviceException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _askToken = askToken;
      _error = error;
      _pinError = pinError;
      _done = done;
      if (done != null) {
        _pin.clear();
        _token.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), places = _places;
    return AlertDialog(
      title: Text(
        tr('Blocks on the server and the TVs', 'Blocchi su server e TV'),
      ),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: places == null
              ? const [LinearProgressIndicator()]
              : places.isEmpty
              ? [
                  Text(
                    tr(
                      'No server and no TV is linked to this app yet. Link one '
                          'from Settings › Other devices, or add the server as '
                          'a playlist.',
                      'Nessun server e nessuna TV sono ancora collegati a '
                          'questa app. Collegane una da Impostazioni › Altri '
                          'dispositivi, o aggiungi il server come playlist.',
                    ),
                  ),
                ]
              : [
                  Text(
                    tr(
                      'The PIN becomes the same and the blocks you have here are '
                          'added to those already there. From then on they hold '
                          'there even without this app.',
                      'Il PIN diventa lo stesso e i blocchi che hai qui si '
                          'aggiungono a quelli già presenti. Da quel momento '
                          'valgono lì anche senza questa app.',
                    ),
                  ),
                  DropdownMenu<_Place>(
                    key: const Key('parental-share-place'),
                    label: Text(tr('Where', 'Dove')),
                    expandedInsets: EdgeInsets.zero,
                    initialSelection: _chosen,
                    onSelected: (v) => setState(() {
                      _chosen = v ?? _chosen;
                      _askToken = false;
                      _error = _done = null;
                    }),
                    dropdownMenuEntries: [
                      for (final p in places)
                        DropdownMenuEntry(
                          value: p,
                          label: p.server?.name ?? p.device!.name,
                          leadingIcon: Icon(
                            p.server == null ? Icons.tv : Icons.dns_outlined,
                          ),
                        ),
                    ],
                  ),
                  PinField(
                    controller: _pin,
                    fieldKey: const Key('parental-share-pin'),
                    label: tr('PIN of this app', 'PIN di questa app'),
                    error: _pinError,
                    autofocus: true,
                    onSubmitted: (_) => _send(),
                  ),
                  if (_askToken)
                    TextField(
                      key: const Key('parental-share-token'),
                      controller: _token,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: tr(
                          'Administration token of the server',
                          'Token di amministrazione del server',
                        ),
                        helperText: tr(
                          'It is used now and not kept',
                          'Serve adesso e non viene conservato',
                        ),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  if (_error ?? _done case final text?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        text,
                        key: const Key('parental-share-result'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: _error == null
                              ? null
                              : theme.colorScheme.error,
                        ),
                      ),
                    ),
                ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close', 'Chiudi')),
        ),
        if (places != null && places.isNotEmpty)
          FilledButton(
            key: const Key('parental-share-send'),
            onPressed: _busy ? null : _send,
            child: Text(tr('Block there too', 'Blocca anche lì')),
          ),
      ],
    );
  }
}
