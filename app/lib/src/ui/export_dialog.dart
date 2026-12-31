// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';

import '../device_manager.dart' show DeviceException;
import '../library_controller.dart';
import 'device_lists_page.dart' show ListsCall;
import 'pick_file.dart';

/// Reads the playlist to put in the file. Throws [DeviceException] if it
/// cannot.
typedef ExportRead = Future<ExportedList> Function({
  required bool seen,
  required bool credentials,
});

/// Exports a playlist of this device to a file. With [seen] it starts from how
/// it looks here, otherwise from the playlist's text: this can be changed.
Future<void> showExportDialog(
  BuildContext context,
  LibraryController library,
  PlaylistSource source, {
  bool seen = true,
}) => showDialog<void>(
  context: context,
  builder: (_) => ExportDialog(
    name: source.name,
    // When off, it is not in the library: the text as is remains.
    seen: seen && source.enabled,
    original: true,
    read: ({required seen, required credentials}) async =>
        await library.exportList(
          source.id,
          seen: seen,
          credentials: credentials,
        ) ??
        (throw const DeviceException('Questa playlist non è ancora caricata')),
  ),
);

/// Like [showExportDialog], for a playlist managed with [call]: of another
/// device or of this one.
Future<void> showListExport(
  BuildContext context,
  ListsCall call,
  String list,
  String name,
) => showDialog<void>(
  context: context,
  builder: (_) => ExportDialog(
    name: name,
    read: ({required seen, required credentials}) async => switch (await call(
      'export',
      {'id': list, 'credentials': credentials},
    )) {
      {
        'text': final String text,
        'count': final int count,
        'secrets': final int secrets,
      } =>
        (text: text, count: count, secrets: secrets),
      _ => throw const DeviceException('Risposta non valida'),
    },
  ),
);

/// What to put in the file: format, edits, credentials.
class ExportDialog extends StatefulWidget {
  const ExportDialog({
    super.key,
    required this.name,
    required this.read,
    this.seen = true,
    this.original = false,
  });

  final String name;
  final ExportRead read;
  final bool seen;

  /// The text without one's own edits is also available.
  final bool original;

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  late bool _seen = widget.seen;
  var _credentials = false;
  var _format = M3uExportFormat.original;
  var _busy = false;
  ExportedList? _list;
  String? _error;

  /// Label and explanation of each format, for the menu.
  static const _formats = {
    M3uExportFormat.original: ('M3U', 'Con tutto ciò che c\'è nella playlist.'),
    M3uExportFormat.standard: (
      'M3U per i lettori più comuni',
      'Gruppo sempre in group-title, User-Agent e Referer come #EXTVLCOPT.',
    ),
    M3uExportFormat.kodi: (
      'M3U per Kodi (IPTV Simple)',
      'Gli header vanno in fondo all\'indirizzo dopo "|".',
    ),
    M3uExportFormat.json: ('JSON', 'Per script e altri programmi.'),
    M3uExportFormat.csv: (
      'CSV',
      'Per i fogli di calcolo: nome, gruppo, tvg-*, durata, indirizzo.',
    ),
  };

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Reads the playlist again with the current choices.
  Future<void> _load() async {
    final seen = _seen, credentials = _credentials;
    ExportedList? list;
    String? error;
    try {
      list = await widget.read(seen: seen, credentials: credentials);
      if (list.count == 0) error = 'Non c\'è nessun canale da esportare';
    } on DeviceException catch (e) {
      error = e.message;
    }
    if (!mounted || seen != _seen || credentials != _credentials) return;
    setState(() {
      _list = list;
      _error = error;
    });
  }

  void _choose(VoidCallback change) {
    setState(() {
      change();
      _list = null;
      _error = null;
    });
    unawaited(_load());
  }

