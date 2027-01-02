// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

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
    own: () => library.ownFiles,
    read: ({required seen, required credentials}) async =>
        await library.exportList(
          source.id,
          seen: seen,
          credentials: credentials,
        ) ??
        (throw DeviceException(
          tr(
            'This playlist is not loaded yet',
            'Questa playlist non è ancora caricata',
          ),
        )),
  ),
);

/// Like [showExportDialog], for a playlist managed with [call]: of another
/// device or of this one, which has its [own] files.
Future<void> showListExport(
  BuildContext context,
  ListsCall call,
  String list,
  String name, {
  List<String> Function()? own,
}) => showDialog<void>(
  context: context,
  builder: (_) => ExportDialog(
    name: name,
    own: own,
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
      _ => throw DeviceException(tr('Invalid response', 'Risposta non valida')),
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
    this.own,
  });

  final String name;
  final ExportRead read;
  final bool seen;

  /// The text without one's own edits is also available.
  final bool original;

  /// Files the playlists are read from: they cannot be replaced.
  final List<String> Function()? own;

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
  static Map<M3uExportFormat, (String, String)> get _formats => {
    M3uExportFormat.original: (
      'M3U',
      tr(
        'With everything there is in the playlist.',
        'Con tutto ciò che c\'è nella playlist.',
      ),
    ),
    M3uExportFormat.standard: (
      tr('M3U for the most common players', 'M3U per i lettori più comuni'),
      tr(
        'Group always in group-title, User-Agent and Referer as #EXTVLCOPT.',
        'Gruppo sempre in group-title, User-Agent e Referer come #EXTVLCOPT.',
      ),
    ),
    M3uExportFormat.kodi: (
      tr('M3U for Kodi (IPTV Simple)', 'M3U per Kodi (IPTV Simple)'),
      tr(
        'The headers go at the end of the address after “|”.',
        'Gli header vanno in fondo all\'indirizzo dopo "|".',
      ),
    ),
    M3uExportFormat.json: (
      'JSON',
      tr('For scripts and other programs.', 'Per script e altri programmi.'),
    ),
    M3uExportFormat.csv: (
      'CSV',
      tr(
        'For spreadsheets: name, group, tvg-*, duration, address.',
        'Per i fogli di calcolo: nome, gruppo, tvg-*, durata, indirizzo.',
      ),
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
      if (list.count == 0) {
        error = tr(
          'There are no channels to export',
          'Non c\'è nessun canale da esportare',
        );
      }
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
    if (mounted) {
      _say(tr('Text copied to the clipboard', 'Testo copiato negli appunti'));
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    String? said;
    var done = false;
    try {
      if (await saveTextFile(
            widget.name,
            _format.extension,
            _text(),
            replace: _replace,
            own: widget.own?.call() ?? const [],
          )
          case final where?) {
        said = tr('Saved: $where', 'Salvata: $where');
        done = true;
      }
    } on OwnPlaylistFile {
      said = tr(
        'Palinsestra reads a playlist from that file and never changes it: '
            'choose another name',
        'Palinsestra legge una playlist da quel file e non lo cambia mai: '
            'scegli un altro nome',
      );
    } on NoPlaceToSave {
      said = tr(
        'There is no app here to choose where to save. Open “Manage from '
            'your phone or computer” and download the file from there.',
        'Qui non c\'è un\'app per scegliere dove salvare. Apri «Gestisci '
            'dal telefono o dal computer» e scarica il file da lì.',
      );
    } on Object catch (e) {
      said = tr('Export failed: $e', 'Esportazione non riuscita: $e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (said != null) _say(said);
    if (done) Navigator.pop(context);
  }

  Future<bool> _replace(String name) async =>
      mounted &&
      (await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(tr('Replace “$name”?', 'Sostituire «$name»?')),
              content: Text(
                tr(
                  'There is already a file with this name.',
                  'C\'è già un file con questo nome.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('Cancel', 'Annulla')),
                ),
                FilledButton(
                  autofocus: true,
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('Replace', 'Sostituisci')),
                ),
              ],
            ),
          ) ??
          false);

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// How many channels, and what happens if the file leaves without
  /// credentials.
  String get _about {
    if (_error case final error?) return error;
    final list = _list;
    if (list == null) return tr('One moment…', 'Un attimo…');
    final channels = list.count == 1
        ? tr('1 entry', '1 voce')
        : tr('${list.count} entries', '${list.count} voci');
    if (list.secrets == 0) {
      return tr(
        '$channels. No passwords were found in the addresses.',
        '$channels. Negli indirizzi non ho trovato password.',
      );
    }
    final where = list.secrets == 1
        ? tr('In one address there seems', 'In un indirizzo sembra')
        : tr(
            'In ${list.secrets} addresses there seems',
            'In ${list.secrets} indirizzi sembra',
          );
    return _credentials
        ? tr(
            '$channels. $where to be a login, and the file contains it: keep '
                'the file to yourself, whoever receives it can use your subscription.',
            '$channels. $where esserci un accesso, e il file lo contiene: tieni il '
                'file per te, chi lo riceve può usare il tuo abbonamento.',
          )
        : tr(
            '$channels. $where to be a login (user, password or token): “xxx” '
                'takes its place. The file can be given to others, but those channels '
                'do not open until it is put back.',
            '$channels. $where esserci un accesso (utente, password o token): al '
                'suo posto metto "xxx". Il file si può dare ad altri, ma quei '
                'canali non si aprono finché non lo si rimette.',
          );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _list != null && _error == null && !_busy;
    return AlertDialog(
      title: Text(tr('Export “${widget.name}”', 'Esporta «${widget.name}»')),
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
                title: Text(
                  tr('Include the credentials', 'Includi le credenziali'),
                ),
                subtitle: Text(
                  tr(
                    'The file works elsewhere right away too, but it contains your login.',
                    'Il file funziona subito anche altrove, ma contiene il tuo '
                        'accesso.',
                  ),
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
                title: Text(
                  tr(
                    'As I see it in Palinsestra',
                    'Come la vedo in Palinsestra',
                  ),
                ),
                subtitle: Text(
                  tr(
                    'Only the visible channels, with your order, your groups and your '
                        'numbers. Off: the whole playlist, as it is written.',
                    'Solo i canali visibili, con il tuo ordine, i tuoi gruppi e i '
                        'tuoi numeri. Spento: tutta la playlist, com\'è scritta.',
                  ),
                ),
                value: _seen,
                onChanged: _busy ? null : (v) => _choose(() => _seen = v),
              ),
            const SizedBox(height: 16),
            DropdownMenu<M3uExportFormat>(
              key: const Key('export-format'),
              label: Text(tr('Format', 'Formato')),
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
          child: Text(tr('Close', 'Chiudi')),
        ),
        TextButton(
          key: const Key('export-copy'),
          onPressed: ready ? _copy : null,
          child: Text(tr('Copy the text', 'Copia il testo')),
        ),
        FilledButton(
          key: const Key('export-save'),
          onPressed: ready ? _save : null,
          child: Text(tr('Save as…', 'Salva con nome…')),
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
            title: Text(
              tr(
                'Which playlist do you want to export?',
                'Quale playlist esporti?',
              ),
            ),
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