  String _text() {
    final text = _list!.text;
    return _format == M3uExportFormat.original
        ? text
        : exportDocument(M3uDocument.parseString(text), _format);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text()));
    if (mounted) _say('Testo copiato negli appunti');
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    String? said;
    var done = false;
    try {
      if (await saveTextFile(widget.name, _format.extension, _text())
          case final where?) {
        said = 'Salvata: $where';
        done = true;
      }
    } on NoPlaceToSave {
      said =
          'Qui non c\'è un\'app per scegliere dove salvare. Apri «Gestisci '
          'dal telefono o dal computer» e scarica il file da lì.';
    } on Object catch (e) {
      said = 'Esportazione non riuscita: $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (said != null) _say(said);
    if (done) Navigator.pop(context);
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// How many channels, and what happens if the file leaves without
  /// credentials.
  String get _about {
    if (_error case final error?) return error;
    final list = _list;
    if (list == null) return 'Un attimo…';
    final channels = list.count == 1 ? '1 voce' : '${list.count} voci';
    if (list.secrets == 0) {
      return '$channels. Negli indirizzi non ho trovato password.';
    }
    final where = list.secrets == 1
        ? 'In un indirizzo sembra'
        : 'In ${list.secrets} indirizzi sembra';
    return _credentials
        ? '$channels. $where esserci un accesso, e il file lo contiene: tieni il '
              'file per te, chi lo riceve può usare il tuo abbonamento.'
        : '$channels. $where esserci un accesso (utente, password o token): al '
              'suo posto metto "xxx". Il file si può dare ad altri, ma quei '
              'canali non si aprono finché non lo si rimette.';
  }

  @override
  Widget build(BuildContext context) {
    final ready = _list != null && _error == null && !_busy;
    return AlertDialog(
      title: Text('Esporta «${widget.name}»'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(_about, key: const Key('export-about')),
            ),
            if ((_list?.secrets ?? 0) > 0 || _credentials)
              SwitchListTile(
                key: const Key('export-credentials'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Includi le credenziali'),
                subtitle: const Text(
                  'Il file funziona subito anche altrove, ma contiene il tuo '
                  'accesso.',
                ),
                value: _credentials,
                onChanged: _busy
                    ? null
                    : (v) => _choose(() => _credentials = v),
              ),
            if (widget.original)
              SwitchListTile(
                key: const Key('export-seen'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Come la vedo in Palinsestra'),
                subtitle: const Text(
                  'Solo i canali visibili, con il tuo ordine, i tuoi gruppi e i '
                  'tuoi numeri. Spento: tutta la playlist, com\'è scritta.',
                ),
                value: _seen,
                onChanged: _busy ? null : (v) => _choose(() => _seen = v),
              ),
            const SizedBox(height: 16),
            DropdownMenu<M3uExportFormat>(
              key: const Key('export-format'),
              label: const Text('Formato'),
              expandedInsets: EdgeInsets.zero,
              initialSelection: _format,
              onSelected: (f) => setState(() => _format = f ?? _format),
              dropdownMenuEntries: [
                for (final MapEntry(:key, :value) in _formats.entries)
                  DropdownMenuEntry(value: key, label: value.$1),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_formats[_format]!.$2),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
        TextButton(
          key: const Key('export-copy'),
          onPressed: ready ? _copy : null,
          child: const Text('Copia il testo'),
        ),
        FilledButton(
          key: const Key('export-save'),
          onPressed: ready ? _save : null,
          child: const Text('Salva con nome…'),
        ),
      ],
    );
  }
}

/// Lets the user choose which playlist to export, if there are several.
Future<void> exportSomePlaylist(
  BuildContext context,
  LibraryController library,
) async {
  final sources = library.sources;
  final source = sources.length == 1
      ? sources.single
      : await showDialog<PlaylistSource>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Quale playlist esporti?'),
            children: [
              for (final (i, s) in sources.indexed)
                ListTile(
                  autofocus: i == 0,
                  title: Text(s.name),
                  onTap: () => Navigator.pop(context, s),
                ),
            ],
          ),
        );
  if (source == null || !context.mounted) return;
  await showExportDialog(context, library, source);
}
